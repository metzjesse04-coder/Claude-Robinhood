import { decrypt, newId } from '../crypto.js';
import { deposit, type LedgerEntry } from './ledger.js';
import type { AppContext } from './providers.js';
import { getUser, type UserRow } from './users.js';
import { getVaultAccount, type AccountRow } from './vault.js';

/**
 * Automatic saving: the weekly sweep.
 *
 * Each "Save it instead" during the week is recorded as a pending redirect.
 * Once a week, everything pending is added up and moved in ONE transfer:
 *
 *   the user's checking ──debit──▶ (Plaid Transfer) ──credit──▶ the user's vault
 *
 * Redirect never holds the money: a licensed payments provider moves it
 * between two of the user's own accounts, with their standing permission.
 * One transfer a week (not one per urge) keeps fees to a few cents a week.
 */

/** Shown in the app and stored with the consent, so we can prove what was agreed. */
export const AUTOSAVE_CONSENT_VERSION = '2026-12-30';

export interface SweepRow {
  id: string;
  user_id: string;
  week: string;
  kind: 'weekly' | 'once';
  consent: string | null;
  amount_cents: number;
  from_account_id: string;
  to_account_id: string;
  status: 'debit_pending' | 'credit_pending' | 'completed' | 'skipped' | 'failed' | 'needs_attention';
  debit_id: string | null;
  credit_id: string | null;
  credit_attempts: number;
  note: string | null;
  claimed_transaction_id: string | null;
  created_at: string;
  updated_at: string;
}

export class AutosaveError extends Error {
  constructor(
    message: string,
    readonly statusCode = 400,
  ) {
    super(message);
  }
}

const MAX_CREDIT_ATTEMPTS = 3;

function dollars(cents: number): string {
  return `$${(cents / 100).toFixed(cents % 100 === 0 ? 0 : 2)}`;
}

/** The most recent sweep time at or before `now`. */
export function currentSweepTime(ctx: AppContext, now = ctx.now()): Date {
  const t = new Date(now);
  t.setUTCHours(ctx.config.SWEEP_HOUR_UTC, 0, 0, 0);
  if (ctx.config.SWEEP_EVERY === 'day') {
    if (t > now) t.setUTCDate(t.getUTCDate() - 1);
    return t;
  }
  const back = (t.getUTCDay() - ctx.config.SWEEP_WEEKDAY + 7) % 7;
  t.setUTCDate(t.getUTCDate() - back);
  if (t > now) t.setUTCDate(t.getUTCDate() - 7);
  return t;
}

/** The next sweep time after `now`. */
export function nextSweepTime(ctx: AppContext, now = ctx.now()): Date {
  const t = currentSweepTime(ctx, now);
  t.setUTCDate(t.getUTCDate() + (ctx.config.SWEEP_EVERY === 'day' ? 1 : 7));
  return t;
}

export function autosaveAvailable(ctx: AppContext): boolean {
  return ctx.mover !== null;
}

function getAccount(ctx: AppContext, userId: string, accountId: string): AccountRow | undefined {
  return ctx.db
    .prepare('SELECT a.*, i.for_transfers FROM accounts a JOIN plaid_items i ON i.id = a.item_id WHERE a.id = ? AND a.user_id = ?')
    .get(accountId, userId) as AccountRow | undefined;
}

/** Money can only be pulled from a checking account whose bank was linked for transfers. */
function assertCanPullFrom(account: AccountRow) {
  if (account.for_transfers !== 1) {
    throw new AutosaveError('Reconnect this bank so Redirect can move money from it.', 409);
  }
}

function accessTokenFor(ctx: AppContext, account: AccountRow): string {
  const item = ctx.db.prepare('SELECT access_token_enc FROM plaid_items WHERE id = ?').get(account.item_id) as
    | { access_token_enc: string }
    | undefined;
  if (!item) throw new AutosaveError('That bank connection is gone. Link it again.', 409);
  return decrypt(item.access_token_enc, ctx.config.ENCRYPTION_KEY);
}

