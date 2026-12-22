/**
 * End-to-end check of automatic saving (the weekly sweep) against Plaid's
 * Sandbox with Plaid Transfer, using the backend's real code. No real money.
 *
 * Also tries a one-time "Move it now" transfer.
 *
 * Run:  PLAID_CLIENT_ID=... PLAID_SECRET=... npm run sandbox-autosave
 */
import { randomBytes } from 'node:crypto';
import { Products } from 'plaid/legacy';
import { loadConfig } from '../src/config.js';
import { openDb } from '../src/db.js';
import { buildApp } from '../src/server.js';
import { advanceSweeps, startDueSweeps } from '../src/services/autosave.js';
import { NoMoneyMovementProvider } from '../src/services/mocks.js';
import { PlaidBankProvider, PlaidMoneyMover, createPlaidClient } from '../src/services/plaid.js';
import type { PushSender } from '../src/services/providers.js';

const config = loadConfig({
  ...process.env,
  PLAID_ENV: 'sandbox',
  TRANSFER_PROVIDER: 'plaid',
  DATABASE_PATH: ':memory:',
  ENCRYPTION_KEY: process.env.ENCRYPTION_KEY || randomBytes(32).toString('hex'),
});
if (!config.PLAID_CLIENT_ID || !config.PLAID_SECRET) {
  console.error('Set PLAID_CLIENT_ID and PLAID_SECRET (sandbox) first.');
  process.exit(1);
}

const plaid = createPlaidClient(config);
const pushes: string[] = [];
const push: PushSender = { send: async (_t, m) => void pushes.push(m.body) };
// A clock we can move to Friday.
let now = new Date('2026-12-21T12:00:00Z');
const { app, ctx } = await buildApp(
  {
    db: openDb(':memory:'),
    config,
    bank: new PlaidBankProvider(plaid, undefined),
    transfers: new NoMoneyMovementProvider(),
    mover: new PlaidMoneyMover(plaid, true),
    push,
    webhookVerifier: { verify: async () => false },
    apple: { verify: async () => { throw new Error('not used'); } },
    email: null,
    now: () => now,
  },
  { logger: false },
);
const step = (label: string) => console.log(`\n▶ ${label}`);
const call = async (method: 'GET' | 'POST' | 'PUT', url: string, headers: Record<string, string>, payload?: object) => {
  const res = await app.inject({ method, url, headers, ...(payload ? { payload } : {}) });
  if (res.statusCode >= 300) throw new Error(`${method} ${url} → ${res.statusCode} ${res.body}`);
  return res.body ? res.json() : {};
};

step('Create a user and link a Sandbox bank with transfer permission');
const { token } = (await app.inject({ method: 'POST', url: '/v1/users' })).json();
const headers = { authorization: `Bearer ${token}` };
await call('PUT', '/v1/me/push-token', headers, { apnsToken: 'ab'.repeat(32) });
const linkToken = (await call('POST', '/v1/plaid/link-token', headers, { purpose: 'autosave' })).linkToken;
console.log('  link token:', linkToken.slice(0, 24) + '…');
const pt = await plaid.sandboxPublicTokenCreate({
  institution_id: 'ins_109508',
  initial_products: [Products.Transactions, Products.Transfer],
});
const { accounts } = await call('POST', '/v1/plaid/exchange', headers, { publicToken: pt.data.public_token });
const checking = accounts.find((a: { subtype: string }) => a.subtype === 'checking');
const savings = accounts.find((a: { subtype: string }) => a.subtype === 'savings');
console.log(`  checking: ${checking.name} ••${checking.mask}   vault: ${savings.name} ••${savings.mask}`);

step('Choose the vault, pick checking, agree, and turn on automatic saving');
await call('PUT', '/v1/vault/account', headers, { accountId: savings.id });
const on = await call('PUT', '/v1/autosave', headers, {
  enabled: true,
  fromAccountId: checking.id,
  legalName: 'Sandbox Tester',
  consentVersion: '2026-12-21',
});
console.log('  enabled:', on.enabled, ' next sweep:', on.nextSweepAt);

step('Monday: two "Save it instead" taps ($50 and $25)');
await call('POST', '/v1/transfers/redirect', headers, { amountCents: 5_000, idempotencyKey: 'sandbox-save-1' });
const r = await call('POST', '/v1/transfers/redirect', headers, { amountCents: 2_500, idempotencyKey: 'sandbox-save-2' });
console.log('  queued for Friday:', r.autosave.queuedCents / 100);

step('Friday 15:05 UTC: the sweep starts one $75 debit from checking');
now = new Date('2026-12-25T15:05:00Z');
console.log('  started:', (await startDueSweeps(ctx)).started);
const sweep = ctx.db.prepare('SELECT * FROM sweeps').get() as { debit_id: string; credit_id: string | null; status: string; amount_cents: number };
console.log('  sweep:', sweep.status, sweep.amount_cents / 100, 'debit', sweep.debit_id);

step('Plaid: the debit posts, settles and becomes available');
for (const ev of ['posted', 'settled']) await plaid.sandboxTransferSimulate({ transfer_id: sweep.debit_id, event_type: ev });
await plaid.sandboxTransferLedgerSimulateAvailable({});
await advanceSweeps(ctx);
const s2 = ctx.db.prepare('SELECT * FROM sweeps').get() as typeof sweep;
console.log('  sweep:', s2.status, 'credit', s2.credit_id);

step('Plaid: the credit to the vault posts and settles');
for (const ev of ['posted', 'settled']) await plaid.sandboxTransferSimulate({ transfer_id: s2.credit_id!, event_type: ev });
console.log('  completed:', (await advanceSweeps(ctx)).completed);

step('What the app shows');
const v = await call('GET', '/v1/vault', headers);
console.log('  redirected into the vault:', v.redirectedCents / 100, ' still waiting:', v.awaitingTransferCents / 100);
console.log('  last sweep:', JSON.stringify(v.autosave.lastSweep));

step('One-time "Move it now": $40 from checking, straight away');
const once = await call('POST', '/v1/transfers/move-now', headers, {
  amountCents: 4_000,
  fromAccountId: checking.id,
  consentVersion: '2026-12-21',
  idempotencyKey: 'sandbox-once-1',
});
console.log('  status:', once.status, ' from:', once.fromAccount.name, '••' + once.fromAccount.mask);
console.log('  (the test system clears it at once; real transfers take 1–3 business days)');
const v2 = await call('GET', '/v1/vault', headers);
console.log('  redirected into the vault now:', v2.redirectedCents / 100);

step('Notifications that would have been sent');
for (const p of pushes) console.log('  •', p);
await app.close();
