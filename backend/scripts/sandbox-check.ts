/**
 * End-to-end check against Plaid's Sandbox, using the backend's real code.
 *
 * Creates a fake bank login with gambling and everyday transactions, links it
 * through our API, syncs transactions, and prints what was detected and what
 * mirror savings did. Nothing here touches real money.
 *
 * Run:  PLAID_CLIENT_ID=... PLAID_SECRET=... npm run sandbox-check
 */
import { randomBytes } from 'node:crypto';
import { Products } from 'plaid/legacy';
import { loadConfig } from '../src/config.js';
import { openDb } from '../src/db.js';
import { buildApp } from '../src/server.js';
import { NoMoneyMovementProvider } from '../src/services/mocks.js';
import { PlaidBankProvider, createPlaidClient } from '../src/services/plaid.js';
import type { PushSender } from '../src/services/providers.js';
import { syncItem } from '../src/services/sync.js';

const config = loadConfig({
  ...process.env,
  PLAID_ENV: 'sandbox',
  DATABASE_PATH: ':memory:',
  ENCRYPTION_KEY: process.env.ENCRYPTION_KEY || randomBytes(32).toString('hex'),
});
if (!config.PLAID_CLIENT_ID || !config.PLAID_SECRET) {
  console.error('Set PLAID_CLIENT_ID and PLAID_SECRET (sandbox) first.');
  process.exit(1);
}

const plaid = createPlaidClient(config);
const pushes: string[] = [];
const push: PushSender = { send: async (_token, message) => void pushes.push(message.body) };

const { app, ctx } = await buildApp(
  {
    db: openDb(':memory:'),
    config,
    bank: new PlaidBankProvider(plaid, undefined),
    transfers: new NoMoneyMovementProvider(),
    push,
    webhookVerifier: { verify: async () => false },
    apple: { verify: async () => { throw new Error('not used'); } },
    email: null,
    now: () => new Date(),
  },
  { logger: false },
);

function step(label: string) {
  console.log(`\n▶ ${label}`);
}

const today = new Date().toISOString().slice(0, 10);
const yesterday = new Date(Date.now() - 86_400_000).toISOString().slice(0, 10);
const longAgo = new Date(Date.now() - 200 * 86_400_000).toISOString().slice(0, 10);

/** A custom Sandbox user: a checking account with a known set of transactions. */
const customUser = {
  override_accounts: [
    {
      type: 'depository',
      subtype: 'checking',
      starting_balance: 2500,
      transactions: [
        { date_transacted: yesterday, date_posted: today, amount: 40, description: 'DraftKings', currency: 'USD' },
        { date_transacted: yesterday, date_posted: today, amount: 25, description: 'PAYPAL *FANDUEL', currency: 'USD' },
        { date_transacted: yesterday, date_posted: today, amount: 62.18, description: 'KROGER #123', currency: 'USD' },
        { date_transacted: yesterday, date_posted: today, amount: 18.5, description: 'HARD ROCK CAFE', currency: 'USD' },
        { date_transacted: longAgo, date_posted: longAgo, amount: 100, description: 'BETMGM LLC', currency: 'USD' },
      ],
    },
    {
      // The user's vault: a high-yield savings account.
      type: 'depository',
      subtype: 'savings',
      starting_balance: 1200,
      transactions: [
        { date_transacted: today, date_posted: today, amount: -50, description: 'TRANSFER FROM CHECKING', currency: 'USD' },
        { date_transacted: today, date_posted: today, amount: 30, description: 'TRANSFER TO CHECKING', currency: 'USD' },
      ],
    },
  ],
};

step('Create a user and turn on mirror savings');
const created = (await app.inject({ method: 'POST', url: '/v1/users' })).json();
const headers = { authorization: `Bearer ${created.token}` };
await app.inject({ method: 'PUT', url: '/v1/me/settings', headers, payload: { mirrorEnabled: true } });
await app.inject({ method: 'PUT', url: '/v1/me/push-token', headers, payload: { apnsToken: 'f'.repeat(64) } });
console.log('  user', created.userId);

step('Create a Plaid Link token (what the app would open)');
const linkRes = await app.inject({ method: 'POST', url: '/v1/plaid/link-token', headers });
if (linkRes.statusCode !== 200) throw new Error(`link-token failed: ${linkRes.body}`);
console.log('  ', linkRes.json().linkToken.slice(0, 28) + '…');

step('Log in to a Sandbox bank as a custom test user');
const publicToken = (
  await plaid.sandboxPublicTokenCreate({
    institution_id: 'ins_109508', // First Platypus Bank (Sandbox)
    initial_products: [Products.Transactions],
    options: { override_username: 'user_custom', override_password: JSON.stringify(customUser) },
  })
).data.public_token;
console.log('  got public token');

step('Exchange it through our API');
const exchange = await app.inject({ method: 'POST', url: '/v1/plaid/exchange', headers, payload: { publicToken } });
if (exchange.statusCode !== 201) throw new Error(`exchange failed: ${exchange.body}`);
const itemId: string = exchange.json().itemId;
console.log('  item', itemId);
for (const a of exchange.json().accounts) {
  console.log(`   ${a.type}/${a.subtype} ${a.name} ••${a.mask}  $${((a.currentCents ?? 0) / 100).toFixed(2)}`);
}

step('Choose the savings account as the vault, then redirect $50 (Redirect moves no money)');
const savings = exchange.json().accounts.find((a: { subtype: string }) => a.subtype === 'savings');
console.log('  ', (await app.inject({ method: 'PUT', url: '/v1/vault/account', headers, payload: { accountId: savings.id } })).json());
const redirected = await app.inject({
  method: 'POST',
  url: '/v1/transfers/redirect',
  headers,
  payload: { amountCents: 5_000, idempotencyKey: 'sandbox-redirect-1' },
});
console.log('   redirect →', redirected.json().status);

step('Sync transactions (waiting for Plaid to finish the first pull)');
let result = { added: 0, modified: 0, removed: 0, gamblingCharges: 0 };
for (let attempt = 1; attempt <= 20; attempt++) {
  result = await syncItem(ctx, itemId);
  if (result.added > 0) break;
  await new Promise((r) => setTimeout(r, 3000));
}
console.log('  ', result);

step('Every transaction and how it was classified');
const rows = ctx.db
  .prepare('SELECT date, name, merchant_name, amount_cents, pending, category, gambling_reason FROM transactions ORDER BY date DESC')
  .all() as Array<Record<string, unknown>>;
for (const r of rows) {
  const flag = r.gambling_reason ? `GAMBLING (${r.gambling_reason})` : 'not gambling';
  console.log(
    `  ${r.date}  ${String(r.merchant_name ?? r.name).padEnd(22)} $${((r.amount_cents as number) / 100).toFixed(2).padStart(7)}  ${r.pending ? 'pending ' : ''}${String(r.category ?? '-').padEnd(36)} → ${flag}`,
  );
}

step('Vault after the sync (the $50 deposit should cover the redirect; the $30 out gets a check-in)');
console.log('  ', (await app.inject({ method: 'GET', url: '/v1/vault', headers })).json());

step('Summary from our API');
console.log('  ', (await app.inject({ method: 'GET', url: '/v1/summary', headers })).json());

step('Ledger');
for (const e of (await app.inject({ method: 'GET', url: '/v1/ledger', headers })).json().entries) {
  console.log(`   ${e.kind} ${e.status} $${(e.amountCents / 100).toFixed(2)} ${e.note ?? ''}`);
}

step('Notifications that would have been sent');
for (const p of pushes) console.log('  •', p);

await app.close();