/** Redirects waiting for the next sweep. */
function unsweptCents(ctx: AppContext, userId: string): number {
  const row = ctx.db
    .prepare(
      `SELECT COALESCE(SUM(amount_cents), 0) AS total FROM ledger_entries
       WHERE user_id = ? AND kind IN ('redirect', 'mirror') AND status = 'pending' AND sweep_id IS NULL`,
    )
    .get(userId) as { total: number };
  return row.total;
}

export function autosaveSummary(ctx: AppContext, userId: string) {
  const user = getUser(ctx, userId);
  const from = user.autosave_from_account ? getAccount(ctx, userId, user.autosave_from_account) : undefined;
  const enabled = Boolean(user.autosave_consented_at && from && autosaveAvailable(ctx));
  const inFlight = ctx.db
    .prepare(
      `SELECT COALESCE(SUM(amount_cents), 0) AS total FROM sweeps
       WHERE user_id = ? AND status IN ('debit_pending', 'credit_pending', 'needs_attention')`,
    )
    .get(userId) as { total: number };
  const last = ctx.db
    .prepare(`SELECT * FROM sweeps WHERE user_id = ? ORDER BY created_at DESC LIMIT 1`)
    .get(userId) as SweepRow | undefined;
  return {
    available: autosaveAvailable(ctx),
    /** One-time "Move it now" transfers need at least this much. */
    oneTimeMinCents: ctx.config.ONE_TIME_MIN_CENTS,
    /** Whether we already have the account holder's name (banks need it). */
    hasLegalName: Boolean(user.legal_name),
    /** Test systems only: the app may offer "Run this week's transfer now". */
    canRunNow: Boolean(ctx.mover?.simulateClear),
    enabled,
    consentVersion: AUTOSAVE_CONSENT_VERSION,
    fromAccount: from ? { id: from.id, name: from.name, mask: from.mask } : null,
    nextSweepAt: nextSweepTime(ctx).toISOString(),
    /** Saved this week; moves at nextSweepAt. */
    queuedCents: unsweptCents(ctx, userId),
    /** Already on its way to the vault. */
    inTransitCents: inFlight.total,
    lastSweep: last
      ? { amountCents: last.amount_cents, status: last.status, note: last.note, date: last.created_at, kind: last.kind }
      : null,
  };
}

/** Turns automatic saving on, from the checking account the user picked. */
export function enableAutosave(
  ctx: AppContext,
  userId: string,
  input: { fromAccountId: string; legalName: string; consentVersion: string },
) {
  if (!autosaveAvailable(ctx)) throw new AutosaveError('Automatic saving isn’t available yet.', 503);
  if (input.consentVersion !== AUTOSAVE_CONSENT_VERSION) {
    throw new AutosaveError('Please update the app and agree to the latest terms.', 409);
  }
  const from = getAccount(ctx, userId, input.fromAccountId);
  if (!from) throw new AutosaveError('No linked account with that id.', 404);
  if (from.type !== 'depository' || from.subtype !== 'checking') {
    throw new AutosaveError('Pick a checking account to save from.', 422);
  }
  assertCanPullFrom(from);
  const vault = getVaultAccount(ctx, userId);
  if (!vault) throw new AutosaveError('Choose your vault account first.', 409);
  if (vault.id === from.id) throw new AutosaveError('Your vault and the account you save from must be different.', 422);

  ctx.db
    .prepare('UPDATE users SET autosave_from_account = ?, legal_name = ?, autosave_consented_at = ? WHERE id = ?')
    .run(from.id, input.legalName.trim(), `${ctx.now().toISOString()} v${AUTOSAVE_CONSENT_VERSION}`, userId);
  return autosaveSummary(ctx, userId);
}

/** Turns automatic saving off. Anything already on its way still arrives. */
export function disableAutosave(ctx: AppContext, userId: string) {
  ctx.db.prepare('UPDATE users SET autosave_consented_at = NULL WHERE id = ?').run(userId);
  return autosaveSummary(ctx, userId);
}

async function notify(ctx: AppContext, user: UserRow, body: string) {
  if (!user.apns_token) return;
  await ctx.push.send(user.apns_token, { title: 'Redirect', body }).catch((err) => {
    ctx.log.warn({ err }, 'push failed');
  });
}

