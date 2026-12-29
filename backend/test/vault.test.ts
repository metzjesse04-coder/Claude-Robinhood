import { beforeEach, describe, expect, it } from 'vitest';
import { makeTestApp, tx, type TestApp } from './helpers.js';

let t: TestApp;
beforeEach(async () => {
  t = await makeTestApp(); // linked_savings is the default
});

async function setup(opts: { withPush?: boolean } = {}) {
  const { headers } = await t.newUser();
  if (opts.withPush !== false) {
    await t.app.inject({ method: 'PUT', url: '/v1/me/push-token', headers, payload: { apnsToken: 'ab'.repeat(32) } });
  }
  const link = await t.app.inject({ method: 'POST', url: '/v1/plaid/exchange', headers, payload: { publicToken: 'pub1' } });
  expect(link.statusCode).toBe(201);
  return { headers, link: link.json() };
}

const vault = async (headers: Record<string, string>) =>
  (await t.app.inject({ method: 'GET', url: '/v1/vault', headers })).json();

async function chooseVault(headers: Record<string, string>, accountId = 'acc_savings') {
  return t.app.inject({ method: 'PUT', url: '/v1/vault/account', headers, payload: { accountId } });
}

async function redirect(headers: Record<string, string>, amountCents: number) {
  return t.app.inject({
    method: 'POST',
    url: '/v1/transfers/redirect',
    headers,
    payload: { amountCents, idempotencyKey: `key-${Math.random()}` },
  });
}

async function syncWith(transactions: ReturnType<typeof tx>[]) {
  t.bank.pages.push({ added: transactions, modified: [], removed: [], nextCursor: `c${Math.random()}`, hasMore: false });
  const res = await t.app.inject({
    method: 'POST',
    url: '/webhooks/plaid',
    headers: { 'content-type': 'application/json', 'plaid-verification': 'valid' },
    payload: JSON.stringify({ webhook_type: 'TRANSACTIONS', webhook_code: 'SYNC_UPDATES_AVAILABLE', item_id: 'plaid-item-pub1' }),
  });
  expect(res.statusCode).toBe(200);
}

describe('linking accounts', () => {
  it('returns the accounts on the connection', async () => {
    const { link } = await setup();
    expect(link.accounts.map((a: { id: string }) => a.id)).toEqual(['acc_card', 'acc_checking', 'acc_savings']);
  });

  it('uses a linked savings account as the vault and shows its balance', async () => {
    const { headers } = await setup();
    expect((await vault(headers)).account).toBeNull();
    const res = await chooseVault(headers);
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({
      mode: 'linked_savings',
      account: { id: 'acc_savings', name: 'High-Yield Savings', mask: '1111' },
      balanceCents: 120_000,
    });
  });

  it('refuses a credit card or someone else’s account as the vault', async () => {
    const { headers } = await setup();
    expect((await chooseVault(headers, 'acc_card')).statusCode).toBe(422);
    const other = await t.newUser();
    expect((await chooseVault(other.headers, 'acc_savings')).statusCode).toBe(404);
  });
});

describe('redirects in linked-savings mode', () => {
  it('never moves money: a redirect waits until a deposit reaches the vault', async () => {
    const { headers } = await setup();
    await chooseVault(headers);
    expect((await redirect(headers, 5_000)).json()).toMatchObject({ status: 'pending' });
    expect((await redirect(headers, 2_500)).json()).toMatchObject({ status: 'pending' });
    expect(await vault(headers)).toMatchObject({ awaitingTransferCents: 7_500, redirectedCents: 0 });

    // The user moves $50 from checking into savings at their bank.
    t.bank.accounts[1]!.currentCents = 125_000;
    await syncWith([tx({ accountId: 'acc_savings', amountCents: -5_000, name: 'Transfer from checking', merchantName: null })]);

    expect(await vault(headers)).toMatchObject({ balanceCents: 125_000, awaitingTransferCents: 2_500, redirectedCents: 5_000 });
    expect(t.push.sent.map((p) => p.body)).toContain("$50 made it into your vault. That's money you kept.");
  });

  it('checks in when money leaves the vault', async () => {
    const { headers } = await setup();
    await chooseVault(headers);
    await syncWith([tx({ accountId: 'acc_savings', amountCents: 30_000, name: 'Transfer to checking', merchantName: null })]);
    expect(t.push.sent.at(-1)?.body).toMatch(/^We noticed \$300 left your vault\. Everything OK\?/);
    expect((await vault(headers)).lastWithdrawal).toEqual({ amountCents: 30_000, date: '2026-12-21', isNew: true });
  });

  it('handles each vault transaction once and ignores ones from before the vault was set', async () => {
    const { headers } = await setup();
    await chooseVault(headers);
    const out = tx({ accountId: 'acc_savings', amountCents: 10_000, merchantName: null });
    await syncWith([out, tx({ accountId: 'acc_savings', amountCents: 10_000, date: '2026-11-01', merchantName: null })]);
    await syncWith([out]);
    expect(t.push.sent.filter((p) => p.body.includes('left your vault'))).toHaveLength(1);
  });

  it('asks the user to match a gambling charge instead of moving money', async () => {
    const { headers } = await setup();
    await chooseVault(headers);
    await t.app.inject({ method: 'PUT', url: '/v1/me/settings', headers, payload: { mirrorEnabled: true } });
    await syncWith([tx({ amountCents: 4_000 })]);
    expect(t.push.sent.at(-1)?.body).toBe(
      "We noticed a $40 charge at DraftKings. Match it by moving $40 into your vault. One slip doesn't erase your progress.",
    );
    expect(await vault(headers)).toMatchObject({ awaitingTransferCents: 4_000 });
  });

  it('sends people to their bank for withdrawals and lets them delete their account', async () => {
    const { headers } = await setup();
    const wd = await t.app.inject({ method: 'POST', url: '/v1/withdrawals', headers, payload: { amountCents: 1_000, idempotencyKey: 'withdraw-1' } });
    expect(wd.statusCode).toBe(409);
    expect(wd.json().error).toBe('withdraw_at_bank');
    expect((await t.app.inject({ method: 'DELETE', url: '/v1/me', headers })).statusCode).toBe(204);
  });
});

describe('refresh on demand', () => {
  it('syncs every connection and returns the vault', async () => {
    const { headers } = await setup();
    await chooseVault(headers);
    t.bank.accounts[1]!.currentCents = 130_000;
    t.bank.pages.push({
      added: [tx({ accountId: 'acc_savings', amountCents: 30_000, merchantName: null })],
      modified: [],
      removed: [],
      nextCursor: 'c1',
      hasMore: false,
    });
    const res = await t.app.inject({ method: 'POST', url: '/v1/sync', headers });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ balanceCents: 130_000, lastWithdrawal: { amountCents: 30_000 } });
  });
});
