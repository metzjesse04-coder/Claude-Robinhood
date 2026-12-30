import { decrypt } from '../crypto.js';
import { recordEvent } from './partners.js';
import { autosaveSummary, claimSweepDeposit } from './autosave.js';
import type { LedgerEntry } from './ledger.js';
import type { AppContext, BankAccount, NormalizedTransaction } from './providers.js';
import type { UserRow } from './users.js';

/**
 * The Redirect Vault, linked-savings mode: the vault is the user's own savings
 * account (ideally at a separate online bank with no debit card), linked with
 * Plaid. Redirect never holds or moves the money. It:
 *  - shows the account's balance as the vault total;
 *  - records each redirect as "pending" until a deposit into the vault covers it;
 *  - checks in with the user when money leaves the vault.
 *
 * Later, a custodial or investing vault can replace this behind the same API
 * (see VAULT_MODE in config.ts).
 */

export interface AccountRow {
  id: string;
  user_id: string;
  item_id: string;
  name: string;
  official_name: string | null;
  mask: string | null;
  type: string;
  subtype: string | null;
  current_cents: number | null;
  available_cents: number | null;
  balance_as_of: string | null;
  is_vault: number;
  vault_since: string | null;
  /** From the connection (listAccounts joins it in): Redirect may move money from it. */
  for_transfers?: number;
}

export class VaultError extends Error {
  constructor(
    message: string,
    readonly statusCode = 400,
  ) {
    super(message);
  }
}

function dollars(cents: number): string {
  return `$${(cents / 100).toFixed(cents % 100 === 0 ? 0 : 2)}`;
}

export function accountToApi(a: AccountRow) {
  return {
    id: a.id,
    name: a.name,
    mask: a.mask,
    type: a.type,
    subtype: a.subtype,
    currentCents: a.current_cents,
    availableCents: a.available_cents,
    balanceAsOf: a.balance_as_of,
    isVault: a.is_vault === 1,
    /** Redirect can move money from this account (checking or savings linked for transfers). */
    canMoveMoney: a.for_transfers === 1 && a.type === 'depository' && (a.subtype === 'checking' || a.subtype === 'savings'),
  };
}

/** Saves the accounts on a connection, keeping which one is the vault. */
export function saveAccounts(ctx: AppContext, userId: string, itemId: string, accounts: BankAccount[]) {
  const now = ctx.now().toISOString();
  const upsert = ctx.db.prepare(
    `INSERT INTO accounts (id, user_id, item_id, name, official_name, mask, type, subtype, current_cents, available_cents, balance_as_of)
     VALUES (@id, @user_id, @item_id, @name, @official_name, @mask, @type, @subtype, @current_cents, @available_cents, @balance_as_of)
     ON CONFLICT(id) DO UPDATE SET
       name = excluded.name, official_name = excluded.official_name, mask = excluded.mask,
       type = excluded.type, subtype = excluded.subtype, current_cents = excluded.current_cents,
       available_cents = excluded.available_cents, balance_as_of = excluded.balance_as_of
     WHERE accounts.user_id = excluded.user_id`,
  );
  ctx.db.transaction(() => {
    for (const a of accounts) {
      upsert.run({
        id: a.accountId,
        user_id: userId,
        item_id: itemId,
        name: a.name,
        official_name: a.officialName,
        mask: a.mask,
        type: a.type,
        subtype: a.subtype,
        current_cents: a.currentCents,
        available_cents: a.availableCents,
        balance_as_of: now,
      });
    }
  })();
}

/** Re-reads a connection's accounts and balances from the bank. */
export async function refreshAccounts(ctx: AppContext, item: { id: string; user_id: string; access_token_enc: string }) {
  const accounts = await ctx.bank.getAccounts(decrypt(item.access_token_enc, ctx.config.ENCRYPTION_KEY));
  saveAccounts(ctx, item.user_id, item.id, accounts);
}

export function listAccounts(ctx: AppContext, userId: string): AccountRow[] {
  return ctx.db
    .prepare(
      `SELECT a.*, i.for_transfers FROM accounts a JOIN plaid_items i ON i.id = a.item_id
       WHERE a.user_id = ? ORDER BY a.is_vault DESC, a.type, a.name`,
    )
    .all(userId) as AccountRow[];
}

export function getVaultAccount(ctx: AppContext, userId: string): AccountRow | undefined {
  return ctx.db.prepare('SELECT * FROM accounts WHERE user_id = ? AND is_vault = 1').get(userId) as
    | AccountRow
    | undefined;
}