/**
 * Starts this week's sweep for every user who is due. Safe to call often:
 * each user gets at most one sweep per week.
 */
export async function startDueSweeps(ctx: AppContext) {
  const mover = ctx.mover;
  if (!mover) return { started: 0 };
  const week = currentSweepTime(ctx).toISOString();
  const users = ctx.db
    .prepare(
      `SELECT u.* FROM users u
       WHERE u.autosave_consented_at IS NOT NULL AND u.autosave_from_account IS NOT NULL
         AND NOT EXISTS (SELECT 1 FROM sweeps s WHERE s.user_id = u.id AND s.week = ?)
         AND EXISTS (SELECT 1 FROM ledger_entries l WHERE l.user_id = u.id AND l.status = 'pending'
                     AND l.kind IN ('redirect', 'mirror') AND l.sweep_id IS NULL AND l.created_at < ?)`,
    )
    .all(week, week) as UserRow[];

  let started = 0;
  for (const user of users) {
    try {
      if (await startSweep(ctx, user, week)) started += 1;
    } catch (err) {
      ctx.log.error({ err, userId: user.id }, 'sweep failed to start');
    }
  }
  return { started };
}

async function startSweep(ctx: AppContext, user: UserRow, week: string): Promise<boolean> {
  const vault = getVaultAccount(ctx, user.id);
  const from = getAccount(ctx, user.id, user.autosave_from_account!);
  if (!vault || !from) return false;

  // Everything saved before this week's sweep time, oldest first, up to the cap.
  const entries = ctx.db
    .prepare(
      `SELECT * FROM ledger_entries WHERE user_id = ? AND kind IN ('redirect', 'mirror') AND status = 'pending'
       AND sweep_id IS NULL AND created_at < ? ORDER BY created_at, rowid`,
    )
    .all(user.id, week) as LedgerEntry[];
  const included: LedgerEntry[] = [];
  let amount = 0;
  for (const e of entries) {
    if (amount + e.amount_cents > ctx.config.SWEEP_MAX_CENTS) break;
    included.push(e);
    amount += e.amount_cents;
  }
  if (amount <= 0) return false;

  const result = await startTransfer(ctx, user, { week, kind: 'weekly', from, vault, entries: included });
  if (result.declined) {
    await notify(
      ctx,
      user,
      `We skipped this week's ${dollars(amount)} transfer: ${result.declined} Your saves are still counted and we'll try again next week.`,
    );
  }
  return result.started;
}

/**
 * Claims the entries, then starts the debit from checking. If the debit is
 * declined (e.g. not enough in checking), nothing moved and the entries go
 * back in the queue.
 */
async function startTransfer(
  ctx: AppContext,
  user: UserRow,
  t: { week: string; kind: 'weekly' | 'once'; from: AccountRow; vault: AccountRow; entries: LedgerEntry[]; consent?: string },
): Promise<{ started: boolean; sweepId: string; declined?: string }> {
  const amount = t.entries.reduce((sum, e) => sum + e.amount_cents, 0);
  const now = ctx.now().toISOString();
  const sweepId = newId('swp');
  // Claim the week and the entries first, so a crash can't start two debits.
  ctx.db.transaction(() => {
    ctx.db
      .prepare(
        `INSERT INTO sweeps (id, user_id, week, kind, consent, amount_cents, from_account_id, to_account_id, status, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'debit_pending', ?, ?)`,
      )
      .run(sweepId, user.id, t.week, t.kind, t.consent ?? null, amount, t.from.id, t.vault.id, now, now);
    const assign = ctx.db.prepare('UPDATE ledger_entries SET sweep_id = ? WHERE id = ?');
    for (const e of t.entries) assign.run(sweepId, e.id);
  })();

  try {
    const { id, declined } = await ctx.mover!.startDebit({
      accessToken: accessTokenFor(ctx, t.from),
      accountId: t.from.id,
      amountCents: amount,
      legalName: user.legal_name ?? '',
      idempotencyKey: `${sweepId}:debit`,
    });
    if (declined) {
      releaseSweep(ctx, sweepId, 'skipped', declined);
      return { started: false, sweepId, declined };
    }
    ctx.db.prepare('UPDATE sweeps SET debit_id = ?, updated_at = ? WHERE id = ?').run(id, now, sweepId);
    return { started: true, sweepId };
  } catch (err) {
    releaseSweep(ctx, sweepId, 'failed', 'Could not start the transfer.');
    throw err;
  }
}

