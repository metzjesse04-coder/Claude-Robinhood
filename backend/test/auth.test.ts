import { createHash } from 'node:crypto';
import { beforeEach, describe, expect, it } from 'vitest';
import { makeTestApp, type TestApp } from './helpers.js';

let t: TestApp;
beforeEach(async () => {
  t = await makeTestApp();
});

const sha = (s: string) => createHash('sha256').update(s).digest('hex');

/** A fake Apple identity token for one Apple account, with the nonce the app hashed. */
function appleToken(sub: string, rawNonce: string, extra: Record<string, unknown> = {}) {
  return JSON.stringify({ sub, email: `${sub}@privaterelay.appleid.com`, nonce: sha(rawNonce), ...extra });
}

async function apple(headers: Record<string, string>, sub = 'apple-sub-1', rawNonce = 'nonce-123456789012') {
  return t.app.inject({
    method: 'POST',
    url: '/v1/auth/apple',
    headers,
    payload: { identityToken: appleToken(sub, rawNonce), nonce: rawNonce },
  });
}

const me = async (headers: Record<string, string>) => (await t.app.inject({ method: 'GET', url: '/v1/me', headers })).json();
const bearer = (token: string) => ({ authorization: `Bearer ${token}` });

describe('Sign in with Apple', () => {
  it('saves the anonymous account to the Apple ID', async () => {
    const { headers, userId } = await t.newUser();
    expect(await me(headers)).toMatchObject({ signedIn: false });
    const res = await apple(headers);
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ userId, signedIn: true, providers: ['apple'], token: null, restored: false });
    expect((await me(headers)).email).toBe('apple-sub-1@privaterelay.appleid.com');
    // Signing in again on the same phone changes nothing.
    expect((await apple(headers)).json()).toMatchObject({ userId, token: null });
  });

  it('rejects a token whose nonce does not match, or a bad token', async () => {
    const { headers } = await t.newUser();
    const wrongNonce = await t.app.inject({
      method: 'POST',
      url: '/v1/auth/apple',
      headers,
      payload: { identityToken: appleToken('x', 'nonce-aaaaaaaaaaaaaaaa'), nonce: 'nonce-bbbbbbbbbbbbbbbb' },
    });
    expect(wrongNonce.statusCode).toBe(401);
    const bad = await t.app.inject({
      method: 'POST',
      url: '/v1/auth/apple',
      headers,
      payload: { identityToken: appleToken('x', 'nonce-aaaaaaaaaaaaaaaa', { bad: true }), nonce: 'nonce-aaaaaaaaaaaaaaaa' },
    });
    expect(bad.statusCode).toBe(401);
  });

  it('brings the account back on a new phone: banks, vault and progress', async () => {
    // Old phone: link a bank, pick a vault, back up progress, sign in.
    const old = await t.newUser();
    await t.app.inject({ method: 'POST', url: '/v1/plaid/exchange', headers: old.headers, payload: { publicToken: 'pub1' } });
    await t.app.inject({ method: 'PUT', url: '/v1/vault/account', headers: old.headers, payload: { accountId: 'acc_savings' } });
    const progress = {
      streakStart: '2026-12-01T00:00:00.000Z',
      bestStreakDays: 21,
      balanceCents: 7_500,
      redirects: 3,
      deposits: [{ date: '2026-12-20T18:00:00.000Z', cents: 5_000 }],
      reasons: ['For my kids'],
      goal: { name: 'Emergency fund', cents: 100_000 },
      urges: [{ date: '2026-12-20T18:00:00.000Z', trigger: 'gameOn', outcome: 'saved' as const }],
    };
    await t.app.inject({ method: 'PUT', url: '/v1/me/progress', headers: old.headers, payload: progress });
    await apple(old.headers);

    // New phone: a fresh anonymous account, then the same Apple ID.
    const fresh = await t.newUser();
    const res = await apple(fresh.headers, 'apple-sub-1', 'another-nonce-1234567');
    expect(res.json()).toMatchObject({ userId: old.userId, restored: true, signedIn: true, progress });
    const token: string = res.json().token;
    expect(token).toBeTruthy();

    // The new token sees the old account; the empty anonymous one is gone.
    const vault = (await t.app.inject({ method: 'GET', url: '/v1/vault', headers: bearer(token) })).json();
    expect(vault.account).toMatchObject({ id: 'acc_savings' });
    expect((await t.app.inject({ method: 'GET', url: '/v1/me', headers: fresh.headers })).statusCode).toBe(401);
    // The old phone still works too.
    expect((await me(old.headers)).userId).toBe(old.userId);
  });

  it('keeps what a phone did before signing in to an existing account', async () => {
    const old = await t.newUser();
    await apple(old.headers);
    const fresh = await t.newUser();
    await t.app.inject({
      method: 'POST',
      url: '/v1/transfers/redirect',
      headers: fresh.headers,
      payload: { amountCents: 2_500, idempotencyKey: 'before-sign-in-1' },
    });
    const { token } = (await apple(fresh.headers)).json();
    const ledger = (await t.app.inject({ method: 'GET', url: '/v1/ledger', headers: bearer(token) })).json();
    expect(ledger.entries.map((e: { amountCents: number }) => e.amountCents)).toEqual([2_500]);
  });

  it('will not switch a signed-in phone to another account', async () => {
    const a = await t.newUser();
    await apple(a.headers, 'apple-A');
    const b = await t.newUser();
    await apple(b.headers, 'apple-B');
    expect((await apple(b.headers, 'apple-A')).statusCode).toBe(409);
  });
});

