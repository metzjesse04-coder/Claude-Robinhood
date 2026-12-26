import { randomInt, timingSafeEqual } from 'node:crypto';
import { createRemoteJWKSet, jwtVerify } from 'jose';
import type { Config } from '../config.js';
import { newApiToken, newId, sha256Hex } from '../crypto.js';
import type { AppContext, AppleTokenVerifier, EmailSender } from './providers.js';

/**
 * Accounts. Every install starts with an anonymous account (POST /v1/users).
 * Signing in with Apple or an email code attaches that identity to it, so on a
 * new phone (or after reinstalling) signing in again brings the account back:
 * bank links, vault, saves and the streak.
 */

export class AuthError extends Error {
  constructor(
    message: string,
    readonly statusCode = 400,
  ) {
    super(message);
  }
}

export type Provider = 'apple' | 'email';

interface IdentityRow {
  id: string;
  user_id: string;
  provider: Provider;
  subject: string;
  email: string | null;
}

/** The streak and saves kept on the phone, backed up for signed-in users. */
export interface Progress {
  streakStart: string | null;
  bestStreakDays: number;
  balanceCents: number;
  redirects: number;
  deposits: Array<{ date: string; cents: number }>;
  reasons?: string[];
  goal?: { name: string; cents: number } | null;
  urges?: Array<{ date: string; trigger?: string | null; outcome: 'saved' | 'rodeOut' }>;
}

export function accountSummary(ctx: AppContext, userId: string) {
  const identities = ctx.db
    .prepare('SELECT * FROM identities WHERE user_id = ? ORDER BY created_at')
    .all(userId) as IdentityRow[];
  return {
    userId,
    signedIn: identities.length > 0,
    email: identities.find((i) => i.email)?.email ?? null,
    providers: identities.map((i) => i.provider),
  };
}

export function getProgress(ctx: AppContext, userId: string): Progress | null {
  const row = ctx.db.prepare('SELECT progress FROM users WHERE id = ?').get(userId) as { progress: string | null };
  return row?.progress ? (JSON.parse(row.progress) as Progress) : null;
}

export function saveProgress(ctx: AppContext, userId: string, progress: Progress) {
  ctx.db
    .prepare('UPDATE users SET progress = ?, progress_updated_at = ? WHERE id = ?')
    .run(JSON.stringify(progress), ctx.now().toISOString(), userId);
}

/** Whether an anonymous account holds anything worth keeping. */
function hasData(ctx: AppContext, userId: string): boolean {
  const row = ctx.db
    .prepare(
      `SELECT (SELECT COUNT(*) FROM plaid_items WHERE user_id = @id)
            + (SELECT COUNT(*) FROM ledger_entries WHERE user_id = @id) AS n`,
    )
    .get({ id: userId }) as { n: number };
  return row.n > 0;
}

/**
 * Moves everything from one account into another (signing in on a phone that
 * already linked a bank anonymously). The target keeps its vault if it has one.
 */
function mergeInto(ctx: AppContext, fromId: string, toId: string) {
  const targetHasVault = ctx.db.prepare('SELECT 1 FROM accounts WHERE user_id = ? AND is_vault = 1').get(toId);
  ctx.db.transaction(() => {
    if (targetHasVault) {
      ctx.db.prepare('UPDATE accounts SET is_vault = 0, vault_since = NULL WHERE user_id = ?').run(fromId);
    }
    for (const table of ['plaid_items', 'transactions', 'accounts', 'vault_activity', 'ledger_entries', 'sweeps', 'partners', 'partner_events', 'support_messages']) {
      ctx.db.prepare(`UPDATE OR IGNORE ${table} SET user_id = ? WHERE user_id = ?`).run(toId, fromId);
    }
    ctx.db.prepare('DELETE FROM users WHERE id = ?').run(fromId);
  })();
}

/**
 * Attaches a verified identity to the caller's account, or, if that identity
 * already belongs to another account, signs the caller in to that one.
 * Returns a new API token only when the phone should switch accounts.
 */