/**
 * "Move it now": one save, moved right away from the checking account the
 * user picked, with their authorization for this one transfer. Costs one
 * transfer fee, so it has a minimum (ONE_TIME_MIN_CENTS).
 */
export async function moveNow(
  ctx: AppContext,
  userId: string,
  input: { amountCents: number; fromAccountId: string; legalName?: string; consentVersion: string; idempotencyKey: string },
) {
  if (!autosaveAvailable(ctx)) throw new AutosaveError('Moving money for you isn’t available yet.', 503);
  if (input.consentVersion !== AUTOSAVE_CONSENT_VERSION) {
    throw new AutosaveError('Please update the app and agree to the latest terms.', 409);
  }
  if (input.amountCents < ctx.config.ONE_TIME_MIN_CENTS) {
    throw new AutosaveError(`One-time transfers start at ${dollars(ctx.config.ONE_TIME_MIN_CENTS)}.`, 422);
  }
  const from = getAccount(ctx, userId, input.fromAccountId);
  if (!from || from.type !== 'depository' || from.subtype !== 'checking') {
    throw new AutosaveError('Pick a checking account to move it from.', 422);
  }
  assertCanPullFrom(from);
  const vault = getVaultAccount(ctx, userId);
  if (!vault) throw new AutosaveError('Choose your vault account first.', 409);
  if (vault.id === from.id) throw new AutosaveError('Your vault and the account you move from must be different.', 422);
  if (input.legalName?.trim()) {
    ctx.db.prepare('UPDATE users SET legal_name = ? WHERE id = ?').run(input.legalName.trim(), userId);
  }
  const user = getUser(ctx, userId);
  if (!user.legal_name) throw new AutosaveError('Banks need the account holder’s name for transfers.', 422);

  const { entry, created } = await deposit(ctx, {
    userId,
    kind: 'redirect',
    amountCents: input.amountCents,
    idempotencyKey: `redirect:${input.idempotencyKey}`,
  });
  const week = `once:${input.idempotencyKey}`;
  const existing = ctx.db.prepare('SELECT * FROM sweeps WHERE user_id = ? AND week = ?').get(userId, week) as
    | SweepRow
    | undefined;
  let declined: string | undefined;
  if (!existing && created && entry.status === 'pending') {
    const consent = `${ctx.now().toISOString()} v${AUTOSAVE_CONSENT_VERSION} once ${dollars(input.amountCents)} from ${from.id}`;
    const result = await startTransfer(ctx, user, { week, kind: 'once', from, vault, entries: [entry], consent });
    declined = result.declined;
    // Test system only: let it clear straight away so the flow can be seen on a phone.
    if (result.started && ctx.mover?.simulateClear) await clearForTesting(ctx, result.sweepId);
  }
  const sweep = ctx.db.prepare('SELECT * FROM sweeps WHERE user_id = ? AND week = ?').get(userId, week) as
    | SweepRow
    | undefined;
  return {
    amountCents: input.amountCents,
    fromAccount: { id: from.id, name: from.name, mask: from.mask },
    /** on_its_way | completed | declined (then the save waits for the weekly transfer) */
    status: !sweep || sweep.status === 'skipped' || sweep.status === 'failed'
      ? 'declined'
      : sweep.status === 'completed'
        ? 'completed'
        : 'on_its_way',
    message: declined ?? sweep?.note ?? null,
    autosave: autosaveSummary(ctx, userId),
  };
}