/** Makes one of the user's linked deposit accounts their vault. */
export function setVaultAccount(ctx: AppContext, userId: string, accountId: string): AccountRow {
  const account = ctx.db.prepare('SELECT * FROM accounts WHERE id = ? AND user_id = ?').get(accountId, userId) as
    | AccountRow
    | undefined;
  if (!account) throw new VaultError('No linked account with that id.', 404);
  if (account.type !== 'depository') {
    throw new VaultError('Your vault needs to be a savings or checking account, not a card or loan.', 422);
  }
  if (account.is_vault === 1) return account;
  ctx.db.transaction(() => {
    ctx.db.prepare('UPDATE accounts SET is_vault = 0, vault_since = NULL WHERE user_id = ?').run(userId);
    ctx.db
      .prepare('UPDATE accounts SET is_vault = 1, vault_since = ? WHERE id = ?')
      .run(ctx.now().toISOString(), accountId);
  })();
  return getVaultAccount(ctx, userId)!;
}

function sumLedger(ctx: AppContext, userId: string, status: string): number {
  const row = ctx.db
    .prepare(
      `SELECT COALESCE(SUM(amount_cents), 0) AS total FROM ledger_entries
       WHERE user_id = ? AND kind IN ('redirect', 'mirror') AND status = ?`,
    )
    .get(userId, status) as { total: number };
  return row.total;
}

/** What the app shows as "Your Redirect Vault". */
/** Withdrawals from the vault this size or more tell the user's partners. */
export const VAULT_ALERT_MIN_CENTS = 2_000;

/** The user has seen the latest money out of their vault. */
export function acknowledgeVaultWithdrawal(ctx: AppContext, userId: string) {
  ctx.db.prepare('UPDATE users SET vault_out_ack_at = ? WHERE id = ?').run(ctx.now().toISOString(), userId);
}

export function vaultSummary(ctx: AppContext, userId: string) {
  const autosave = autosaveSummary(ctx, userId);
  const ack = (ctx.db.prepare('SELECT vault_out_ack_at FROM users WHERE id = ?').get(userId) as
    | { vault_out_ack_at: string | null }
    | undefined)?.vault_out_ack_at;
  const account = getVaultAccount(ctx, userId);
  const lastOut = ctx.db
    .prepare(
      `SELECT amount_cents, date, created_at FROM vault_activity WHERE user_id = ? AND amount_cents < 0
       ORDER BY date DESC, created_at DESC LIMIT 1`,
    )
    .get(userId) as { amount_cents: number; date: string; created_at: string } | undefined;
  return {
    mode: ctx.config.VAULT_MODE,
    account: account
      ? { id: account.id, name: account.name, mask: account.mask, subtype: account.subtype }
      : null,
    balanceCents: account?.current_cents ?? null,
    balanceAsOf: account?.balance_as_of ?? null,
    /** Redirects the user still needs to move into the vault. */
    awaitingTransferCents: sumLedger(ctx, userId, 'pending'),
    /** Redirects covered by deposits that reached the vault. */
    redirectedCents: sumLedger(ctx, userId, 'completed'),
    lastWithdrawal: lastOut
      ? {
          amountCents: -lastOut.amount_cents,
          date: lastOut.date,
          /** Not yet seen in the app: show a gentle check-in. */
          isNew: -lastOut.amount_cents >= VAULT_ALERT_MIN_CENTS && (!ack || lastOut.created_at > ack),
        }
      : null,
    autosave,
  };
}

/**
 * Looks at posted transactions on the vault account:
 *  - money in pays off pending redirects, oldest first;
 *  - money out gets a supportive check-in.
 * Each transaction is handled once, and only if dated after the vault was set.
 */
export async function processVaultTransactions(ctx: AppContext, user: UserRow, transactions: NormalizedTransaction[]) {
  const vault = getVaultAccount(ctx, user.id);
  if (!vault?.vault_since) return { deposits: 0, withdrawals: 0, matchedCents: 0 };
  const since = new Date(new Date(vault.vault_since).getTime() - 86_400_000).toISOString().slice(0, 10);

  let deposits = 0;
  let withdrawals = 0;
  let matchedCents = 0;
  const messages: string[] = [];

  for (const tx of transactions) {
    if (tx.accountId !== vault.id || tx.pending || tx.amountCents === 0 || tx.date < since) continue;
    // Plaid: positive = money leaving the account. Ours: positive = into the vault.
    const amountCents = -tx.amountCents;
    const inserted = ctx.db
      .prepare(
        `INSERT OR IGNORE INTO vault_activity (transaction_id, user_id, account_id, amount_cents, date, created_at)
         VALUES (?, ?, ?, ?, ?, ?)`,
      )
      .run(tx.transactionId, user.id, vault.id, amountCents, tx.date, ctx.now().toISOString());
    if (inserted.changes !== 1) continue; // already handled

    if (amountCents > 0) {
      deposits += 1;
      // An automatic weekly transfer arriving: its saves are already counted.
      if (claimSweepDeposit(ctx, user.id, tx.transactionId, amountCents)) continue;
      const matched = matchDeposit(ctx, user.id, tx.transactionId, amountCents);
      matchedCents += matched;
      if (matched > 0) messages.push(`${dollars(matched)} made it into your vault. That's money you kept.`);
    } else {
      withdrawals += 1;
      if (-amountCents >= VAULT_ALERT_MIN_CENTS) {
        recordEvent(ctx, user.id, 'vault_withdrawal', null, `vault:${tx.transactionId}`);
      }
      messages.push(
        `We noticed ${dollars(-amountCents)} left your vault. Everything OK? If today is hard, the National Problem Gambling Helpline is open 24/7: 1-800-522-4700.`,
      );
    }
  }

  if (user.apns_token) {
    for (const body of messages) {
      await ctx.push.send(user.apns_token, { title: 'Redirect', body }).catch((err) => {
        ctx.log.warn({ err }, 'push failed');
      });
    }
  }
  return { deposits, withdrawals, matchedCents };
}

