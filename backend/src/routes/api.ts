import type { FastifyInstance } from 'fastify';
import { randomBytes } from 'node:crypto';
import { acknowledgeBankWatch, bankWatchSummary, startBankWatch } from '../services/bankwatch.js';
import {
  createInvite,
  listPartners,
  MAX_PARTNERS,
  PartnerError,
  publicBaseUrl,
  removePartner,
  reportStatus,
  COOLING_OFF_NAMES,
  type CoolingOffThing,
  recordEvent,
} from '../services/partners.js';
import { submitSupportMessage } from '../services/support.js';
import { z } from 'zod';
import { decrypt, encrypt, newId } from '../crypto.js';
import {
  balanceCents,
  cancelWithdrawal,
  deposit,
  heldWithdrawalCents,
  type LedgerEntry,
  requestWithdrawal,
  toApi,
} from '../services/ledger.js';
import {
  autosaveSummary,
  disableAutosave,
  enableAutosave,
  moveNow,
  runSweepNowForTesting,
} from '../services/autosave.js';
import {
  accountSummary,
  getProgress,
  saveProgress,
  signInWithApple,
  signOut,
  startEmailSignIn,
  verifyEmailCode,
} from '../services/auth.js';
import type { AppContext } from '../services/providers.js';
import { syncItem, type ItemRow } from '../services/sync.js';
import { createUser, findUserByToken, getUser, settingsToApi } from '../services/users.js';
import {
  accountToApi,
  acknowledgeVaultWithdrawal,
  mergeRelinkedAccounts,
  listAccounts,
  refreshAccounts,
  setVaultAccount,
  vaultSummary,
} from '../services/vault.js';

const idempotencyKey = z.string().min(8).max(100);

const settingsBody = z.object({
  mirrorEnabled: z.boolean().optional(),
  mirrorPercent: z.number().int().min(1).max(200).optional(),
  mirrorDailyCapCents: z.number().int().min(0).max(1_000_000).optional(),
});

const transferBody = z.object({
  amountCents: z.number().int().min(100).max(100_000),
  idempotencyKey,
});

