import { createHash, randomBytes, randomUUID } from 'node:crypto';
import type { AppContext } from './providers.js';

/**
 * Support partners. The user invites someone they trust; the partner gets a
 * private link to a page showing the user's status, and (optionally) email
 * alerts when something changes:
 *  - protection on the phone was turned off,
 *  - a gambling payment showed up at the bank (merchant only, never amounts),
 *  - the app hasn't checked in for three days (it may have been deleted).
 */

export const MAX_PARTNERS = 3;
const QUIET_AFTER_MS = 72 * 3_600_000;

export type ProtectionStep = 'access' | 'apps' | 'blocker' | 'alerts';
export const STEP_NAMES: Record<ProtectionStep, string> = {
  access: 'Screen Time access for Redirect',
  apps: 'betting app blocks',
  blocker: 'Betting Blocker',
  alerts: 'Redirect alerts',
};

export interface StatusReport {
  protection: Partial<Record<ProtectionStep, boolean>>;
  streakDays?: number | null;
  appVersion?: string | null;
}

export interface PartnerRow {
  id: string;
  user_id: string;
  token_hash: string;
  user_name: string;
  partner_name: string;
  partner_email: string | null;
  accepted_at: string | null;
  created_at: string;
}

export type EventType =
  | 'gambling'
  | 'protection_off'
  | 'protection_on'
  | 'quiet'
  | 'back'
  | 'joined'
  | 'vault_withdrawal'
  | 'cooling_off';

/** What a 24-hour cooling-off can switch off, in partner-facing words. */
export const COOLING_OFF_NAMES = {
  apps: 'some of their app blocks',
  strict: 'strict mode',
  downloads: 'the block on new betting apps',
  blocker: 'the Betting Blocker',
  transfers: 'automatic saving',
} as const;
export type CoolingOffThing = keyof typeof COOLING_OFF_NAMES;

export class PartnerError extends Error {
  constructor(
    public readonly status: number,
    message: string,
  ) {
    super(message);
  }
}

const hash = (token: string) => createHash('sha256').update(token).digest('hex');

export function publicBaseUrl(ctx: AppContext, fallback?: string) {
  const base = ctx.config.PUBLIC_URL ?? fallback ?? 'http://localhost:3000';
  return base.replace(/\/$/, '');
}

// MARK: The user's side

export function createInvite(ctx: AppContext, userId: string, input: { userName: string; partnerName: string }, base: string) {
  const count = ctx.db.prepare('SELECT COUNT(*) AS n FROM partners WHERE user_id = ?').get(userId) as { n: number };
  if (count.n >= MAX_PARTNERS) throw new PartnerError(409, `You can have up to ${MAX_PARTNERS} support partners.`);
  const token = randomBytes(24).toString('base64url');
  const id = `ptn_${randomUUID().replace(/-/g, '')}`;
  ctx.db
    .prepare(
      `INSERT INTO partners (id, user_id, token_hash, user_name, partner_name, created_at) VALUES (?, ?, ?, ?, ?, ?)`,
    )
    .run(id, userId, hash(token), input.userName, input.partnerName, ctx.now().toISOString());
  return { ...partnerToApi(getPartner(ctx, id)!), url: `${base}/p/${token}` };
}

export function listPartners(ctx: AppContext, userId: string) {
  const rows = ctx.db
    .prepare('SELECT * FROM partners WHERE user_id = ? ORDER BY created_at')
    .all(userId) as PartnerRow[];
  return rows.map(partnerToApi);
}

export function removePartner(ctx: AppContext, userId: string, id: string) {
  const res = ctx.db.prepare('DELETE FROM partners WHERE id = ? AND user_id = ?').run(id, userId);
  if (res.changes === 0) throw new PartnerError(404, 'That partner was already removed.');
}