describe('email codes', () => {
  async function start(headers: Record<string, string>, email: string) {
    return t.app.inject({ method: 'POST', url: '/v1/auth/email/start', headers, payload: { email } });
  }
  async function verify(headers: Record<string, string>, email: string, code: string) {
    return t.app.inject({ method: 'POST', url: '/v1/auth/email/verify', headers, payload: { email, code } });
  }

  it('signs in with a six-digit code sent by email', async () => {
    const { headers, userId } = await t.newUser();
    expect((await start(headers, '  Sam@Example.com ')).json()).toEqual({ sent: true, email: 'sam@example.com' });
    const code = t.email.lastCode('sam@example.com');
    expect(code).toMatch(/^\d{6}$/);
    expect(t.email.sent[0].text).toContain(code);
    const res = await verify(headers, 'sam@example.com', code);
    expect(res.json()).toMatchObject({ userId, signedIn: true, email: 'sam@example.com', providers: ['email'] });
    // A code works once.
    expect((await verify(headers, 'sam@example.com', code)).statusCode).toBe(400);
  });

  it('rejects wrong and expired codes, and locks after five tries', async () => {
    const { headers } = await t.newUser();
    await start(headers, 'sam@example.com');
    const code = t.email.lastCode('sam@example.com');
    const wrong = code === '000000' ? '111111' : '000000';
    for (let i = 0; i < 5; i++) expect((await verify(headers, 'sam@example.com', wrong)).statusCode).toBe(400);
    expect((await verify(headers, 'sam@example.com', code)).statusCode).toBe(429);

    await start(headers, 'sam@example.com');
    t.clock.now = new Date(t.clock.now.getTime() + 11 * 60_000);
    const expired = await verify(headers, 'sam@example.com', t.email.lastCode('sam@example.com'));
    expect(expired.json().message).toContain('expired');
  });

  it('limits codes to five an hour per address and checks the address', async () => {
    const { headers } = await t.newUser();
    expect((await start(headers, 'not-an-email')).statusCode).toBe(422);
    for (let i = 0; i < 5; i++) expect((await start(headers, 'sam@example.com')).statusCode).toBe(200);
    expect((await start(headers, 'sam@example.com')).statusCode).toBe(429);
    t.clock.now = new Date(t.clock.now.getTime() + 61 * 60_000);
    expect((await start(headers, 'sam@example.com')).statusCode).toBe(200);
  });

  it('is hidden when email is not set up', async () => {
    t = await makeTestApp({ noEmail: true });
    expect((await t.app.inject({ method: 'GET', url: '/v1/auth/options' })).json()).toEqual({ apple: true, email: false });
    const { headers } = await t.newUser();
    expect((await start(headers, 'sam@example.com')).statusCode).toBe(503);
  });
});

describe('signing out and deleting', () => {
  it('signing out stops this phone’s token but keeps the account', async () => {
    const old = await t.newUser();
    await apple(old.headers);
    const res = await t.app.inject({ method: 'POST', url: '/v1/auth/sign-out', headers: old.headers });
    expect(res.statusCode).toBe(204);
    expect((await t.app.inject({ method: 'GET', url: '/v1/me', headers: old.headers })).statusCode).toBe(401);
    const fresh = await t.newUser();
    expect((await apple(fresh.headers)).json()).toMatchObject({ userId: old.userId, restored: true });
  });

  it('deleting the account frees the Apple ID', async () => {
    const old = await t.newUser();
    await apple(old.headers);
    await t.app.inject({ method: 'DELETE', url: '/v1/me', headers: old.headers });
    const fresh = await t.newUser();
    expect((await apple(fresh.headers)).json()).toMatchObject({ userId: fresh.userId, restored: false });
  });
});
