import { beforeEach, describe, expect, it } from 'vitest';
import { releaseDueWithdrawals } from '../src/services/ledger.js';
import { makeTestApp, tx, type TestApp } from './helpers.js';

let t: TestApp;

beforeEach(async () => {
  t = await makeTestApp({ vaultMode: 'custodial' });
});

async function summary(headers: Record<string, string>) {
  return (await t.app.inject({ method: 'GET', url: '/v1/summary', headers })).json();
}

async function redirect(headers: Record<string, string>, amountCents: number, key = `key-${Math.random()}`) {
  return t.app.inject({ method: 'POST', url: '/v1/transfers/redirect', headers, payload: { amountCents, idempotencyKey: key } });
}

async function linkBank(headers: Record<string, string>, publicToken = 'pub1') {
  const res = await t.app.inject({ method: 'POST', url: '/v1/plaid/exchange', headers, payload: { publicToken } });
  expect(res.statusCode).toBe(201);
  return `plaid-item-${publicToken}`;
}

async function plaidWebhook(plaidItemId: string, signature = 'valid') {
  return t.app.inject({
    method: 'POST',
    url: '/webhooks/plaid',
    headers: { 'content-type': 'application/json', 'plaid-verification': signature },
    payload: JSON.stringify({ webhook_type: 'TRANSACTIONS', webhook_code: 'SYNC_UPDATES_AVAILABLE', item_id: plaidItemId }),
  });
}

describe('auth', () => {
  it('rejects requests without a valid token', async () => {
    expect((await t.app.inject({ method: 'GET', url: '/v1/summary' })).statusCode).toBe(401);
    const res = await t.app.inject({ method: 'GET', url: '/v1/summary', headers: { authorization: 'Bearer nope' } });
    expect(res.statusCode).toBe(401);
  });
});

describe('redirect transfers', () => {
  it('adds to the emergency fund', async () => {
    const { headers } = await t.newUser();
    const res = await redirect(headers, 5_000);
    expect(res.statusCode).toBe(201);
    expect(res.json()).toMatchObject({ kind: 'redirect', amountCents: 5_000, status: 'completed' });
    expect(await summary(headers)).toMatchObject({ balanceCents: 5_000, redirectCount: 1 });
  });

  it('never moves money twice for the same idempotency key', async () => {
    const { headers } = await t.newUser();
    expect((await redirect(headers, 5_000, 'same-key-123')).statusCode).toBe(201);
    expect((await redirect(headers, 5_000, 'same-key-123')).statusCode).toBe(200);
    expect(await summary(headers)).toMatchObject({ balanceCents: 5_000, redirectCount: 1 });
  });

  it('validates the amount', async () => {
    const { headers } = await t.newUser();
    expect((await redirect(headers, 50)).statusCode).toBe(400);
    expect((await redirect(headers, 1.5 as unknown as number)).statusCode).toBe(400);
  });

  it('keeps users’ funds separate', async () => {
    const a = await t.newUser();
    const b = await t.newUser();
    await redirect(a.headers, 5_000);
    expect(await summary(b.headers)).toMatchObject({ balanceCents: 0 });
  });
});

describe('withdrawals', () => {
  it('waits out the hold before paying out, and can be canceled', async () => {
    const { headers } = await t.newUser();
    await redirect(headers, 10_000);

    const first = await t.app.inject({ method: 'POST', url: '/v1/withdrawals', headers, payload: { amountCents: 4_000, idempotencyKey: 'wd-one-1' } });
    expect(first.statusCode).toBe(201);
    expect(first.json()).toMatchObject({ status: 'held', amountCents: -4_000, availableAt: '2026-12-24T12:00:00.000Z' });
    expect(await summary(headers)).toMatchObject({ balanceCents: 10_000, availableToWithdrawCents: 6_000 });

    // Can't withdraw more than what's left.
    const tooMuch = await t.app.inject({ method: 'POST', url: '/v1/withdrawals', headers, payload: { amountCents: 7_000, idempotencyKey: 'wd-two-2' } });
    expect(tooMuch.statusCode).toBe(422);

    // Nothing is paid out before the hold ends.
    t.clock.now = new Date('2026-12-24T11:59:00Z');
    expect(await releaseDueWithdrawals(t.ctx)).toBe(0);

    t.clock.now = new Date('2026-12-24T12:00:00Z');
    expect(await releaseDueWithdrawals(t.ctx)).toBe(1);
    expect(await summary(headers)).toMatchObject({ balanceCents: 6_000, heldWithdrawalCents: 0 });

    const second = await t.app.inject({ method: 'POST', url: '/v1/withdrawals', headers, payload: { amountCents: 1_000, idempotencyKey: 'wd-three-3' } });
    const cancel = await t.app.inject({ method: 'POST', url: `/v1/withdrawals/${second.json().id}/cancel`, headers });
    expect(cancel.json()).toMatchObject({ status: 'canceled' });
    expect(await summary(headers)).toMatchObject({ availableToWithdrawCents: 6_000 });
  });
});

