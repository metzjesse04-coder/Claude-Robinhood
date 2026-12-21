import { newId } from '../crypto.js';
import type { AppContext } from './providers.js';

export type LedgerKind = 'redirect' | 'mirror' | 'withdrawal';
export type LedgerStatus = 'pending' | 'completed' | 'failed' | 'held' | 'canceled' | 'skipped';

export interface LedgerEntry {
  id: string;
  user_id: string;
  kind: LedgerKind;
  amount_cents: number;
  status: LedgerStatus;
  idempotency_key: string;
  source_transaction_id: string | null;
  external_id: string | null;
  available_at: string | null;
  note: string | null;
  created_at: string;
}

export class LedgerError extends Error {
  constructor(
    message: string,
    readonly statusCode = 400,
  ) {
    super(message);
  }
}

export function toApi(entry: LedgerEntry) {
  return {
    id: entry.id,
    kind: entry.kind,
    amountCents: entry.amount_cents,
    status: entry.status,
    availableAt: entry.available_at,
    note: entry.note,
    createdAt: entry.created_at,
  };
}

export function findByIdempotencyKey(ctx: AppContext, userId: string, key: string): LedgerEntry | undefined {
  return ctx.db
    .prepare('SELECT * FROM ledger_entries WHERE user_id = ? AND idempotency_key = ?')
    .get(userId, key) as LedgerEntry | undefined;
}

function getEntry(ctx: AppContext, id: string): LedgerEntry {
  return ctx.db.prepare('SELECT * FROM ledger_entries WHERE id = ?').get(id) as LedgerEntry;
}

/** Money that has actually arrived in the emergency fund. */
export function balanceCents(ctx: AppContext, userId: string): number {
  const row = ctx.db
    .prepare(`SELECT COALESCE(SUM(amount_cents), 0) AS total FROM ledger_entries WHERE user_id = ? AND status = 'completed'`)
    .get(userId) as { total: number };
  return row.total;
}

/** Withdrawals requested but still inside the cooling-off hold (or being paid out). */
export function heldWithdrawalCents(ctx: AppContext, userId: string): number {
  const row = ctx.db
    .prepare(
      `SELECT COALESCE(SUM(-amount_cents), 0) AS total FROM ledger_entries
       WHERE user_id = ? AND kind = 'withdrawal' AND status IN ('held', 'pending')`,
    )
    .get(userId) as { total: number };
  return row.total;
}

interface NewEntry {
  userId: string;
  kind: LedgerKind;
  amountCents: number;
  status: LedgerStatus;
  idempotencyKey: string;
  sourceTransactionId?: string | null;
  availableAt?: string | null;
  note?: string | null;
}

