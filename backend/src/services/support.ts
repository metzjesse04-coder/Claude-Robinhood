import { randomUUID } from 'node:crypto';
import type { AppContext } from './providers.js';

export interface SupportMessage {
  message: string;
  replyEmail?: string | null;
  appVersion?: string | null;
}

/** Saves a "Contact us" message, and emails it to SUPPORT_EMAIL when email is set up. */
export async function submitSupportMessage(ctx: AppContext, userId: string, input: SupportMessage) {
  const id = `sup_${randomUUID().replace(/-/g, '')}`;
  const now = ctx.now().toISOString();
  // A simple limit so the form can't be used to flood the inbox.
  const recent = ctx.db
    .prepare(`SELECT COUNT(*) AS n FROM support_messages WHERE user_id = ? AND created_at > ?`)
    .get(userId, new Date(ctx.now().getTime() - 60 * 60_000).toISOString()) as { n: number };
  if (recent.n >= 5) {
    return { ok: false as const, status: 429, message: 'You’ve sent a few messages already. We’ll get back to you soon.' };
  }
  ctx.db
    .prepare(
      `INSERT INTO support_messages (id, user_id, message, reply_email, app_version, created_at)
       VALUES (?, ?, ?, ?, ?, ?)`,
    )
    .run(id, userId, input.message, input.replyEmail ?? null, input.appVersion ?? null, now);

  if (ctx.email && ctx.config.SUPPORT_EMAIL) {
    const text = [
      input.message,
      '',
      `Reply to: ${input.replyEmail ?? '(no email given)'}`,
      `App version: ${input.appVersion ?? 'unknown'}`,
      `Message ID: ${id}`,
    ].join('\n');
    ctx.email.send(ctx.config.SUPPORT_EMAIL, 'Redirect: new message from a user', text).catch((err) => {
      ctx.log.warn({ err }, 'could not email a support message');
    });
  }
  return { ok: true as const, id };
}

const count = (ctx: AppContext, sql: string, ...args: unknown[]) =>
  (ctx.db.prepare(sql).get(...args) as { n: number | null }).n ?? 0;

/** The numbers on the admin page. */
export function adminStats(ctx: AppContext) {
  const weekAgo = new Date(ctx.now().getTime() - 7 * 86_400_000).toISOString();
  return {
    users: count(ctx, `SELECT COUNT(*) AS n FROM users`),
    newThisWeek: count(ctx, `SELECT COUNT(*) AS n FROM users WHERE created_at > ?`, weekAgo),
    signedIn: count(ctx, `SELECT COUNT(DISTINCT user_id) AS n FROM identities`),
    withVault: count(ctx, `SELECT COUNT(DISTINCT user_id) AS n FROM accounts WHERE is_vault = 1`),
    autosaveOn: count(ctx, `SELECT COUNT(*) AS n FROM users WHERE autosave_from_account IS NOT NULL`),
    savesThisWeek: count(ctx, `SELECT COUNT(*) AS n FROM ledger_entries WHERE kind = 'redirect' AND created_at > ?`, weekAgo),
    savedCentsThisWeek: count(
      ctx,
      `SELECT SUM(amount_cents) AS n FROM ledger_entries WHERE kind = 'redirect' AND created_at > ?`,
      weekAgo,
    ),
    savedCentsAllTime: count(ctx, `SELECT SUM(amount_cents) AS n FROM ledger_entries WHERE kind = 'redirect'`),
    transfersNeedingAttention: count(ctx, `SELECT COUNT(*) AS n FROM sweeps WHERE status = 'needs_attention'`),
    openMessages: count(ctx, `SELECT COUNT(*) AS n FROM support_messages WHERE handled_at IS NULL`),
  };
}

export function listSupportMessages(ctx: AppContext) {
  return ctx.db
    .prepare(
      `SELECT id, message, reply_email, app_version, created_at, handled_at
       FROM support_messages ORDER BY handled_at IS NOT NULL, created_at DESC LIMIT 200`,
    )
    .all() as Array<{
    id: string;
    message: string;
    reply_email: string | null;
    app_version: string | null;
    created_at: string;
    handled_at: string | null;
  }>;
}

export function markHandled(ctx: AppContext, id: string) {
  ctx.db.prepare(`UPDATE support_messages SET handled_at = ? WHERE id = ?`).run(ctx.now().toISOString(), id);
}