describe('Plaid webhook → gambling detection → mirror savings', () => {
  async function userWithMirror() {
    const user = await t.newUser();
    await t.app.inject({ method: 'PUT', url: '/v1/me/settings', headers: user.headers, payload: { mirrorEnabled: true } });
    await t.app.inject({ method: 'PUT', url: '/v1/me/push-token', headers: user.headers, payload: { apnsToken: 'a'.repeat(64) } });
    return user;
  }

  it('rejects webhooks without a valid signature', async () => {
    expect((await plaidWebhook('anything', 'forged')).statusCode).toBe(401);
  });

  it('mirrors a posted gambling charge into savings and notifies the user', async () => {
    const { headers } = await userWithMirror();
    const itemId = await linkBank(headers);
    t.bank.pages.push({
      added: [tx({ amountCents: 4_000, name: 'PAYPAL *FANDUEL', merchantName: null }), tx({ name: 'Kroger', merchantName: 'Kroger' })],
      modified: [],
      removed: [],
      nextCursor: 'c1',
      hasMore: false,
    });

    expect((await plaidWebhook(itemId)).statusCode).toBe(200);
    expect(await summary(headers)).toMatchObject({ balanceCents: 4_000, mirrorCount: 1, gamblingSpend30dCents: 4_000 });
    expect(t.push.sent).toHaveLength(1);
    expect(t.push.sent[0]!.body).toContain('$40 charge at FanDuel');
  });

  it('does not mirror the same charge twice when Plaid sends it again', async () => {
    const { headers } = await userWithMirror();
    const itemId = await linkBank(headers);
    const charge = tx({ amountCents: 4_000 });
    t.bank.pages.push({ added: [charge], modified: [], removed: [], nextCursor: 'c1', hasMore: false });
    t.bank.pages.push({ added: [], modified: [charge], removed: [], nextCursor: 'c2', hasMore: false });

    await plaidWebhook(itemId);
    await plaidWebhook(itemId);
    expect(await summary(headers)).toMatchObject({ balanceCents: 4_000, mirrorCount: 1 });
    expect(t.bank.syncCalls).toEqual([null, 'c1']);
  });

  it('ignores pending charges and old history from before the bank was linked', async () => {
    const { headers } = await userWithMirror();
    const itemId = await linkBank(headers);
    t.bank.pages.push({
      added: [tx({ pending: true }), tx({ date: '2025-06-01' }), tx({ date: '2026-12-19' })],
      modified: [],
      removed: [],
      nextCursor: 'c1',
      hasMore: false,
    });

    await plaidWebhook(itemId);
    // Only the posted charge from within the 3-day grace window is mirrored.
    expect(await summary(headers)).toMatchObject({ balanceCents: 5_000, mirrorCount: 1 });
  });

  it('does not pull money when checking is low, but still lets the user know', async () => {
    const { headers } = await userWithMirror();
    const itemId = await linkBank(headers);
    t.bank.balanceCents = 12_000;
    t.bank.pages.push({ added: [tx({ amountCents: 5_000 })], modified: [], removed: [], nextCursor: 'c1', hasMore: false });

    await plaidWebhook(itemId);
    expect(await summary(headers)).toMatchObject({ balanceCents: 0, mirrorCount: 0 });
    expect(t.push.sent[0]!.body).toContain("didn't move any money");
  });

  it('does nothing when mirror savings is off', async () => {
    const { headers } = await t.newUser();
    const itemId = await linkBank(headers);
    t.bank.pages.push({ added: [tx()], modified: [], removed: [], nextCursor: 'c1', hasMore: false });

    await plaidWebhook(itemId);
    expect(await summary(headers)).toMatchObject({ balanceCents: 0, gamblingSpend30dCents: 5_000 });
    expect(t.push.sent).toHaveLength(0);
  });

  it('reads all pages before saving the cursor', async () => {
    const { headers } = await userWithMirror();
    const itemId = await linkBank(headers);
    t.bank.pages.push({ added: [tx({ amountCents: 1_000 })], modified: [], removed: [], nextCursor: 'p1', hasMore: true });
    t.bank.pages.push({ added: [tx({ amountCents: 2_000 })], modified: [], removed: [], nextCursor: 'p2', hasMore: false });

    await plaidWebhook(itemId);
    expect(await summary(headers)).toMatchObject({ balanceCents: 3_000, mirrorCount: 2 });
    const row = t.ctx.db.prepare('SELECT cursor FROM plaid_items').get() as { cursor: string };
    expect(row.cursor).toBe('p2');
  });
});

describe('account deletion', () => {
  it('requires an empty fund, then removes the user and revokes bank access', async () => {
    const { headers } = await t.newUser();
    await linkBank(headers);
    await redirect(headers, 2_000);
    expect((await t.app.inject({ method: 'DELETE', url: '/v1/me', headers })).statusCode).toBe(409);

    await t.app.inject({ method: 'POST', url: '/v1/withdrawals', headers, payload: { amountCents: 2_000, idempotencyKey: 'wd-all-1' } });
    t.clock.now = new Date('2026-12-25T12:00:00Z');
    await releaseDueWithdrawals(t.ctx);

    expect((await t.app.inject({ method: 'DELETE', url: '/v1/me', headers })).statusCode).toBe(204);
    expect(t.bank.removed).toEqual(['access-pub1']);
    expect((await t.app.inject({ method: 'GET', url: '/v1/summary', headers })).statusCode).toBe(401);
  });
});