/** Inserts an entry, or returns the existing one with the same idempotency key. */
function insertOnce(ctx: AppContext, entry: NewEntry): { entry: LedgerEntry; created: boolean } {
  const id = newId('led');
  const result = ctx.db
    .prepare(
      `INSERT OR IGNORE INTO ledger_entries
         (id, user_id, kind, amount_cents, status, idempotency_key, source_transaction_id, available_at, note, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    )
    .run(
      id,
      entry.userId,
      entry.kind,
      entry.amountCents,
      entry.status,
      entry.idempotencyKey,
      entry.sourceTransactionId ?? null,
      entry.availableAt ?? null,
      entry.note ?? null,
      ctx.now().toISOString(),
    );
  if (result.changes === 1) return { entry: getEntry(ctx, id), created: true };
  return { entry: findByIdempotencyKey(ctx, entry.userId, entry.idempotencyKey)!, created: false };
}

/**
 * Moves money from checking into the emergency fund. Safe to retry: the same
 * idempotency key always returns the same entry and never moves money twice.
 */
export async function deposit(
  ctx: AppContext,
  params: {
    userId: string;
    kind: 'redirect' | 'mirror';
    amountCents: number;
    idempotencyKey: string;
    sourceTransactionId?: string | null;
    accountId?: string | null;
  },
): Promise<{ entry: LedgerEntry; created: boolean }> {
  if (!Number.isInteger(params.amountCents) || params.amountCents <= 0) {
    throw new LedgerError('Amount must be a positive whole number of cents.');
  }
  const { entry, created } = insertOnce(ctx, { ...params, status: 'pending' });
  if (!created) return { entry, created };

  try {
    const result = await ctx.transfers.deposit({
      userId: params.userId,
      amountCents: params.amountCents,
      idempotencyKey: params.idempotencyKey,
      accountId: params.accountId ?? null,
    });
    ctx.db
      .prepare('UPDATE ledger_entries SET status = ?, external_id = ? WHERE id = ?')
      .run(result.status, result.externalId || null, entry.id);
  } catch (error) {
    ctx.log.error({ err: error, entryId: entry.id }, 'deposit failed');
    ctx.db
      .prepare(`UPDATE ledger_entries SET status = 'failed', note = ? WHERE id = ?`)
      .run('Transfer provider error', entry.id);
  }
  return { entry: getEntry(ctx, entry.id), created };
}

/** Records a transfer we decided not to make (kept for the user's history). */
export function recordSkipped(
  ctx: AppContext,
  params: { userId: string; kind: LedgerKind; amountCents: number; idempotencyKey: string; sourceTransactionId?: string; note: string },
): LedgerEntry {
  return insertOnce(ctx, { ...params, status: 'skipped' }).entry;
}

/**
 * Requests a withdrawal. It waits WITHDRAWAL_HOLD_HOURS before paying out, so a
 * late-night urge can't empty the fund; the user can cancel it any time before.
 */
export function requestWithdrawal(
  ctx: AppContext,
  params: { userId: string; amountCents: number; idempotencyKey: string },
): { entry: LedgerEntry; created: boolean } {
  if (!Number.isInteger(params.amountCents) || params.amountCents <= 0) {
    throw new LedgerError('Amount must be a positive whole number of cents.');
  }
  return ctx.db.transaction(() => {
    const existing = findByIdempotencyKey(ctx, params.userId, params.idempotencyKey);
    if (existing) return { entry: existing, created: false };

    const available = balanceCents(ctx, params.userId) - heldWithdrawalCents(ctx, params.userId);
    if (params.amountCents > available) {
      throw new LedgerError('That is more than is available to withdraw.', 422);
    }
    const availableAt = new Date(ctx.now().getTime() + ctx.config.WITHDRAWAL_HOLD_HOURS * 3_600_000);
    return insertOnce(ctx, {
      userId: params.userId,
      kind: 'withdrawal',
      amountCents: -params.amountCents,
      status: 'held',
      idempotencyKey: params.idempotencyKey,
      availableAt: availableAt.toISOString(),
    });
  })();
}

export function cancelWithdrawal(ctx: AppContext, userId: string, entryId: string): LedgerEntry {
  const result = ctx.db
    .prepare(
      `UPDATE ledger_entries SET status = 'canceled'
       WHERE id = ? AND user_id = ? AND kind = 'withdrawal' AND status = 'held'`,
    )
    .run(entryId, userId);
  if (result.changes !== 1) throw new LedgerError('No withdrawal on hold with that id.', 404);
  return getEntry(ctx, entryId);
}

/** Pays out withdrawals whose hold has ended. Run this on a timer. */
export async function releaseDueWithdrawals(ctx: AppContext): Promise<number> {
  const due = ctx.db
    .prepare(`SELECT * FROM ledger_entries WHERE kind = 'withdrawal' AND status = 'held' AND available_at <= ?`)
    .all(ctx.now().toISOString()) as LedgerEntry[];

  let released = 0;
  for (const entry of due) {
    // Claim it first so two workers never pay out the same withdrawal.
    const claim = ctx.db
      .prepare(`UPDATE ledger_entries SET status = 'pending' WHERE id = ? AND status = 'held'`)
      .run(entry.id);
    if (claim.changes !== 1) continue;
    try {
      const result = await ctx.transfers.withdraw({
        userId: entry.user_id,
        amountCents: -entry.amount_cents,
        idempotencyKey: entry.idempotency_key,
      });
      ctx.db
        .prepare('UPDATE ledger_entries SET status = ?, external_id = ? WHERE id = ?')
        .run(result.status, result.externalId || null, entry.id);
      if (result.status !== 'failed') released += 1;
    } catch (error) {
      ctx.log.error({ err: error, entryId: entry.id }, 'withdrawal failed');
      ctx.db.prepare(`UPDATE ledger_entries SET status = 'failed', note = ? WHERE id = ?`).run('Transfer provider error', entry.id);
    }
  }
  return released;
}