function partnerToApi(p: PartnerRow) {
  return {
    id: p.id,
    partnerName: p.partner_name,
    userName: p.user_name,
    accepted: p.accepted_at !== null,
    emailAlerts: p.partner_email !== null,
    createdAt: p.created_at,
  };
}

function getPartner(ctx: AppContext, id: string) {
  return ctx.db.prepare('SELECT * FROM partners WHERE id = ?').get(id) as PartnerRow | undefined;
}

/**
 * A check-in from the app. Partners hear when protection that was on is turned
 * off (and when it's back), and when a quiet phone checks in again.
 */
export function reportStatus(ctx: AppContext, userId: string, report: StatusReport) {
  const row = ctx.db
    .prepare('SELECT protection, quiet_alerted_at FROM users WHERE id = ?')
    .get(userId) as { protection: string | null; quiet_alerted_at: string | null };
  const before = row.protection ? (JSON.parse(row.protection) as StatusReport) : null;
  const now = ctx.now().toISOString();
  ctx.db
    .prepare('UPDATE users SET protection = ?, last_seen_at = ?, quiet_alerted_at = NULL WHERE id = ?')
    .run(JSON.stringify(report), now, userId);

  if (row.quiet_alerted_at) recordEvent(ctx, userId, 'back', null);
  if (!before) return;
  const steps = Object.keys(STEP_NAMES) as ProtectionStep[];
  const turnedOff = steps.filter((s) => before.protection[s] === true && report.protection[s] === false);
  const turnedOn = steps.filter((s) => before.protection[s] === false && report.protection[s] === true);
  if (turnedOff.length) recordEvent(ctx, userId, 'protection_off', turnedOff.join(','));
  if (turnedOn.length) recordEvent(ctx, userId, 'protection_on', turnedOn.join(','));
}

/** Runs on a timer: phones with partners that haven't checked in for three days. */
export function checkQuietPhones(ctx: AppContext) {
  const cutoff = new Date(ctx.now().getTime() - QUIET_AFTER_MS).toISOString();
  const quiet = ctx.db
    .prepare(
      `SELECT DISTINCT u.id FROM users u JOIN partners p ON p.user_id = u.id AND p.accepted_at IS NOT NULL
       WHERE u.last_seen_at IS NOT NULL AND u.last_seen_at < ? AND u.quiet_alerted_at IS NULL`,
    )
    .all(cutoff) as Array<{ id: string }>;
  for (const { id } of quiet) {
    ctx.db.prepare('UPDATE users SET quiet_alerted_at = ? WHERE id = ?').run(ctx.now().toISOString(), id);
    recordEvent(ctx, id, 'quiet', null);
  }
  return quiet.length;
}

// MARK: Events and alerts

export function recordEvent(ctx: AppContext, userId: string, type: EventType, detail: string | null, ref: string | null = null) {
  const partners = ctx.db
    .prepare('SELECT * FROM partners WHERE user_id = ? AND accepted_at IS NOT NULL')
    .all(userId) as PartnerRow[];
  if (partners.length === 0 && type !== 'joined') return;
  const inserted = ctx.db
    .prepare('INSERT OR IGNORE INTO partner_events (id, user_id, type, detail, ref, created_at) VALUES (?, ?, ?, ?, ?, ?)')
    .run(`pev_${randomUUID().replace(/-/g, '')}`, userId, type, detail, ref, ctx.now().toISOString());
  if (inserted.changes === 0) return; // already told

  // Email partners who asked for alerts. "Back on" news is shown on the page only.
  if (!ctx.email || type === 'protection_on' || type === 'joined') return;
  for (const p of partners) {
    if (!p.partner_email) continue;
    const text = `${eventText(p.user_name, type, detail)}\n\n${eventAdvice(type)}\n\nSee ${p.user_name}'s status any time with the private link they sent you.`;
    ctx.email
      .send(p.partner_email, `Redirect: an update about ${p.user_name}`, text)
      .catch((err) => ctx.log.warn({ err }, 'partner alert email failed'));
  }
}