export function signInWithIdentity(
  ctx: AppContext,
  currentUserId: string,
  identity: { provider: Provider; subject: string; email: string | null },
) {
  const existing = ctx.db
    .prepare('SELECT * FROM identities WHERE provider = ? AND subject = ?')
    .get(identity.provider, identity.subject) as IdentityRow | undefined;

  if (existing?.user_id === currentUserId) {
    if (identity.email && identity.email !== existing.email) {
      ctx.db.prepare('UPDATE identities SET email = ? WHERE id = ?').run(identity.email, existing.id);
    }
    return { ...accountSummary(ctx, currentUserId), token: null, restored: false, progress: null };
  }

  if (existing) {
    // Signing back in (new phone or reinstall): this phone joins that account.
    const target = existing.user_id;
    const current = accountSummary(ctx, currentUserId);
    if (current.signedIn) {
      throw new AuthError('This phone is signed in to a different account. Sign out first.', 409);
    }
    if (hasData(ctx, currentUserId)) mergeInto(ctx, currentUserId, target);
    else ctx.db.prepare('DELETE FROM users WHERE id = ?').run(currentUserId);

    const token = newApiToken();
    ctx.db
      .prepare('INSERT INTO sessions (token_hash, user_id, created_at) VALUES (?, ?, ?)')
      .run(sha256Hex(token), target, ctx.now().toISOString());
    return { ...accountSummary(ctx, target), token, restored: true, progress: getProgress(ctx, target) };
  }

  // A new identity: this account is now saved to it.
  ctx.db
    .prepare('INSERT INTO identities (id, user_id, provider, subject, email, created_at) VALUES (?, ?, ?, ?, ?, ?)')
    .run(newId('idn'), currentUserId, identity.provider, identity.subject, identity.email, ctx.now().toISOString());
  return { ...accountSummary(ctx, currentUserId), token: null, restored: false, progress: null };
}

/** Sign in with Apple: the app sends Apple's identity token and the raw nonce it hashed. */
export async function signInWithApple(ctx: AppContext, userId: string, identityToken: string, rawNonce: string) {
  let claims;
  try {
    claims = await ctx.apple.verify(identityToken);
  } catch {
    throw new AuthError('Apple sign-in didn’t go through. Please try again.', 401);
  }
  if (!claims.nonce || claims.nonce !== sha256Hex(rawNonce)) {
    throw new AuthError('Apple sign-in didn’t go through. Please try again.', 401);
  }
  return signInWithIdentity(ctx, userId, {
    provider: 'apple',
    subject: claims.subject,
    email: claims.email?.toLowerCase() ?? null,
  });
}

// MARK: Email codes

const CODE_MINUTES = 10;
const MAX_ATTEMPTS = 5;
const MAX_SENDS_PER_HOUR = 5;

export function normalizeEmail(raw: string): string {
  const email = raw.trim().toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email) || email.length > 254) {
    throw new AuthError('That doesn’t look like an email address.', 422);
  }
  return email;
}

export async function startEmailSignIn(ctx: AppContext, rawEmail: string) {
  if (!ctx.email) throw new AuthError('Email sign-in isn’t available yet. Use Sign in with Apple.', 503);
  const email = normalizeEmail(rawEmail);
  const now = ctx.now();
  const row = ctx.db.prepare('SELECT * FROM email_codes WHERE email = ?').get(email) as
    | { sent_count: number; window_start: string }
    | undefined;
  const windowFresh = row && now.getTime() - new Date(row.window_start).getTime() < 3_600_000;
  const sent = windowFresh ? row.sent_count : 0;
  if (sent >= MAX_SENDS_PER_HOUR) {
    throw new AuthError('Too many codes sent. Try again in an hour.', 429);
  }
  const code = String(randomInt(0, 1_000_000)).padStart(6, '0');
  ctx.db
    .prepare(
      `INSERT INTO email_codes (email, code_hash, expires_at, attempts, sent_count, window_start)
       VALUES (@email, @hash, @expires, 0, @sent, @window)
       ON CONFLICT(email) DO UPDATE SET code_hash = @hash, expires_at = @expires, attempts = 0,
         sent_count = @sent, window_start = @window`,
    )
    .run({
      email,
      hash: sha256Hex(`${email}:${code}`),
      expires: new Date(now.getTime() + CODE_MINUTES * 60_000).toISOString(),
      sent: sent + 1,
      window: windowFresh ? row.window_start : now.toISOString(),
    });
  await ctx.email.send(
    email,
    `${code} is your Redirect code`,
    `Your Redirect sign-in code is ${code}.\n\nIt works for ${CODE_MINUTES} minutes. If you didn't ask for it, you can ignore this email.\n\nNeed to talk to someone? The National Problem Gambling Helpline is free and open 24/7: 1-800-522-4700.`,
  );
  return { sent: true, email };
}