/** Marks pending redirects as completed, oldest first, while the deposit covers them. */
function matchDeposit(ctx: AppContext, userId: string, transactionId: string, depositCents: number): number {
  return ctx.db.transaction(() => {
    const pending = ctx.db
      .prepare(
        `SELECT * FROM ledger_entries WHERE user_id = ? AND kind IN ('redirect', 'mirror') AND status = 'pending'
         AND sweep_id IS NULL ORDER BY created_at, rowid`,
      )
      .all(userId) as LedgerEntry[];
    let remaining = depositCents;
    let matched = 0;
    const complete = ctx.db.prepare(
      `UPDATE ledger_entries SET status = 'completed', external_id = ? WHERE id = ? AND status = 'pending'`,
    );
    for (const entry of pending) {
      if (entry.amount_cents > remaining) break;
      complete.run(transactionId, entry.id);
      remaining -= entry.amount_cents;
      matched += entry.amount_cents;
    }
    ctx.db.prepare('UPDATE vault_activity SET matched_cents = ? WHERE transaction_id = ?').run(matched, transactionId);
    return matched;
  })();
}

/**
 * When a bank is linked again (for example to let Redirect move money from it),
 * Plaid makes a new connection with new account ids. Fold the old copies into
 * the new ones so nothing is counted twice, keep the vault and the "save from"
 * choice, and drop old connections left with no accounts. Returns those
 * connections' access tokens so the caller can revoke them at Plaid.
 */
export function mergeRelinkedAccounts(ctx: AppContext, userId: string, newItemId: string): string[] {
  return ctx.db.transaction(() => {
    const fresh = ctx.db.prepare('SELECT * FROM accounts WHERE item_id = ?').all(newItemId) as AccountRow[];
    const findOld = ctx.db.prepare(
      `SELECT * FROM accounts WHERE user_id = ? AND item_id != ? AND name = ? AND type = ?
       AND COALESCE(mask, '') = COALESCE(?, '') AND COALESCE(subtype, '') = COALESCE(?, '')`,
    );
    const touched = new Set<string>();
    const now = ctx.now().toISOString();
    for (const account of fresh) {
      for (const old of findOld.all(userId, newItemId, account.name, account.type, account.mask, account.subtype) as AccountRow[]) {
        touched.add(old.item_id);
        ctx.db.prepare('UPDATE users SET autosave_from_account = ? WHERE id = ? AND autosave_from_account = ?')
          .run(account.id, userId, old.id);
        ctx.db.prepare('DELETE FROM transactions WHERE account_id = ? AND user_id = ?').run(old.id, userId);
        ctx.db.prepare('DELETE FROM accounts WHERE id = ?').run(old.id);
        if (old.is_vault === 1) {
          // History from the new connection repeats what was already handled, so
          // only look at vault activity from now on.
          ctx.db.prepare('UPDATE accounts SET is_vault = 1, vault_since = ? WHERE id = ?').run(now, account.id);
        }
      }
    }
    const tokens: string[] = [];
    for (const itemId of touched) {
      const left = ctx.db.prepare('SELECT COUNT(*) AS n FROM accounts WHERE item_id = ?').get(itemId) as { n: number };
      if (left.n > 0) continue;
      const item = ctx.db.prepare('SELECT access_token_enc FROM plaid_items WHERE id = ?').get(itemId) as
        | { access_token_enc: string }
        | undefined;
      if (item) tokens.push(decrypt(item.access_token_enc, ctx.config.ENCRYPTION_KEY));
      ctx.db.prepare('DELETE FROM plaid_items WHERE id = ?').run(itemId);
    }
    return tokens;
  })();
}
