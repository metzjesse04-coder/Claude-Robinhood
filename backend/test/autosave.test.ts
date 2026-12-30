import { beforeEach, describe, expect, it } from 'vitest';
import { advanceSweeps, currentSweepTime, nextSweepTime, startDueSweeps } from '../src/services/autosave.js';
import { makeTestApp, tx, type TestApp } from './helpers.js';

// The test clock starts Monday 2026-12-21 12:00 UTC; sweeps run Fridays 15:00 UTC.
let t: TestApp;
beforeEach(async () => {
  t = await makeTestApp({ autosave: true });
});

const CONSENT = '2026-12-30';

async function setup() {
  const { headers, userId } = await t.newUser();
  await t.app.inject({ method: 'PUT', url: '/v1/me/push-token', headers, payload: { apnsToken: 'ab'.repeat(32) } });
  await t.app.inject({ method: 'POST', url: '/v1/plaid/link-token', headers, payload: { purpose: 'autosave' } });
  await t.app.inject({ method: 'POST', url: '/v1/plaid/exchange', headers, payload: { publicToken: 'pub1' } });
  await t.app.inject({ method: 'PUT', url: '/v1/vault/account', headers, payload: { accountId: 'acc_savings' } });
  return { headers, userId };
}

async function enable(headers: Record<string, string>, fromAccountId = 'acc_checking') {
  return t.app.inject({
    method: 'PUT',
    url: '/v1/autosave',
    headers,
    payload: { enabled: true, fromAccountId, legalName: 'Sam Test', consentVersion: CONSENT },
  });
}

async function save(headers: Record<string, string>, amountCents: number) {
  return t.app.inject({
    method: 'POST',
    url: '/v1/transfers/redirect',
    headers,
    payload: { amountCents, idempotencyKey: `key-${Math.random()}` },
  });
}

const autosave = async (headers: Record<string, string>) =>
  (await t.app.inject({ method: 'GET', url: '/v1/autosave', headers })).json();

function goTo(iso: string) {
  t.clock.now = new Date(iso);
}

async function moveNow(headers: Record<string, string>, amountCents: number, extra: Record<string, unknown> = {}) {
  return t.app.inject({
    method: 'POST',
    url: '/v1/transfers/move-now',
    headers,
    payload: {
      amountCents,
      fromAccountId: 'acc_checking',
      legalName: 'Sam Test',
      consentVersion: CONSENT,
      idempotencyKey: `once-${Math.random()}`,
      ...extra,
    },
  });
}

describe('move it now (one-time)', () => {
  it('moves one save right away from the chosen checking account', async () => {
    const { headers } = await setup();
    const res = await moveNow(headers, 5_000);
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({
      status: 'on_its_way',
      amountCents: 5_000,
      fromAccount: { id: 'acc_checking', mask: '0000' },
      autosave: { inTransitCents: 5_000, queuedCents: 0, enabled: false, hasLegalName: true },
    });
    expect(t.mover.started).toEqual([expect.objectContaining({ leg: 'debit', accountId: 'acc_checking', amountCents: 5_000 })]);

    t.mover.settle('debit');
    await advanceSweeps(t.ctx);
    t.mover.settle('credit');
    expect((await advanceSweeps(t.ctx)).completed).toBe(1);
    const v = (await t.app.inject({ method: 'GET', url: '/v1/vault', headers })).json();
    expect(v.redirectedCents).toBe(5_000);
    expect(t.push.sent.at(-1)?.body).toBe("$50 landed in your vault. That's money you kept.");
  });

  it('does not move money twice for the same tap', async () => {
    const { headers } = await setup();
    const key = { idempotencyKey: 'same-tap-123' };
    await moveNow(headers, 5_000, key);
    const again = await moveNow(headers, 5_000, key);
    expect(again.json().status).toBe('on_its_way');
    expect(t.mover.started).toHaveLength(1);
  });

  it('needs the minimum, a checking account, a name and current consent', async () => {
    const { headers } = await setup();
    expect((await moveNow(headers, 500)).statusCode).toBe(422);
    expect((await moveNow(headers, 5_000, { fromAccountId: 'acc_savings' })).statusCode).toBe(422);
    expect((await moveNow(headers, 5_000, { legalName: undefined })).statusCode).toBe(422);
    expect((await moveNow(headers, 5_000, { consentVersion: 'old' })).statusCode).toBe(409);
    expect(t.mover.started).toHaveLength(0);
    // The name is remembered after the first time.
    await moveNow(headers, 5_000);
    expect((await moveNow(headers, 2_000, { legalName: undefined })).json().status).toBe('on_its_way');
  });

  it('when declined, the save still counts and joins the weekly transfer', async () => {
    const { headers } = await setup();
    await enable(headers);
    t.mover.declineNext = 'there may not be enough in checking right now.';
    const res = await moveNow(headers, 5_000);
    expect(res.json()).toMatchObject({ status: 'declined', message: 'there may not be enough in checking right now.' });
    expect((await autosave(headers)).queuedCents).toBe(5_000);
    goTo('2026-12-25T15:05:00Z');
    await startDueSweeps(t.ctx);
    expect(t.mover.started.at(-1)).toMatchObject({ leg: 'debit', amountCents: 5_000 });
  });

  it('clears at once on the test system', async () => {
    t = await makeTestApp({ autosave: true, testSystem: true });
    const { headers } = await setup();
    expect((await moveNow(headers, 5_000)).json()).toMatchObject({ status: 'completed', autosave: { inTransitCents: 0 } });
  });
});

