import { describe, expect, it } from 'vitest';
import { currentSweepTime, nextSweepTime } from '../src/services/autosave.js';
import { makeTestApp, tx, type TestApp } from './helpers.js';

// One person's path through bank watch and the vault, the way the app drives it.
const CONSENT = '2026-12-30';
const realTime = { ONE_TIME_MIN_CENTS: '100', SWEEP_EVERY: 'day' };

async function call(t: TestApp, headers: Record<string, string>, method: 'GET' | 'POST' | 'PUT', url: string, payload?: object) {
  return t.app.inject({ method, url, headers, ...(payload ? { payload } : {}) });
}

async function link(t: TestApp, headers: Record<string, string>, purpose: 'general' | 'autosave', token: string) {
  await call(t, headers, 'POST', '/v1/plaid/link-token', { purpose });
  return call(t, headers, 'POST', '/v1/plaid/exchange', { publicToken: token });
}

async function syncWith(t: TestApp, headers: Record<string, string>, added: ReturnType<typeof tx>[]) {
  t.bank.pages.push({ added, modified: [], removed: [], nextCursor: `c${Math.random()}`, hasMore: false });
  return call(t, headers, 'POST', '/v1/sync');
}

describe('bank watch and the vault, start to finish', () => {
  it('links once, reads the history, sets up the vault and moves a $5 save at once', async () => {
    const t = await makeTestApp({ autosave: true, testSystem: true, env: realTime });
    const { headers } = await t.newUser();
    expect((await link(t, headers, 'autosave', 'pub1')).statusCode).toBe(201);

    // Straight after linking, the history is still on its way.
    expect((await call(t, headers, 'GET', '/v1/bank-watch')).json()).toMatchObject({ watching: true, historyReady: false });

    await syncWith(t, headers, [
      tx({ transactionId: 'g1', accountId: 'acc_checking', amountCents: 6_000, date: '2026-12-11', name: 'DRAFTKINGS', merchantName: 'DraftKings' }),
      tx({ transactionId: 'n1', accountId: 'acc_checking', amountCents: 4_500, date: '2026-12-15', name: 'Groceries', merchantName: 'Grocer' }),
    ]);
    const watch = (await call(t, headers, 'GET', '/v1/bank-watch')).json();
    expect(watch).toMatchObject({ watching: true, historyReady: true, accountsWatched: 2, spend30dCents: 6_000, betFreeDays: 9 });
    expect(watch.charges).toHaveLength(1);

    // Every depository account from this link can move money.
    const { accounts } = (await call(t, headers, 'GET', '/v1/accounts')).json();
    expect(accounts.filter((a: { canMoveMoney: boolean }) => a.canMoveMoney).map((a: { id: string }) => a.id).sort())
      .toEqual(['acc_checking', 'acc_savings']);

    expect((await call(t, headers, 'PUT', '/v1/vault/account', { accountId: 'acc_savings' })).statusCode).toBe(200);
    const on = await call(t, headers, 'PUT', '/v1/autosave', {
      enabled: true, fromAccountId: 'acc_checking', legalName: 'Sam Test', consentVersion: CONSENT,
    });
    expect(on.json()).toMatchObject({ enabled: true, oneTimeMinCents: 100 });

    const moved = await call(t, headers, 'POST', '/v1/transfers/move-now', {
      amountCents: 500, fromAccountId: 'acc_checking', consentVersion: CONSENT, idempotencyKey: 'tap-0001',
    });
    expect(moved.json()).toMatchObject({ status: 'completed', amountCents: 500 });
    expect((await call(t, headers, 'GET', '/v1/vault')).json()).toMatchObject({
      account: { id: 'acc_savings' },
      awaitingTransferCents: 0,
    });
  });

  it('asks to reconnect a read-only bank, then folds the new link into the old one', async () => {
    const t = await makeTestApp({ autosave: true, env: realTime });
    const { headers } = await t.newUser();
    await link(t, headers, 'general', 'pub1');
    await call(t, headers, 'PUT', '/v1/vault/account', { accountId: 'acc_savings' });
    const first = (await call(t, headers, 'GET', '/v1/accounts')).json().accounts;
    expect(first.every((a: { canMoveMoney: boolean }) => !a.canMoveMoney)).toBe(true);

    const refused = await call(t, headers, 'PUT', '/v1/autosave', {
      enabled: true, fromAccountId: 'acc_checking', legalName: 'Sam Test', consentVersion: CONSENT,
    });
    expect(refused.statusCode).toBe(409);
    expect(refused.json().message).toMatch(/Reconnect this bank/);

    // Plaid gives the same accounts new ids on a new link.
    t.bank.accounts = t.bank.accounts.map((a) => ({ ...a, accountId: `${a.accountId}_2` }));
    expect((await link(t, headers, 'autosave', 'pub2')).statusCode).toBe(201);
    const accounts = (await call(t, headers, 'GET', '/v1/accounts')).json().accounts;
    expect(accounts.map((a: { id: string }) => a.id).sort()).toEqual(['acc_card_2', 'acc_checking_2', 'acc_savings_2']);
    expect(accounts.find((a: { id: string }) => a.id === 'acc_savings_2')).toMatchObject({ isVault: true, canMoveMoney: true });
    expect(t.bank.removed).toEqual(['access-pub1']);

    const on = await call(t, headers, 'PUT', '/v1/autosave', {
      enabled: true, fromAccountId: 'acc_checking_2', legalName: 'Sam Test', consentVersion: CONSENT,
    });
    expect(on.statusCode).toBe(200);
  });

  it('does not call a savings account alone "bank-checked"', async () => {
    const t = await makeTestApp({ env: realTime });
    const { headers } = await t.newUser();
    t.bank.accounts = t.bank.accounts.filter((a) => a.subtype === 'savings');
    await link(t, headers, 'general', 'pub1');
    expect((await call(t, headers, 'GET', '/v1/bank-watch')).json()).toEqual({ watching: false, needsSpendingAccount: true });
  });

  it('retries leftover saves every day', async () => {
    const t = await makeTestApp({ autosave: true, env: realTime });
    expect(currentSweepTime(t.ctx).toISOString()).toBe('2026-12-20T15:00:00.000Z');
    expect(nextSweepTime(t.ctx).toISOString()).toBe('2026-12-21T15:00:00.000Z');
  });
});