export function verifyEmailCode(ctx: AppContext, userId: string, rawEmail: string, code: string) {
  const email = normalizeEmail(rawEmail);
  const row = ctx.db.prepare('SELECT * FROM email_codes WHERE email = ?').get(email) as
    | { code_hash: string; expires_at: string; attempts: number }
    | undefined;
  const wrong = () => new AuthError('That code isn’t right. Check the email and try again.', 400);
  if (!row || new Date(row.expires_at) <= ctx.now()) {
    throw new AuthError('That code has expired. Ask for a new one.', 400);
  }
  if (row.attempts >= MAX_ATTEMPTS) throw new AuthError('Too many tries. Ask for a new code.', 429);
  const expected = Buffer.from(row.code_hash);
  const actual = Buffer.from(sha256Hex(`${email}:${code.trim()}`));
  if (expected.length !== actual.length || !timingSafeEqual(expected, actual)) {
    ctx.db.prepare('UPDATE email_codes SET attempts = attempts + 1 WHERE email = ?').run(email);
    throw wrong();
  }
  ctx.db.prepare('UPDATE email_codes SET expires_at = ? WHERE email = ?').run(ctx.now().toISOString(), email);
  return signInWithIdentity(ctx, userId, { provider: 'email', subject: email, email });
}

/** Signs this phone out: its token stops working. The account stays. */
export function signOut(ctx: AppContext, userId: string, token: string) {
  const hash = sha256Hex(token);
  const removed = ctx.db.prepare('DELETE FROM sessions WHERE token_hash = ?').run(hash);
  if (removed.changes === 0) {
    // The phone's original token: replace it with one nobody has.
    ctx.db.prepare('UPDATE users SET token_hash = ? WHERE id = ? AND token_hash = ?').run(sha256Hex(newApiToken()), userId, hash);
  }
}

// MARK: Real providers

/** Verifies Apple identity tokens against Apple's published keys. */
export class AppleJwtVerifier implements AppleTokenVerifier {
  private readonly keys = createRemoteJWKSet(new URL('https://appleid.apple.com/auth/keys'));
  constructor(private readonly bundleId: string) {}

  async verify(identityToken: string) {
    const { payload } = await jwtVerify(identityToken, this.keys, {
      issuer: 'https://appleid.apple.com',
      audience: this.bundleId,
    });
    if (typeof payload.sub !== 'string') throw new Error('no subject');
    return {
      subject: payload.sub,
      email: typeof payload.email === 'string' ? payload.email : null,
      nonce: typeof payload.nonce === 'string' ? payload.nonce : null,
    };
  }
}

/** Sends email through Resend's API. */
export class ResendEmailSender implements EmailSender {
  constructor(
    private readonly apiKey: string,
    private readonly from: string,
  ) {}

  async send(to: string, subject: string, text: string) {
    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: { Authorization: `Bearer ${this.apiKey}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ from: this.from, to: [to], subject, text }),
    });
    if (!res.ok) throw Object.assign(new Error('Could not send the email. Try again.'), { statusCode: 502 });
  }
}

export function emailSenderFrom(config: Config): EmailSender | null {
  return config.RESEND_API_KEY && config.EMAIL_FROM ? new ResendEmailSender(config.RESEND_API_KEY, config.EMAIL_FROM) : null;
}
