import { createHash } from 'node:crypto';
import { z } from 'zod';

const schema = z.object({
  PORT: z.coerce.number().int().positive().default(8080),
  HOST: z.string().default('0.0.0.0'),
  DATABASE_PATH: z.string().default('./data/redirect.db'),
  /**
   * 64 hex characters (32 bytes), or any random string of 32+ characters (such
   * as one a host generates), which is turned into a key with SHA-256.
   */
  ENCRYPTION_KEY: z
    .string()
    .min(32, 'ENCRYPTION_KEY must be at least 32 characters')
    .transform((value) =>
      /^[0-9a-fA-F]{64}$/.test(value) ? value : createHash('sha256').update(value, 'utf8').digest('hex'),
    ),
  PLAID_CLIENT_ID: z.string().optional(),
  PLAID_SECRET: z.string().optional(),
  PLAID_ENV: z.enum(['sandbox', 'production']).default('sandbox'),
  PLAID_WEBHOOK_URL: z.url().optional(),
  /** This server's public address, for partner links and the Betting Blocker. */
  PUBLIC_URL: z.url().optional(),
  /** Where the Betting Blocker sends lookups it doesn't block (DNS over HTTPS). */
  DNS_UPSTREAM_URL: z.url().default('https://cloudflare-dns.com/dns-query'),
  /**
   * Where saved money lives.
   *  linked_savings: the user's own savings account, linked with Plaid. Redirect
   *    never holds or moves money; it shows the balance and tracks redirects.
   *  custodial: a Redirect-held account at a partner bank, with the withdrawal
   *    hold. Off until there's a bank partner and the legal groundwork.
   */
  VAULT_MODE: z.enum(['linked_savings', 'custodial']).default('linked_savings'),
  /**
   * Who moves money for automatic saving: none (the user moves it themselves) or
   * plaid (Plaid Transfer: checking → Plaid → the user's vault). Redirect never
   * holds the money either way.
   */
  TRANSFER_PROVIDER: z.enum(['none', 'plaid']).default('none'),
  /**
   * How often leftover saves are swept (ones whose instant transfer was
   * declined): every day, or weekly on SWEEP_WEEKDAY.
   */
  SWEEP_EVERY: z.enum(['day', 'week']).default('day'),
  /** When the weekly sweep runs: day (0 = Sunday … 6 = Saturday) and hour, in UTC. */
  SWEEP_WEEKDAY: z.coerce.number().int().min(0).max(6).default(5),
  SWEEP_HOUR_UTC: z.coerce.number().int().min(0).max(23).default(15),
  /** Most one sweep moves; anything above waits for the next week. */
  SWEEP_MAX_CENTS: z.coerce.number().int().positive().default(100_000),
  /** Smallest instant transfer; smaller saves wait for the next sweep. */
  ONE_TIME_MIN_CENTS: z.coerce.number().int().min(100).default(100),
  /** Sign in with Apple: tokens must be issued for this app. */
  APPLE_BUNDLE_ID: z.string().default('com.jessemetz.redirect'),
  /** Email sign-in codes are sent with Resend (resend.com). Unset = email sign-in hidden. */
  RESEND_API_KEY: z.string().optional(),
  /** The sender, on a domain verified in Resend, e.g. "Redirect <hello@yourdomain.com>". */
  EMAIL_FROM: z.string().optional(),
  /** Shown on the privacy page as the contact address. */
  SUPPORT_EMAIL: z.email().optional(),
  /** Password for the /admin page (support messages and numbers). Unset: the page is off. */
  ADMIN_PASSWORD: z.string().min(12).optional(),
  WITHDRAWAL_HOLD_HOURS: z.coerce.number().min(0).default(72),
  MIRROR_BALANCE_BUFFER_CENTS: z.coerce.number().int().min(0).default(10_000),
});

export type Config = z.infer<typeof schema>;

export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  // Treat empty strings in .env as "not set".
  const cleaned = Object.fromEntries(
    Object.entries(env).filter(([, value]) => value !== undefined && value !== ''),
  );
  return schema.parse(cleaned);
}
