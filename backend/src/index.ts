import { loadConfig } from './config.js';
import { openDb } from './db.js';
import { releaseDueWithdrawals } from './services/ledger.js';
import {
  LogPushSender,
  MockTransferProvider,
  NoMoneyMovementProvider,
  UnconfiguredBankProvider,
} from './services/mocks.js';
import { AppleJwtVerifier, emailSenderFrom } from './services/auth.js';
import { advanceSweeps, startDueSweeps } from './services/autosave.js';
import { checkQuietPhones } from './services/partners.js';
import { PlaidBankProvider, PlaidMoneyMover, PlaidWebhookVerifier, createPlaidClient } from './services/plaid.js';
import type { BankDataProvider, WebhookVerifier } from './services/providers.js';
import { buildApp } from './server.js';

const config = loadConfig();
const db = openDb(config.DATABASE_PATH);

const plaidConfigured = Boolean(config.PLAID_CLIENT_ID && config.PLAID_SECRET);
const plaid = plaidConfigured ? createPlaidClient(config) : null;
const bank: BankDataProvider = plaid
  ? new PlaidBankProvider(plaid, config.PLAID_WEBHOOK_URL)
  : new UnconfiguredBankProvider();
const webhookVerifier: WebhookVerifier = plaid
  ? new PlaidWebhookVerifier(plaid)
  : { verify: async () => false };

const { app, ctx } = await buildApp({
  db,
  config,
  bank,
  // linked_savings never moves money; custodial uses a (mock, for now) bank partner.
  transfers: config.VAULT_MODE === 'custodial' ? new MockTransferProvider() : new NoMoneyMovementProvider(),
  // Automatic saving: Plaid Transfer moves money from the user's checking to their vault.
  mover: config.TRANSFER_PROVIDER === 'plaid' && plaid ? new PlaidMoneyMover(plaid, config.PLAID_ENV === 'sandbox') : null,
  push: new LogPushSender({
    info: (obj, msg) => console.log(msg, obj),
    warn: (obj, msg) => console.warn(msg, obj),
    error: (obj, msg) => console.error(msg, obj),
  }),
  webhookVerifier,
  apple: new AppleJwtVerifier(config.APPLE_BUNDLE_ID),
  email: emailSenderFrom(config),
  now: () => new Date(),
});

if (!plaidConfigured) app.log.warn('Plaid keys not set: bank linking is disabled.');
if (!ctx.email) app.log.warn('RESEND_API_KEY / EMAIL_FROM not set: email sign-in is hidden (Sign in with Apple still works).');
app.log.warn(
  `Vault mode: ${config.VAULT_MODE}. Automatic saving: ${ctx.mover ? 'Plaid Transfer' : 'off'}. Push notifications are mocked.`,
);

// Automatic saving: start this week's sweeps when due, and move in-flight ones along.
let sweeping = false;
const sweepTimer = ctx.mover
  ? setInterval(async () => {
      if (sweeping) return;
      sweeping = true;
      try {
        await startDueSweeps(ctx);
        await advanceSweeps(ctx);
      } catch (err) {
        app.log.error({ err }, 'sweep run failed');
      } finally {
        sweeping = false;
      }
    }, 5 * 60_000)
  : undefined;

// Custodial mode only: pay out withdrawals whose 72-hour hold has ended.
const timer =
  config.VAULT_MODE === 'custodial'
    ? setInterval(() => {
        releaseDueWithdrawals(ctx).catch((err) => app.log.error({ err }, 'withdrawal release failed'));
      }, 60_000)
    : undefined;

// Support partners: tell them when a phone stops checking in.
const quietTimer = setInterval(() => {
  try {
    checkQuietPhones(ctx);
  } catch (err) {
    app.log.error({ err }, 'quiet check failed');
  }
}, 15 * 60_000);

const shutdown = async () => {
  clearInterval(quietTimer);
  if (timer) clearInterval(timer);
  if (sweepTimer) clearInterval(sweepTimer);
  await app.close();
  db.close();
  process.exit(0);
};
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);

await app.listen({ port: config.PORT, host: config.HOST });
