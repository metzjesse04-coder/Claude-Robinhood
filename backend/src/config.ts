import { z } from 'zod';

const schema = z.object({
  PORT: z.coerce.number().int().positive().default(8080),
  HOST: z.string().default('0.0.0.0'),
  DATABASE_PATH: z.string().default('./data/redirect.db'),
  ENCRYPTION_KEY: z
    .string()
    .regex(/^[0-9a-fA-F]{64}$/, 'ENCRYPTION_KEY must be 32 bytes of hex (64 characters)'),
  PLAID_CLIENT_ID: z.string().optional(),
  PLAID_SECRET: z.string().optional(),
  PLAID_ENV: z.enum(['sandbox', 'production']).default('sandbox'),
  PLAID_WEBHOOK_URL: z.url().optional(),
  /**
   * Where saved money lives.
   *  linked_savings: the user's own savings account, linked with Plaid. Redirect
   *    never holds or moves money; it shows the balance and tracks redirects.
   *  custodial: a Redirect-held account at a partner bank, with the withdrawal
   *    hold. Off until there's a bank partner and the legal groundwork.
   */
  VAULT_MODE: z.enum(['linked_savings', 'custodial']).default('linked_savings'),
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
