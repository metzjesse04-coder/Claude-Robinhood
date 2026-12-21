import { decrypt } from '../crypto.js';
import { deposit, findByIdempotencyKey, recordSkipped } from './ledger.js';
import type { AppContext, NormalizedTransaction } from './providers.js';
import type { UserRow } from './users.js';

export type MirrorDecision =
  | { action: 'transfer'; amountCents: number }
  | { action: 'skip'; reason: 'daily_cap' | 'low_balance' | 'balance_unknown' | 'zero'; amountCents: number };

/**
 * Mirror savings: when a gambling charge posts, move a matching amount into
 * the emergency fund. Pure function so the safety rules are easy to test.
 *
 * Safety rules:
 *  - never more than the user's daily cap;
 *  - never if it would leave checking below the buffer (no overdrafts);
 *  - never if the bank can't tell us the balance.
 */
export function decideMirror(input: {
  gambleCents: number;
  percent: number;
  dailyCapCents: number;
  alreadyMirroredTodayCents: number;
  availableBalanceCents: number | null;
  bufferCents: number;
}): MirrorDecision {
  const wanted = Math.round((input.gambleCents * input.percent) / 100);
  const remainingToday = Math.max(0, input.dailyCapCents - input.alreadyMirroredTodayCents);
  if (wanted <= 0) return { action: 'skip', reason: 'zero', amountCents: 0 };
  if (remainingToday <= 0) return { action: 'skip', reason: 'daily_cap', amountCents: wanted };

  const amountCents = Math.min(wanted, remainingToday);
  if (input.availableBalanceCents === null) {
    return { action: 'skip', reason: 'balance_unknown', amountCents };
  }
  if (input.availableBalanceCents - amountCents < input.bufferCents) {
    return { action: 'skip', reason: 'low_balance', amountCents };
  }
  return { action: 'transfer', amountCents };
}

function dollars(cents: number): string {
  return `$${(cents / 100).toFixed(cents % 100 === 0 ? 0 : 2)}`;
}

function mirroredTodayCents(ctx: AppContext, userId: string): number {
  const now = ctx.now();
  const startOfDay = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate())).toISOString();
  const row = ctx.db
    .prepare(
      `SELECT COALESCE(SUM(amount_cents), 0) AS total FROM ledger_entries
       WHERE user_id = ? AND kind = 'mirror' AND status IN ('pending', 'completed') AND created_at >= ?`,
    )
    .get(userId, startOfDay) as { total: number };
  return row.total;
}

/** Called once for each newly posted gambling charge. */
export async function handleGamblingCharge(
  ctx: AppContext,
  user: UserRow,
  item: { access_token_enc: string },
  tx: NormalizedTransaction,
  merchantLabel: string,
): Promise<MirrorDecision | null> {
  if (!user.mirror_enabled) return null;

  const idempotencyKey = `mirror:${tx.transactionId}`;
  if (findByIdempotencyKey(ctx, user.id, idempotencyKey)) return null; // already handled

  let availableBalanceCents: number | null = null;
  try {
    availableBalanceCents = await ctx.bank.getAvailableBalanceCents(
      decrypt(item.access_token_enc, ctx.config.ENCRYPTION_KEY),
      tx.accountId,
    );
  } catch (error) {
    ctx.log.warn({ err: error, transactionId: tx.transactionId }, 'balance check failed; skipping mirror');
  }

  const decision = decideMirror({
    gambleCents: tx.amountCents,
    percent: user.mirror_percent,
    dailyCapCents: user.mirror_daily_cap_cents,
    alreadyMirroredTodayCents: mirroredTodayCents(ctx, user.id),
    availableBalanceCents,
    bufferCents: ctx.config.MIRROR_BALANCE_BUFFER_CENTS,
  });

  const charge = `We noticed a ${dollars(tx.amountCents)} charge at ${merchantLabel}.`;
  let body: string | null = null;

  if (decision.action === 'transfer') {
    const { entry } = await deposit(ctx, {
      userId: user.id,
      kind: 'mirror',
      amountCents: decision.amountCents,
      idempotencyKey,
      sourceTransactionId: tx.transactionId,
      accountId: tx.accountId,
    });
    if (entry.status !== 'failed') {
      body =
        ctx.config.VAULT_MODE === 'linked_savings'
          ? `${charge} Match it by moving ${dollars(decision.amountCents)} into your vault. One slip doesn't erase your progress.`
          : `${charge} As you set up, ${dollars(decision.amountCents)} is going to your emergency fund. One slip doesn't erase your progress.`;
    }
  } else {
    recordSkipped(ctx, {
      userId: user.id,
      kind: 'mirror',
      amountCents: decision.amountCents,
      idempotencyKey,
      sourceTransactionId: tx.transactionId,
      note: decision.reason,
    });
    if (decision.reason === 'low_balance' || decision.reason === 'balance_unknown') {
      body = `${charge} We didn't move any money this time, to protect your checking balance. If you want to talk, call 1-800-GAMBLER.`;
    }
  }

  if (body && user.apns_token) {
    await ctx.push.send(user.apns_token, { title: 'Redirect', body }).catch((error) => {
      ctx.log.warn({ err: error }, 'push failed');
    });
  }
  return decision;
}