export async function apiRoutes(app: FastifyInstance, ctx: AppContext) {
  app.get('/health', async () => ({ ok: true }));

  /** Called once by the app on first launch. The token is returned only here. */
  app.post('/v1/users', async (_request, reply) => {
    // TODO: rate-limit by IP and switch to Sign in with Apple before launch.
    reply.code(201);
    return createUser(ctx);
  });

  /** Which sign-in options the app should show. */
  app.get('/v1/auth/options', async () => ({ apple: true, email: ctx.email !== null }));

  // Everything below needs "Authorization: Bearer <token>".
  await app.register(async (authed) => {
    authed.addHook('preHandler', async (request, reply) => {
      const header = request.headers.authorization ?? '';
      const token = header.startsWith('Bearer ') ? header.slice(7) : '';
      const user = token ? findUserByToken(ctx, token) : undefined;
      if (!user) return reply.code(401).send({ error: 'unauthorized' });
      request.userId = user.id;
    });

    // Accounts: attach Sign in with Apple or an email to this phone's account,
    // or sign back in to an existing account (a new token is then returned).
    authed.get('/v1/me', async (request) => accountSummary(ctx, request.userId));

    // MARK: Bank watch, check-ins, partners, Betting Blocker

    authed.get('/v1/bank-watch', async (request) => bankWatchSummary(ctx, request.userId));

    authed.post('/v1/bank-watch/seen', async (request, reply) => {
      acknowledgeBankWatch(ctx, request.userId);
      return reply.code(204).send();
    });

    authed.post('/v1/vault/withdrawal-seen', async (request, reply) => {
      acknowledgeVaultWithdrawal(ctx, request.userId);
      return reply.code(204).send();
    });

    /** The user started a 24-hour wait to turn something off: partners hear now. */
    authed.post('/v1/cooling-off', async (request, reply) => {
      const { what } = z
        .object({ what: z.enum(Object.keys(COOLING_OFF_NAMES) as [CoolingOffThing, ...CoolingOffThing[]]) })
        .parse(request.body);
      recordEvent(ctx, request.userId, 'cooling_off', what);
      return reply.code(204).send();
    });

    authed.post('/v1/status', async (request, reply) => {
      const flag = z.boolean().optional();
      const body = z
        .object({
          protection: z.object({ access: flag, apps: flag, blocker: flag, alerts: flag }),
          streakDays: z.number().int().min(0).max(100_000).nullable().optional(),
          appVersion: z.string().max(40).nullable().optional(),
        })
        .parse(request.body);
      reportStatus(ctx, request.userId, body);
      return reply.code(204).send();
    });

    const baseUrl = (request: { headers: Record<string, unknown>; hostname: string }) => {
      const proto = String(request.headers['x-forwarded-proto'] ?? 'https').split(',')[0];
      return publicBaseUrl(ctx, `${proto}://${request.hostname}`);
    };

    authed.get('/v1/partners', async (request) => ({ partners: listPartners(ctx, request.userId), max: MAX_PARTNERS }));

    authed.post('/v1/partners', async (request, reply) => {
      const body = z
        .object({ yourName: z.string().trim().min(1).max(40), partnerName: z.string().trim().min(1).max(40) })
        .parse(request.body);
      try {
        const invite = createInvite(ctx, request.userId, { userName: body.yourName, partnerName: body.partnerName }, baseUrl(request));
        reply.code(201);
        return invite;
      } catch (err) {
        if (err instanceof PartnerError) return reply.code(err.status).send({ error: 'partner', message: err.message });
        throw err;
      }
    });

    authed.delete<{ Params: { id: string } }>('/v1/partners/:id', async (request, reply) => {
      try {
        removePartner(ctx, request.userId, request.params.id);
        return reply.code(204).send();
      } catch (err) {
        if (err instanceof PartnerError) return reply.code(err.status).send({ error: 'partner', message: err.message });
        throw err;
      }
    });

    /** The Betting Blocker's address for this account (made on first use). */
    authed.get('/v1/blocker', async (request) => {
      let row = ctx.db.prepare('SELECT dns_key, dns_seen_at FROM users WHERE id = ?').get(request.userId) as {
        dns_key: string | null;
        dns_seen_at: string | null;
      };
      if (!row.dns_key) {
        const key = randomBytes(12).toString('hex');
        ctx.db.prepare('UPDATE users SET dns_key = ? WHERE id = ?').run(key, request.userId);
        row = { dns_key: key, dns_seen_at: null };
      }
      return { url: `${baseUrl(request)}/dns-query/${row.dns_key}`, lastUsedAt: row.dns_seen_at };
    });

    authed.post('/v1/support', async (request, reply) => {
      const body = z
        .object({
          message: z.string().trim().min(1).max(5_000),
          replyEmail: z.email().max(254).nullable().optional(),
          appVersion: z.string().max(40).nullable().optional(),
        })
        .parse(request.body);
      const result = await submitSupportMessage(ctx, request.userId, body);
      if (!result.ok) return reply.code(result.status).send({ error: 'rate_limited', message: result.message });
      return { sent: true };
    });

    authed.post('/v1/auth/apple', async (request) => {
      const body = z
        .object({ identityToken: z.string().min(20).max(10_000), nonce: z.string().min(16).max(200) })
        .parse(request.body);
      return signInWithApple(ctx, request.userId, body.identityToken, body.nonce);
    });

    authed.post('/v1/auth/email/start', async (request) => {
      const { email } = z.object({ email: z.string().max(254) }).parse(request.body);
      return startEmailSignIn(ctx, email);
    });

    authed.post('/v1/auth/email/verify', async (request) => {
      const body = z.object({ email: z.string().max(254), code: z.string().regex(/^\s*\d{6}\s*$/) }).parse(request.body);
      return verifyEmailCode(ctx, request.userId, body.email, body.code);
    });

    /** Signs this phone out. The account (and its bank links) stays for next time. */
    authed.post('/v1/auth/sign-out', async (request, reply) => {
      const token = (request.headers.authorization ?? '').slice(7);
      signOut(ctx, request.userId, token);
      return reply.code(204).send();
    });

    /** The streak and saves from the phone, backed up so they come back on a new phone. */
    authed.get('/v1/me/progress', async (request) => ({ progress: getProgress(ctx, request.userId) }));

    authed.put('/v1/me/progress', async (request) => {
      const progress = z
        .object({
          streakStart: z.string().datetime({ offset: true }).nullable().default(null),
          bestStreakDays: z.number().int().min(0).max(100_000),
          balanceCents: z.number().int().min(0).max(1_000_000_000),
          redirects: z.number().int().min(0).max(1_000_000),
          deposits: z
            .array(z.object({ date: z.string().datetime({ offset: true }), cents: z.number().int().min(0).max(100_000_000) }))
            .max(5_000),
          reasons: z.array(z.string().max(300)).max(3).optional(),
          goal: z.object({ name: z.string().max(60), cents: z.number().int().min(100).max(100_000_000) }).nullable().optional(),
          urges: z
            .array(
              z.object({
                date: z.string().datetime({ offset: true }),
                trigger: z.string().max(30).nullable().optional(),
                outcome: z.enum(['saved', 'rodeOut']),
              }),
            )
            .max(5_000)
            .optional(),
        })
        .parse(request.body);
      saveProgress(ctx, request.userId, progress);
      return { progress };
    });

    authed.get('/v1/me/settings', async (request) => settingsToApi(getUser(ctx, request.userId)));

    authed.put('/v1/me/settings', async (request) => {
      const body = settingsBody.parse(request.body);
      const current = getUser(ctx, request.userId);
      ctx.db
        .prepare('UPDATE users SET mirror_enabled = ?, mirror_percent = ?, mirror_daily_cap_cents = ? WHERE id = ?')
        .run(
          body.mirrorEnabled === undefined ? current.mirror_enabled : Number(body.mirrorEnabled),
          body.mirrorPercent ?? current.mirror_percent,
          body.mirrorDailyCapCents ?? current.mirror_daily_cap_cents,
          request.userId,
        );
      return settingsToApi(getUser(ctx, request.userId));
    });

    authed.put('/v1/me/push-token', async (request, reply) => {
      const { apnsToken } = z.object({ apnsToken: z.string().regex(/^[0-9a-fA-F]{32,200}$/) }).parse(request.body);
      ctx.db.prepare('UPDATE users SET apns_token = ? WHERE id = ?').run(apnsToken, request.userId);
      return reply.code(204).send();
    });

    /** Deletes the account (an App Store requirement). The fund must be empty first. */
    authed.delete('/v1/me', async (request, reply) => {
      // In linked-savings mode the money is in the user's own bank, so nothing blocks deletion.
      if (ctx.config.VAULT_MODE === 'custodial' && balanceCents(ctx, request.userId) > 0) {
        return reply.code(409).send({
          error: 'fund_not_empty',
          message: 'Withdraw your emergency fund before deleting your account.',
        });
      }
      const items = ctx.db.prepare('SELECT * FROM plaid_items WHERE user_id = ?').all(request.userId) as ItemRow[];
      for (const item of items) {
        await ctx.bank
          .removeItem(decrypt(item.access_token_enc, ctx.config.ENCRYPTION_KEY))
          .catch((err) => ctx.log.warn({ err, itemId: item.id }, 'could not revoke bank connection'));
      }
      ctx.db.prepare('DELETE FROM users WHERE id = ?').run(request.userId);
      return reply.code(204).send();
    });

    // Bank linking (Plaid Link runs in the app; these are its two server steps).
    authed.post('/v1/plaid/link-token', async (request) => {
      const { purpose } = z
        .object({ purpose: z.enum(['general', 'autosave']).default('general') })
        .parse(request.body ?? {});
      const forTransfers = purpose === 'autosave' && ctx.mover !== null;
      // Remembered so the connection this link makes is marked as able to move money.
      ctx.db.prepare('UPDATE users SET link_for_transfers = ? WHERE id = ?').run(forTransfers ? 1 : 0, request.userId);
      return { linkToken: await ctx.bank.createLinkToken(request.userId, { forTransfers }) };
    });

    authed.post('/v1/plaid/exchange', async (request, reply) => {
      const { publicToken } = z.object({ publicToken: z.string().min(1) }).parse(request.body);
      startBankWatch(ctx, request.userId);
      const { accessToken, itemId } = await ctx.bank.exchangePublicToken(publicToken);
      const id = newId('itm');
      ctx.db
        .prepare(
          `INSERT INTO plaid_items (id, user_id, plaid_item_id, access_token_enc, created_at, for_transfers)
           VALUES (?, ?, ?, ?, ?, (SELECT link_for_transfers FROM users WHERE id = ?))`,
        )
        .run(id, request.userId, itemId, encrypt(accessToken, ctx.config.ENCRYPTION_KEY), ctx.now().toISOString(), request.userId);
      // Transactions arrive later: Plaid sends SYNC_UPDATES_AVAILABLE once the first pull is ready.
      await refreshAccounts(ctx, { id, user_id: request.userId, access_token_enc: encrypt(accessToken, ctx.config.ENCRYPTION_KEY) })
        .catch((err) => ctx.log.warn({ err, itemId: id }, 'could not load accounts'));
      // The same bank linked again: keep one copy of each account.
      for (const oldToken of mergeRelinkedAccounts(ctx, request.userId, id)) {
        await ctx.bank.removeItem(oldToken).catch((err) => ctx.log.warn({ err }, 'could not revoke old bank connection'));
      }
      reply.code(201);
      return { itemId: id, accounts: listAccounts(ctx, request.userId).map(accountToApi) };
    });

    /**
     * Pulls the latest transactions and balances now. The app calls this when it
     * opens, so things stay current even before Plaid webhooks are set up.
     */
    authed.post('/v1/sync', async (request) => {
      const items = ctx.db.prepare('SELECT id FROM plaid_items WHERE user_id = ?').all(request.userId) as Array<{ id: string }>;
      for (const item of items) {
        await syncItem(ctx, item.id).catch((err) => ctx.log.warn({ err, itemId: item.id }, 'sync failed'));
      }
      return vaultSummary(ctx, request.userId);
    });

    authed.get('/v1/accounts', async (request) => ({
      accounts: listAccounts(ctx, request.userId).map(accountToApi),
    }));

    /** Picks which linked account is the user's Redirect Vault. */
    authed.put('/v1/vault/account', async (request) => {
      const { accountId } = z.object({ accountId: z.string().min(1) }).parse(request.body);
      setVaultAccount(ctx, request.userId, accountId);
      return vaultSummary(ctx, request.userId);
    });

    authed.get('/v1/vault', async (request) => vaultSummary(ctx, request.userId));

    /** Automatic saving: once a week, this week's saves move from checking to the vault. */
    authed.get('/v1/autosave', async (request) => autosaveSummary(ctx, request.userId));

    authed.put('/v1/autosave', async (request) => {
      const body = z
        .discriminatedUnion('enabled', [
          z.object({
            enabled: z.literal(true),
            fromAccountId: z.string().min(1),
            legalName: z.string().trim().min(2).max(100),
            consentVersion: z.string(),
          }),
          z.object({ enabled: z.literal(false) }),
        ])
        .parse(request.body);
      return body.enabled ? enableAutosave(ctx, request.userId, body) : disableAutosave(ctx, request.userId);
    });

    /** Test system only (404 in production): run this week's sweep now. */
    authed.post('/v1/autosave/run-now', async (request) => runSweepNowForTesting(ctx, request.userId));

    /** "Save it instead" from the intercept screen. */
    authed.post('/v1/transfers/redirect', async (request, reply) => {
      const body = transferBody.parse(request.body);
      const { entry, created } = await deposit(ctx, {
        userId: request.userId,
        kind: 'redirect',
        amountCents: body.amountCents,
        idempotencyKey: `redirect:${body.idempotencyKey}`,
      });
      reply.code(created ? 201 : 200);
      const autosave = autosaveSummary(ctx, request.userId);
      return { ...toApi(entry), autosave: autosave.enabled ? autosave : null };
    });

    /**
     * "Save it instead" + "Move it now": records the save and moves it right
     * away from the chosen checking account to the vault (one transfer).
     */
    authed.post('/v1/transfers/move-now', async (request) => {
      const body = z
        .object({
          amountCents: z.number().int().min(100).max(100_000),
          fromAccountId: z.string().min(1),
          legalName: z.string().trim().min(2).max(100).optional(),
          consentVersion: z.string(),
          idempotencyKey,
        })
        .parse(request.body);
      return moveNow(ctx, request.userId, body);
    });

    authed.post('/v1/withdrawals', async (request, reply) => {
      if (ctx.config.VAULT_MODE === 'linked_savings') {
        return reply.code(409).send({
          error: 'withdraw_at_bank',
          message: 'Your vault is your own savings account. Move money out from your bank’s app.',
        });
      }
      const body = z.object({ amountCents: z.number().int().positive(), idempotencyKey }).parse(request.body);
      const { entry, created } = requestWithdrawal(ctx, {
        userId: request.userId,
        amountCents: body.amountCents,
        idempotencyKey: `withdrawal:${body.idempotencyKey}`,
      });
      reply.code(created ? 201 : 200);
      return toApi(entry);
    });

    authed.post('/v1/withdrawals/:id/cancel', async (request) => {
      const { id } = z.object({ id: z.string() }).parse(request.params);
      return toApi(cancelWithdrawal(ctx, request.userId, id));
    });

    authed.get('/v1/ledger', async (request) => {
      const { limit } = z.object({ limit: z.coerce.number().int().min(1).max(200).default(50) }).parse(request.query);
      const rows = ctx.db
        .prepare('SELECT * FROM ledger_entries WHERE user_id = ? ORDER BY created_at DESC, rowid DESC LIMIT ?')
        .all(request.userId, limit) as LedgerEntry[];
      return { entries: rows.map(toApi) };
    });

    authed.get('/v1/transactions/gambling', async (request) => {
      const rows = ctx.db
        .prepare(
          `SELECT id, amount_cents, date, name, merchant_name, pending, gambling_reason FROM transactions
           WHERE user_id = ? AND is_gambling = 1 ORDER BY date DESC LIMIT 100`,
        )
        .all(request.userId) as Array<Record<string, unknown>>;
      return {
        transactions: rows.map((r) => ({
          id: r.id,
          amountCents: r.amount_cents,
          date: r.date,
          name: r.merchant_name ?? r.name,
          pending: r.pending === 1,
          reason: r.gambling_reason,
        })),
      };
    });

    authed.get('/v1/summary', async (request) => {
      const userId = request.userId;
      const balance = balanceCents(ctx, userId);
      const held = heldWithdrawalCents(ctx, userId);
      const counts = ctx.db
        .prepare(
          `SELECT
             SUM(CASE WHEN kind = 'redirect' THEN 1 ELSE 0 END) AS redirects,
             SUM(CASE WHEN kind = 'mirror' THEN 1 ELSE 0 END) AS mirrors
           FROM ledger_entries WHERE user_id = ? AND status = 'completed'`,
        )
        .get(userId) as { redirects: number | null; mirrors: number | null };
      const since = new Date(ctx.now().getTime() - 30 * 86_400_000).toISOString().slice(0, 10);
      const gambling = ctx.db
        .prepare(
          `SELECT COALESCE(SUM(CASE WHEN date >= ? THEN amount_cents ELSE 0 END), 0) AS spend30d,
                  MAX(date) AS lastDate
           FROM transactions WHERE user_id = ? AND is_gambling = 1 AND pending = 0 AND amount_cents > 0`,
        )
        .get(since, userId) as { spend30d: number; lastDate: string | null };
      const vault = ctx.config.VAULT_MODE === 'linked_savings' ? vaultSummary(ctx, userId) : null;
      return {
        vault,
        balanceCents: vault ? (vault.balanceCents ?? 0) : balance,
        // Custodial mode only: in linked-savings mode withdrawals happen at the user's bank.
        heldWithdrawalCents: vault ? 0 : held,
        availableToWithdrawCents: vault ? (vault.balanceCents ?? 0) : balance - held,
        redirectCount: counts.redirects ?? 0,
        mirrorCount: counts.mirrors ?? 0,
        gamblingSpend30dCents: gambling.spend30d,
        lastGamblingChargeDate: gambling.lastDate,
      };
    });
  });
}