export function eventText(name: string, type: EventType, detail: string | null): string {
  switch (type) {
    case 'gambling':
      return `A payment to ${detail ?? 'a betting site'} showed up in ${name}'s bank account.`;
    case 'protection_off':
      return `${name}'s ${listSteps(detail)} ${detail?.includes(',') ? 'were' : 'was'} turned off.`;
    case 'protection_on':
      return `${name}'s ${listSteps(detail)} ${detail?.includes(',') ? 'are' : 'is'} back on.`;
    case 'quiet':
      return `${name} hasn't opened Redirect in 3 days. Their protection may have been removed.`;
    case 'back':
      return `${name} is checking in with Redirect again.`;
    case 'joined':
      return `You joined as ${name}'s support partner.`;
    case 'vault_withdrawal':
      return `Money was moved out of ${name}'s savings vault.`;
    case 'cooling_off':
      return `${name} asked Redirect to turn off ${COOLING_OFF_NAMES[detail as CoolingOffThing] ?? 'some protection'}. It switches off in 24 hours.`;
  }
}

export function eventAdvice(type: EventType): string {
  switch (type) {
    case 'gambling':
    case 'protection_off':
    case 'quiet':
    case 'vault_withdrawal':
    case 'cooling_off':
      return 'A calm, caring check-in helps more than anger. Try: "I saw an alert from Redirect. How are you doing?" Slips are common in recovery; what matters is getting back on track.';
    default:
      return '';
  }
}

function listSteps(detail: string | null) {
  const names = (detail ?? '').split(',').filter(Boolean).map((s) => STEP_NAMES[s as ProtectionStep] ?? s);
  if (names.length <= 1) return names[0] ?? 'protection';
  return `${names.slice(0, -1).join(', ')} and ${names.at(-1)}`;
}

// MARK: The partner's side (private link)

export function findPartnerByToken(ctx: AppContext, token: string) {
  return ctx.db.prepare('SELECT * FROM partners WHERE token_hash = ?').get(hash(token)) as PartnerRow | undefined;
}

export function acceptInvite(ctx: AppContext, partner: PartnerRow, email: string | null) {
  ctx.db
    .prepare('UPDATE partners SET accepted_at = COALESCE(accepted_at, ?), partner_email = ? WHERE id = ?')
    .run(ctx.now().toISOString(), email, partner.id);
  if (!partner.accepted_at) recordEvent(ctx, partner.user_id, 'joined', partner.partner_name);
}

export function setPartnerEmail(ctx: AppContext, partner: PartnerRow, email: string | null) {
  ctx.db.prepare('UPDATE partners SET partner_email = ? WHERE id = ?').run(email, partner.id);
}

/** What the partner page shows. No amounts, balances or bank names. */
export function partnerView(ctx: AppContext, partner: PartnerRow) {
  const user = ctx.db
    .prepare('SELECT last_seen_at, protection, dns_seen_at FROM users WHERE id = ?')
    .get(partner.user_id) as { last_seen_at: string | null; protection: string | null; dns_seen_at: string | null };
  const report = user.protection ? (JSON.parse(user.protection) as StatusReport) : null;
  const events = ctx.db
    .prepare(
      `SELECT type, detail, created_at FROM partner_events WHERE user_id = ? AND created_at >= ?
       ORDER BY created_at DESC LIMIT 30`,
    )
    .all(partner.user_id, partner.accepted_at ?? partner.created_at) as Array<{
    type: EventType;
    detail: string | null;
    created_at: string;
  }>;
  return {
    userName: partner.user_name,
    partnerName: partner.partner_name,
    lastSeenAt: user.last_seen_at,
    blockerSeenAt: user.dns_seen_at,
    streakDays: report?.streakDays ?? null,
    protection: report?.protection ?? null,
    events: events.map((e) => ({ ...e, text: eventText(partner.user_name, e.type, e.detail) })),
  };
}
