import { newApiToken, newId, sha256Hex } from '../crypto.js';
import type { AppContext } from './providers.js';

export interface UserRow {
  id: string;
  token_hash: string;
  apns_token: string | null;
  mirror_enabled: number;
  mirror_percent: number;
  mirror_daily_cap_cents: number;
  legal_name: string | null;
  autosave_from_account: string | null;
  autosave_consented_at: string | null;
  created_at: string;
}

/**
 * Creates a user for a new install and returns its API token (shown once).
 * TODO: replace with Sign in with Apple before launch, so accounts survive
 * reinstalls and can be deleted from the app.
 */
export function createUser(ctx: AppContext): { userId: string; token: string } {
  const userId = newId('usr');
  const token = newApiToken();
  ctx.db
    .prepare('INSERT INTO users (id, token_hash, created_at) VALUES (?, ?, ?)')
    .run(userId, sha256Hex(token), ctx.now().toISOString());
  return { userId, token };
}

export function findUserByToken(ctx: AppContext, token: string): UserRow | undefined {
  return ctx.db.prepare('SELECT * FROM users WHERE token_hash = ?').get(sha256Hex(token)) as UserRow | undefined;
}

export function getUser(ctx: AppContext, userId: string): UserRow {
  return ctx.db.prepare('SELECT * FROM users WHERE id = ?').get(userId) as UserRow;
}

export function settingsToApi(user: UserRow) {
  return {
    mirrorEnabled: user.mirror_enabled === 1,
    mirrorPercent: user.mirror_percent,
    mirrorDailyCapCents: user.mirror_daily_cap_cents,
  };
}
