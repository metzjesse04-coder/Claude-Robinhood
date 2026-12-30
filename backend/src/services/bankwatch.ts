import type { AppContext } from './providers.js';

const DAY = 86_400_000;

export interface GamblingCharge {
  id: string;
  date: string;
  amountCents: number;
  merchant: string;
  /** Found since the user last looked at the list. */
  isNew: boolean;
}

/**
 * "Bank watch": gambling payments found in the user's linked bank accounts, and a
 * bet-free streak checked against them. Works with any linked account (checking
 * included), no matter which apps the user blocked on their phone.
 */
const SPENDING = `(type = 'credit' OR (type = 'depository' AND subtype = 'checking'))`;

export function bankWatchSummary(ctx: AppContext, userId: string) {
  const items = ctx.db
    .prepare('SELECT MIN(created_at) AS first FROM plaid_items WHERE user_id = ?')
    .get(userId) as { first: string | null };
  if (!items.first) return { watching: false as const };

  // Betting is paid from checking accounts and cards, so only those count. A
  // savings account alone would show a long "bet-free" history that proves nothing.
  const accounts = ctx.db
    .prepare(`SELECT COUNT(*) AS n FROM accounts WHERE user_id = ? AND ${SPENDING}`)
    .get(userId) as { n: number };
  if (accounts.n === 0) return { watching: false as const, needsSpendingAccount: true };
  const ack = (ctx.db.prepare('SELECT bank_watch_ack_at FROM users WHERE id = ?').get(userId) as {
    bank_watch_ack_at: string | null;
  }).bank_watch_ack_at;

  // Posted money-out gambling charges. Refunds and pending charges don't count.
  const where = `user_id = ? AND is_gambling = 1 AND pending = 0 AND amount_cents > 0`;
  const last = ctx.db.prepare(`SELECT MAX(date) AS d FROM transactions WHERE ${where}`).get(userId) as {
    d: string | null;
  };
  const history = ctx.db
    .prepare(
      `SELECT MIN(t.date) AS d FROM transactions t JOIN accounts a ON a.id = t.account_id
       WHERE t.user_id = ? AND (a.type = 'credit' OR (a.type = 'depository' AND a.subtype = 'checking'))`,
    )
    .get(userId) as { d: string | null };
  const today = ctx.now();
  const since = (days: number) => new Date(today.getTime() - days * DAY).toISOString().slice(0, 10);
  const spend = (days: number) =>
    (ctx.db.prepare(`SELECT COALESCE(SUM(amount_cents), 0) AS n FROM transactions WHERE ${where} AND date >= ?`).get(
      userId,
      since(days),
    ) as { n: number }).n;

  // Bet-free since the day after the last charge; with none, since the start of
  // the bank history Plaid returned (up to two years), or the day the bank was linked.
  const betFreeSince = last.d
    ? new Date(new Date(`${last.d}T00:00:00Z`).getTime() + DAY).toISOString().slice(0, 10)
    : (history.d ?? items.first.slice(0, 10));
  const betFreeDays = Math.max(
    0,
    Math.floor((Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate()) -
      new Date(`${betFreeSince}T00:00:00Z`).getTime()) / DAY),
  );

  const rows = ctx.db
    .prepare(
      `SELECT id, date, amount_cents, name, merchant_name, gambling_reason, created_at FROM transactions
       WHERE ${where} AND date >= ? ORDER BY date DESC, created_at DESC LIMIT 50`,
    )
    .all(userId, since(365)) as Array<{
    id: string;
    date: string;
    amount_cents: number;
    name: string;
    merchant_name: string | null;
    gambling_reason: string | null;
    created_at: string;
  }>;
  // Only charges from around the link date on can be "new": the first sync brings
  // up to two years of history, which the user already knows about.
  const linkCutoff = new Date(new Date(items.first).getTime() - 3 * DAY).toISOString().slice(0, 10);
  const charges: GamblingCharge[] = rows.map((r) => ({
    id: r.id,
    date: r.date,
    amountCents: r.amount_cents,
    merchant: merchantLabel(r),
    isNew: ack !== null && r.created_at > ack && r.date >= linkCutoff,
  }));

  return {
    watching: true as const,
    accountsWatched: accounts.n,
    /** False for the first minutes after linking, while Plaid gathers the history. */
    historyReady: history.d !== null || ctx.now().getTime() - new Date(items.first).getTime() > DAY,
    watchingSince: items.first,
    historyFrom: history.d,
    lastChargeDate: last.d,
    betFreeSince,
    betFreeDays,
    spend30dCents: spend(30),
    spend365dCents: spend(365),
    newCharges: charges.filter((c) => c.isNew).length,
    charges,
  };
}

/** The user has seen the list: what's there now is no longer "new". */
export function acknowledgeBankWatch(ctx: AppContext, userId: string) {
  ctx.db.prepare('UPDATE users SET bank_watch_ack_at = ? WHERE id = ?').run(ctx.now().toISOString(), userId);
}

/** Starts the "new" clock the first time a bank is linked, so old history isn't flagged as new. */
export function startBankWatch(ctx: AppContext, userId: string) {
  ctx.db
    .prepare('UPDATE users SET bank_watch_ack_at = COALESCE(bank_watch_ack_at, ?) WHERE id = ?')
    .run(ctx.now().toISOString(), userId);
}

export function merchantLabel(r: { name: string; merchant_name: string | null; gambling_reason: string | null }) {
  const reason = r.gambling_reason ?? '';
  if (reason.startsWith('merchant:')) return reason.slice('merchant:'.length);
  return r.merchant_name ?? r.name;
}
