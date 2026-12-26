import { decrypt } from '../crypto.js';
import { classifyTransaction } from '../detection/gambling.js';
import { handleGamblingCharge } from './mirror.js';
import { recordEvent } from './partners.js';
import type { AppContext, NormalizedTransaction } from './providers.js';
import { getUser } from './users.js';
import { processVaultTransactions, refreshAccounts } from './vault.js';

export interface ItemRow {
  id: string;
  user_id: string;
  plaid_item_id: string;
  access_token_enc: string;
  cursor: string | null;
  created_at: string;
}

/** Charges dated this many days before linking still count (cards post late). */
const LINK_GRACE_DAYS = 3;

export function findItemByPlaidId(ctx: AppContext, plaidItemId: string): ItemRow | undefined {
  return ctx.db.prepare('SELECT * FROM plaid_items WHERE plaid_item_id = ?').get(plaidItemId) as ItemRow | undefined;
}

/**
 * Pulls new, changed and removed transactions for one bank connection
 * (Plaid /transactions/sync), stores them, and runs mirror savings on new
 * posted gambling charges.
 *
 * Only charges from around the link date onward are mirrored: the first sync
 * returns up to two years of history, which must never trigger transfers.
 */
export async function syncItem(ctx: AppContext, itemId: string) {
  const item = ctx.db.prepare('SELECT * FROM plaid_items WHERE id = ?').get(itemId) as ItemRow | undefined;
  if (!item) throw new Error(`Unknown item ${itemId}`);
  const accessToken = decrypt(item.access_token_enc, ctx.config.ENCRYPTION_KEY);

  // Fetch every page first, then save, so a failure part-way leaves the cursor unchanged.
  const added: NormalizedTransaction[] = [];
  const modified: NormalizedTransaction[] = [];
  const removed: string[] = [];
  let cursor = item.cursor;
  for (;;) {
    const page = await ctx.bank.syncTransactions(accessToken, cursor);
    added.push(...page.added);
    modified.push(...page.modified);
    removed.push(...page.removed);
    cursor = page.nextCursor;
    if (!page.hasMore) break;
  }

  const now = ctx.now().toISOString();
  const mirrorFrom = new Date(new Date(item.created_at).getTime() - LINK_GRACE_DAYS * 86_400_000)
    .toISOString()
    .slice(0, 10);
  const candidates: Array<{ tx: NormalizedTransaction; label: string }> = [];

  const insert = ctx.db.prepare(
    `INSERT INTO transactions
       (id, user_id, item_id, account_id, amount_cents, date, name, merchant_name, pending, category, is_gambling, gambling_reason, created_at)
     VALUES (@id, @user_id, @item_id, @account_id, @amount_cents, @date, @name, @merchant_name, @pending, @category, @is_gambling, @gambling_reason, @created_at)
     ON CONFLICT(id) DO UPDATE SET
       amount_cents = excluded.amount_cents, date = excluded.date, name = excluded.name,
       merchant_name = excluded.merchant_name, pending = excluded.pending, category = excluded.category,
       is_gambling = excluded.is_gambling, gambling_reason = excluded.gambling_reason`,
  );
  const remove = ctx.db.prepare('DELETE FROM transactions WHERE id = ? AND user_id = ?');

  ctx.db.transaction(() => {
    for (const tx of [...added, ...modified]) {
      const match = classifyTransaction(tx);
      insert.run({
        id: tx.transactionId,
        user_id: item.user_id,
        item_id: item.id,
        account_id: tx.accountId,
        amount_cents: tx.amountCents,
        date: tx.date,
        name: tx.name,
        merchant_name: tx.merchantName,
        pending: tx.pending ? 1 : 0,
        category: tx.category,
        is_gambling: match.isGambling ? 1 : 0,
        gambling_reason: match.isGambling ? `${match.reason}:${match.matched}` : null,
        created_at: now,
      });
      // Act only on posted money-out charges, so a pending charge that later
      // posts under a new id isn't counted twice.
      if (match.isGambling && !tx.pending && tx.amountCents > 0 && tx.date >= mirrorFrom) {
        candidates.push({ tx, label: match.reason === 'merchant' ? match.matched : (tx.merchantName ?? tx.name) });
      }
    }
    for (const id of removed) remove.run(id, item.user_id);
    ctx.db.prepare('UPDATE plaid_items SET cursor = ? WHERE id = ?').run(cursor, item.id);
  })();

  const user = getUser(ctx, item.user_id);
  for (const { tx, label } of candidates) {
    recordEvent(ctx, item.user_id, 'gambling', label, `tx:${tx.transactionId}`);
    await handleGamblingCharge(ctx, user, item, tx, label);
  }

  // Keep the vault balance current and react to money moving in or out of it.
  try {
    await refreshAccounts(ctx, item);
  } catch (err) {
    ctx.log.warn({ err, itemId: item.id }, 'could not refresh account balances');
  }
  const vault = await processVaultTransactions(ctx, user, [...added, ...modified]);

  return {
    added: added.length,
    modified: modified.length,
    removed: removed.length,
    gamblingCharges: candidates.length,
    vaultDeposits: vault.deposits,
    vaultWithdrawals: vault.withdrawals,
  };
}