describe('sweep schedule', () => {
  it('finds the current and next Friday sweep', () => {
    expect(currentSweepTime(t.ctx).toISOString()).toBe('2026-12-18T15:00:00.000Z');
    expect(nextSweepTime(t.ctx).toISOString()).toBe('2026-12-25T15:00:00.000Z');
    goTo('2026-12-25T15:00:00Z');
    expect(currentSweepTime(t.ctx).toISOString()).toBe('2026-12-25T15:00:00.000Z');
  });
});

describe('turning automatic saving on', () => {
  it('needs a checking account that is not the vault', async () => {
    const { headers } = await setup();
    expect((await enable(headers, 'acc_savings')).statusCode).toBe(422);
    expect((await enable(headers, 'acc_card')).statusCode).toBe(422);
    const res = await enable(headers);
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({
      enabled: true,
      fromAccount: { id: 'acc_checking', mask: '0000' },
      nextSweepAt: '2026-12-25T15:00:00.000Z',
    });
  });

  it('needs the vault chosen first and the current consent', async () => {
    const { headers } = await t.newUser();
    await t.app.inject({ method: 'POST', url: '/v1/plaid/link-token', headers, payload: { purpose: 'autosave' } });
  await t.app.inject({ method: 'POST', url: '/v1/plaid/exchange', headers, payload: { publicToken: 'pub1' } });
    expect((await enable(headers)).statusCode).toBe(409);
    await t.app.inject({ method: 'PUT', url: '/v1/vault/account', headers, payload: { accountId: 'acc_savings' } });
    const old = await t.app.inject({
      method: 'PUT',
      url: '/v1/autosave',
      headers,
      payload: { enabled: true, fromAccountId: 'acc_checking', legalName: 'Sam Test', consentVersion: '2020-01-01' },
    });
    expect(old.statusCode).toBe(409);
  });

  it('is unavailable when no transfer provider is set up', async () => {
    t = await makeTestApp();
    const { headers } = await setup();
    expect((await autosave(headers)).available).toBe(false);
    expect((await enable(headers)).statusCode).toBe(503);
  });

  it('asks Plaid for transfer permission only on the autosave link', async () => {
    const { headers } = await t.newUser();
    await t.app.inject({ method: 'POST', url: '/v1/plaid/link-token', headers, payload: {} });
    await t.app.inject({ method: 'POST', url: '/v1/plaid/link-token', headers, payload: { purpose: 'autosave' } });
    expect(t.bank.linkOptions).toEqual([{ forTransfers: false }, { forTransfers: true }]);
  });
});