/** Test systems only: clears each leg of a transfer at once. */
async function clearForTesting(ctx: AppContext, sweepId: string) {
  const mover = ctx.mover!;
  for (let i = 0; i < 3; i++) {
    const sweep = ctx.db.prepare('SELECT * FROM sweeps WHERE id = ?').get(sweepId) as SweepRow;
    if (sweep.status === 'debit_pending' && sweep.debit_id) await mover.simulateClear!(sweep.debit_id, 'debit');
    else if (sweep.status === 'credit_pending' && sweep.credit_id) await mover.simulateClear!(sweep.credit_id, 'credit');
    else break;
    await advanceSweep(ctx, ctx.db.prepare('SELECT * FROM sweeps WHERE id = ?').get(sweepId) as SweepRow);
  }
}

/**
 * Test systems only: runs the user's sweep right away and makes each leg
 * clear instantly, so the whole flow can be tried on a phone in seconds.
 */
export async function runSweepNowForTesting(ctx: AppContext, userId: string) {
  const mover = ctx.mover;
  if (!mover?.simulateClear) throw new AutosaveError('Only available on the test system.', 404);
  const user = getUser(ctx, userId);
  if (!user.autosave_consented_at || !user.autosave_from_account) {
    throw new AutosaveError('Turn on automatic saving first.', 409);
  }
  const week = `test-${ctx.now().toISOString()}`;
  if (!(await startSweep(ctx, user, week))) return autosaveSummary(ctx, userId);
  const sweep = ctx.db.prepare('SELECT id FROM sweeps WHERE user_id = ? AND week = ?').get(userId, week) as { id: string };
  await clearForTesting(ctx, sweep.id);
  return autosaveSummary(ctx, userId);
}

/** Ends a sweep that didn't move money and puts its saves back in the queue. */
function releaseSweep(ctx: AppContext, sweepId: string, status: 'skipped' | 'failed', note: string) {
  ctx.db.transaction(() => {
    ctx.db
      .prepare('UPDATE sweeps SET status = ?, note = ?, updated_at = ? WHERE id = ?')
      .run(status, note, ctx.now().toISOString(), sweepId);
    ctx.db
      .prepare(`UPDATE ledger_entries SET sweep_id = NULL WHERE sweep_id = ? AND status = 'pending'`)
      .run(sweepId);
  })();
}

/** Moves every in-flight sweep along: debit cleared → send the credit; credit landed → done. */
export async function advanceSweeps(ctx: AppContext) {
  const mover = ctx.mover;
  if (!mover) return { completed: 0 };
  const sweeps = ctx.db
    .prepare(`SELECT * FROM sweeps WHERE status IN ('debit_pending', 'credit_pending')`)
    .all() as SweepRow[];
  let completed = 0;
  for (const sweep of sweeps) {
    try {
      if (await advanceSweep(ctx, sweep)) completed += 1;
    } catch (err) {
      ctx.log.error({ err, sweepId: sweep.id }, 'sweep step failed');
    }
  }
  return { completed };
}

async function advanceSweep(ctx: AppContext, sweep: SweepRow): Promise<boolean> {
  const mover = ctx.mover!;
  const user = getUser(ctx, sweep.user_id);
  const now = ctx.now().toISOString();

  if (sweep.status === 'debit_pending') {
    if (!sweep.debit_id) return false;
    const debit = await mover.status(sweep.debit_id, 'debit');
    if (debit.status === 'failed') {
      releaseSweep(ctx, sweep.id, 'failed', debit.reason ?? 'Your bank returned the transfer.');
      await notify(
        ctx,
        user,
        sweep.kind === 'once'
          ? `Your bank didn't send the ${dollars(sweep.amount_cents)}. It's still counted as saved; you can move it yourself${user.autosave_consented_at ? ', or it goes with this week’s transfer' : ''}.`
          : `Your bank didn't send this week's ${dollars(sweep.amount_cents)}. Your saves are still counted and we'll try again next week.`,
      );
      return false;
    }
    if (debit.status !== 'done') return false;
    await sendCredit(ctx, sweep, user);
    return false;
  }

  // credit_pending
  if (!sweep.credit_id) {
    await sendCredit(ctx, sweep, user);
    return false;
  }
  const credit = await mover.status(sweep.credit_id, 'credit');
  if (credit.status === 'failed') {
    // The money left checking but didn't reach the vault: try again, then get a human.
    ctx.db
      .prepare('UPDATE sweeps SET credit_id = NULL, note = ?, updated_at = ? WHERE id = ?')
      .run(credit.reason ?? 'Credit failed', now, sweep.id);
    await sendCredit(ctx, { ...sweep, credit_id: null }, user);
    return false;
  }
  if (credit.status !== 'done') return false;

  ctx.db.transaction(() => {
    ctx.db.prepare(`UPDATE sweeps SET status = 'completed', updated_at = ? WHERE id = ?`).run(now, sweep.id);
    ctx.db
      .prepare(`UPDATE ledger_entries SET status = 'completed', external_id = ? WHERE sweep_id = ? AND status = 'pending'`)
      .run(sweep.id, sweep.id);
  })();
  await notify(
    ctx,
    user,
    sweep.kind === 'once'
      ? `${dollars(sweep.amount_cents)} landed in your vault. That's money you kept.`
      : `${dollars(sweep.amount_cents)} landed in your vault this week. That's money you kept.`,
  );
  return true;
}

