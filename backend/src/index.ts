import { loadConfig } from './config.js';
import { openDb } from './db.js';
import { releaseDueWithdrawals } from './services/ledger.js';
import { LogPushSender, MockTransferProvider, UnconfiguredBankProvider } from './services/mocks.js';
import { PlaidBankProvider, PlaidWebhookVerifier, createPlaidClient } from './services/plaid.js';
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
  transfers: new MockTransferProvider(),
  push: new LogPushSender({
    info: (obj, msg) => console.log(msg, obj),
    warn: (obj, msg) => console.warn(msg, obj),
    error: (obj, msg) => console.error(msg, obj),
  }),
  webhookVerifier,
  now: () => new Date(),
});

if (!plaidConfigured) app.log.warn('Plaid keys not set: bank linking is disabled.');
app.log.warn('Using mock transfers and push notifications.');

// Pay out withdrawals whose 72-hour hold has ended.
const timer = setInterval(() => {
  releaseDueWithdrawals(ctx).catch((err) => app.log.error({ err }, 'withdrawal release failed'));
}, 60_000);

const shutdown = async () => {
  clearInterval(timer);
  await app.close();
  db.close();
  process.exit(0);
};
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);

await app.listen({ port: config.PORT, host: config.HOST });