describe('the weekly sweep', () => {
  it('moves the whole week in one transfer: checking → vault', async () => {
    const { headers } = await setup();
    await enable(headers);
    const first = await save(headers, 5_000);
    expect(first.json().autosave).toMatchObject({ enabled: true, queuedCents: 5_000 });
    await save(headers, 2_500);
    expect((await autosave(headers)).queuedCents).toBe(7_500);

    // Not due yet.
    await startDueSweeps(t.ctx);
    expect(t.mover.started).toHaveLength(0);

    goTo('2026-12-25T15:05:00Z');
    expect((await startDueSweeps(t.ctx)).started).toBe(1);
    expect((await startDueSweeps(t.ctx)).started).toBe(0); // once per week
    expect(t.mover.started).toEqual([
      expect.objectContaining({ leg: 'debit', accountId: 'acc_checking', amountCents: 7_500, legalName: 'Sam Test', accessToken: 'access-pub1' }),
    ]);
    expect(await autosave(headers)).toMatchObject({ queuedCents: 0, inTransitCents: 7_500 });

    // Saves after the sweep time wait for next week.
    await save(headers, 1_000);
    expect((await autosave(headers)).queuedCents).toBe(1_000);

    // Debit clears → credit to the vault.
    await advanceSweeps(t.ctx);
    expect(t.mover.started).toHaveLength(1);
    t.mover.settle('debit');
    await advanceSweeps(t.ctx);
    expect(t.mover.started[1]).toMatchObject({ leg: 'credit', accountId: 'acc_savings', amountCents: 7_500 });

    // Credit lands → the saves are done.
    t.mover.settle('credit');
    expect((await advanceSweeps(t.ctx)).completed).toBe(1);
    const v = (await t.app.inject({ method: 'GET', url: '/v1/vault', headers })).json();
    expect(v.redirectedCents).toBe(7_500);
    expect(v.awaitingTransferCents).toBe(1_000);
    expect(v.autosave.lastSweep).toMatchObject({ amountCents: 7_500, status: 'completed' });
    expect(t.push.sent.at(-1)?.body).toContain('$75 landed in your vault');
  });

  it('does not count the arriving deposit twice', async () => {
    const { headers } = await setup();
    await enable(headers);
    await save(headers, 5_000);
    goTo('2026-12-25T15:05:00Z');
    await startDueSweeps(t.ctx);
    t.mover.settle('debit');
    await advanceSweeps(t.ctx);
    await save(headers, 5_000); // a later save, waiting for next week

    // The sweep's deposit shows up on the vault account.
    t.bank.pages.push({
      added: [tx({ accountId: 'acc_savings', amountCents: -5_000, name: 'Redirect', merchantName: null, date: '2026-12-28' })],
      modified: [],
      removed: [],
      nextCursor: 'c1',
      hasMore: false,
    });
    goTo('2026-12-28T12:00:00Z');
    await t.app.inject({
      method: 'POST',
      url: '/webhooks/plaid',
      headers: { 'content-type': 'application/json', 'plaid-verification': 'valid' },
      payload: JSON.stringify({ webhook_type: 'TRANSACTIONS', webhook_code: 'SYNC_UPDATES_AVAILABLE', item_id: 'plaid-item-pub1' }),
    });
    // The later save is still waiting: the deposit belonged to the sweep.
    expect((await autosave(headers)).queuedCents).toBe(5_000);
  });

  it('skips the week when Plaid says checking may not cover it, and keeps the saves', async () => {
    const { headers } = await setup();
    await enable(headers);
    await save(headers, 5_000);
    goTo('2026-12-25T15:05:00Z');
    t.mover.declineNext = 'there may not be enough in checking right now.';
    await startDueSweeps(t.ctx);
    const a = await autosave(headers);
    expect(a.queuedCents).toBe(5_000);
    expect(a.lastSweep).toMatchObject({ status: 'skipped' });
    expect(t.push.sent.at(-1)?.body).toContain('skipped');

    // Next week it goes through.
    goTo('2027-01-01T15:05:00Z');
    expect((await startDueSweeps(t.ctx)).started).toBe(1);
  });

  it('puts the saves back if the bank returns the debit', async () => {
    const { headers } = await setup();
    await enable(headers);
    await save(headers, 5_000);
    goTo('2026-12-25T15:05:00Z');
    await startDueSweeps(t.ctx);
    t.mover.settle('debit', 'failed');
    await advanceSweeps(t.ctx);
    expect(await autosave(headers)).toMatchObject({ queuedCents: 5_000, inTransitCents: 0 });
    expect(t.mover.started.filter((s) => s.leg === 'credit')).toHaveLength(0);
  });

  it('retries a failed credit, then flags it for a person', async () => {
    const { headers } = await setup();
    await enable(headers);
    await save(headers, 5_000);
    goTo('2026-12-25T15:05:00Z');
    await startDueSweeps(t.ctx);
    t.mover.settle('debit');
    await advanceSweeps(t.ctx);
    for (let i = 0; i < 3; i++) {
      t.mover.settle('credit', 'failed');
      await advanceSweeps(t.ctx);
    }
    expect(t.mover.started.filter((s) => s.leg === 'credit')).toHaveLength(3);
    expect((await autosave(headers)).lastSweep.status).toBe('needs_attention');
    expect((await advanceSweeps(t.ctx)).completed).toBe(0);
  });

  it('caps one sweep and leaves the rest for next week', async () => {
    const { headers } = await setup();
    await enable(headers);
    for (let i = 0; i < 3; i++) await save(headers, 50_000);
    goTo('2026-12-25T15:05:00Z');
    await startDueSweeps(t.ctx);
    expect(t.mover.started[0].amountCents).toBe(100_000);
    expect((await autosave(headers)).queuedCents).toBe(50_000);
  });

  it('runs now on the test system only', async () => {
    const { headers } = await setup();
    await enable(headers);
    await save(headers, 5_000);
    expect((await t.app.inject({ method: 'POST', url: '/v1/autosave/run-now', headers })).statusCode).toBe(404);

    t = await makeTestApp({ autosave: true, testSystem: true });
    const u = await setup();
    await enable(u.headers);
    await save(u.headers, 5_000);
    expect((await autosave(u.headers)).canRunNow).toBe(true);
    const res = await t.app.inject({ method: 'POST', url: '/v1/autosave/run-now', headers: u.headers });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ queuedCents: 0, lastSweep: { amountCents: 5_000, status: 'completed' } });
  });

  it('stops when turned off', async () => {
    const { headers } = await setup();
    await enable(headers);
    await save(headers, 5_000);
    const off = await t.app.inject({ method: 'PUT', url: '/v1/autosave', headers, payload: { enabled: false } });
    expect(off.json().enabled).toBe(false);
    goTo('2026-12-25T15:05:00Z');
    expect((await startDueSweeps(t.ctx)).started).toBe(0);
  });
});