async function sendCredit(ctx: AppContext, sweep: SweepRow, user: UserRow) {
  const now = ctx.now().toISOString();
  if (sweep.credit_attempts >= MAX_CREDIT_ATTEMPTS) {
    ctx.db
      .prepare(`UPDATE sweeps SET status = 'needs_attention', updated_at = ? WHERE id = ?`)
      .run(now, sweep.id);
    ctx.log.error({ sweepId: sweep.id, userId: user.id }, 'sweep credit keeps failing: needs a person');
    await notify(
      ctx,
      user,
      `We're having trouble delivering ${dollars(sweep.amount_cents)} to your vault. It's safe, and we're on it; we'll be in touch.`,
    );
    return;
  }
  const vault = getAccount(ctx, user.id, sweep.to_account_id);
  if (!vault) {
    ctx.db.prepare(`UPDATE sweeps SET status = 'needs_attention', note = ?, updated_at = ? WHERE id = ?`)
      .run('Vault account unlinked mid-sweep', now, sweep.id);
    ctx.log.error({ sweepId: sweep.id }, 'vault account unlinked mid-sweep: needs a person');
    return;
  }
  const attempt = sweep.credit_attempts + 1;
  ctx.db
    .prepare(`UPDATE sweeps SET status = 'credit_pending', credit_attempts = ?, updated_at = ? WHERE id = ?`)
    .run(attempt, now, sweep.id);
  const { id, declined } = await ctx.mover!.startCredit({
    accessToken: accessTokenFor(ctx, vault),
    accountId: vault.id,
    amountCents: sweep.amount_cents,
    legalName: user.legal_name ?? '',
    idempotencyKey: `${sweep.id}:credit:${attempt}`,
  });
  if (declined) {
    ctx.db.prepare('UPDATE sweeps SET note = ?, updated_at = ? WHERE id = ?').run(declined, now, sweep.id);
    return; // retried on the next pass
  }
  ctx.db.prepare('UPDATE sweeps SET credit_id = ?, updated_at = ? WHERE id = ?').run(id, now, sweep.id);
}

/**
 * When a vault deposit is a sweep arriving, it was already counted: claim it
 * so it isn't matched against other pending saves. Returns true if claimed.
 */
export function claimSweepDeposit(ctx: AppContext, userId: string, transactionId: string, amountCents: number): boolean {
  const sweep = ctx.db
    .prepare(
      `SELECT id FROM sweeps WHERE user_id = ? AND amount_cents = ? AND claimed_transaction_id IS NULL
       AND status IN ('credit_pending', 'completed', 'needs_attention') ORDER BY created_at LIMIT 1`,
    )
    .get(userId, amountCents) as { id: string } | undefined;
  if (!sweep) return false;
  ctx.db.prepare('UPDATE sweeps SET claimed_transaction_id = ? WHERE id = ?').run(transactionId, sweep.id);
  return true;
}
