import { describe, expect, it } from 'vitest';
import { isBlockedDomain } from '../src/detection/blocklist.js';
import { classifyTransaction } from '../src/detection/gambling.js';
import { parseQuestion } from '../src/routes/dns.js';
import { checkQuietPhones } from '../src/services/partners.js';
import type { NormalizedTransaction } from '../src/services/providers.js';
import { makeTestApp, type TestApp } from './helpers.js';

const tx = (id: string, date: string, name: string, cents = 5_000, extra: Partial<NormalizedTransaction> = {}): NormalizedTransaction => ({
  transactionId: id,
  accountId: 'acc_checking',
  amountCents: cents,
  date,
  name,
  merchantName: null,
  pending: false,
  category: null,
  mcc: null,
  ...extra,
});

async function linked(t: TestApp, history: NormalizedTransaction[]) {
  const user = await t.newUser();
  await t.app.inject({ method: 'POST', url: '/v1/plaid/exchange', headers: user.headers, payload: { publicToken: 'pub1' } });
  t.bank.pages.push({ added: history, modified: [], removed: [], nextCursor: 'c1', hasMore: false });
  await t.app.inject({ method: 'POST', url: '/v1/sync', headers: user.headers });
  return user;
}

const bankWatch = async (t: TestApp, headers: Record<string, string>) =>
  (await t.app.inject({ method: 'GET', url: '/v1/bank-watch', headers })).json();

describe('gambling detection', () => {
  it('knows prediction markets and sweepstakes casinos', () => {
    expect(classifyTransaction({ name: 'KALSHI INC NEW YORK' })).toMatchObject({ isGambling: true, matched: 'Kalshi' });
    expect(classifyTransaction({ name: 'POLYMARKET' })).toMatchObject({ isGambling: true });
    expect(classifyTransaction({ name: 'FORTUNECOINS.COM' })).toMatchObject({ isGambling: true, matched: 'Fortune Coins' });
    expect(classifyTransaction({ name: 'Rebate from Target' })).toEqual({ isGambling: false });
  });

  it('blocks betting domains and their subdomains only', () => {
    expect(isBlockedDomain('sportsbook.draftkings.com')).toBe(true);
    expect(isBlockedDomain('KALSHI.com.')).toBe(true);
    expect(isBlockedDomain('caesars.com')).toBe(false);
    expect(isBlockedDomain('notdraftkings.com')).toBe(false);
    expect(isBlockedDomain('apple.com')).toBe(false);
  });
});

describe('bank watch', () => {
  it('is off until a bank is linked', async () => {
    const t = await makeTestApp();
    const { headers } = await t.newUser();
    expect(await bankWatch(t, headers)).toEqual({ watching: false });
  });

  it('counts bet-free days from the last betting payment, and the year’s total', async () => {
    const t = await makeTestApp();
    const { headers } = await linked(t, [
      tx('t1', '2026-03-01', 'Grocery store'),
      tx('t2', '2026-11-10', 'FANDUEL SPORTSBOOK', 10_000),
      tx('t3', '2026-12-01', 'DRAFTKINGS', 2_500),
      tx('t4', '2026-12-05', 'DRAFTKINGS refund', -2_500, { name: 'DRAFTKINGS' }),
      tx('t5', '2026-12-15', 'DRAFTKINGS', 9_999, { pending: true }),
    ]);
    const w = await bankWatch(t, headers);
    expect(w).toMatchObject({
      watching: true,
      lastChargeDate: '2026-12-01',
      betFreeSince: '2026-12-02',
      betFreeDays: 19,
      spend30dCents: 2_500,
      spend365dCents: 12_500,
      newCharges: 0, // history from before linking isn't "new"
    });
    expect(w.charges.map((c: { merchant: string }) => c.merchant)).toEqual(['DraftKings', 'FanDuel']);
  });

  it('with no betting in the history, counts from the start of the history', async () => {
    const t = await makeTestApp();
    const { headers } = await linked(t, [tx('t1', '2026-06-21', 'Grocery store')]);
    expect(await bankWatch(t, headers)).toMatchObject({ betFreeSince: '2026-06-21', betFreeDays: 183 });
  });

  it('flags a new betting payment, until the user has seen it', async () => {
    const t = await makeTestApp();
    const { headers } = await linked(t, []);
    t.clock.now = new Date('2026-12-22T12:00:00Z');
    t.bank.pages.push({ added: [tx('n1', '2026-12-22', 'KALSHI')], modified: [], removed: [], nextCursor: 'c2', hasMore: false });
    await t.app.inject({ method: 'POST', url: '/v1/sync', headers });
    expect(await bankWatch(t, headers)).toMatchObject({ newCharges: 1, betFreeDays: 0 });
    await t.app.inject({ method: 'POST', url: '/v1/bank-watch/seen', headers });
    expect(await bankWatch(t, headers)).toMatchObject({ newCharges: 0 });
  });
});

describe('support partners', () => {
  async function invited(t: TestApp) {
    const user = await t.newUser();
    const res = await t.app.inject({
      method: 'POST',
      url: '/v1/partners',
      headers: { ...user.headers, host: 'redirect.example' },
      payload: { yourName: 'Sam', partnerName: 'Alex' },
    });
    expect(res.statusCode).toBe(201);
    const { url } = res.json();
    const path = new URL(url).pathname;
    return { ...user, path, url };
  }
  const accept = (t: TestApp, path: string, email = 'alex@example.com') =>
    t.app.inject({
      method: 'POST',
      url: `${path}/accept`,
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      payload: `email=${encodeURIComponent(email)}`,
    });
  const status = (t: TestApp, headers: Record<string, string>, protection: Record<string, boolean>, streakDays = 4) =>
    t.app.inject({ method: 'POST', url: '/v1/status', headers, payload: { protection, streakDays } });
  const allOn = { access: true, apps: true, blocker: true, alerts: true };

  it('invites by private link, and the partner accepts', async () => {
    const t = await makeTestApp({ env: { PUBLIC_URL: 'https://redirect.example' } });
    const { headers, path, url } = await invited(t);
    expect(url).toMatch(/^https:\/\/redirect\.example\/p\/[\w-]{32}$/);

    const invite = await t.app.inject({ method: 'GET', url: path });
    expect(invite.body).toContain('Sam asked you to be their support partner');
    expect(invite.body).toContain('won\'t see amounts');

    expect((await accept(t, path)).statusCode).toBe(303);
    const list = (await t.app.inject({ method: 'GET', url: '/v1/partners', headers })).json();
    expect(list.partners).toMatchObject([{ partnerName: 'Alex', accepted: true, emailAlerts: true }]);
    const page = await t.app.inject({ method: 'GET', url: path });
    expect(page.body).toContain('Sam&#39;s progress');
    expect(page.body).toContain('You joined as Sam');
  });

  it('tells the partner when protection is turned off, and by email', async () => {
    const t = await makeTestApp();
    const { headers, path } = await invited(t);
    await accept(t, path);
    await status(t, headers, allOn);
    await status(t, headers, { ...allOn, blocker: false, apps: false });
    await new Promise((r) => setTimeout(r, 0));
    const mail = t.email.sent.find((m) => m.to === 'alex@example.com')!;
    expect(mail.text).toContain("Sam's betting app blocks and Betting Blocker were turned off.");
    const page = (await t.app.inject({ method: 'GET', url: path })).body;
    expect(page).toContain('were turned off');
    expect(page).toContain('4 days</b><span>bet-free, as Sam reports it');
  });

  it('tells the partner about a betting payment once, without the amount', async () => {
    const t = await makeTestApp();
    const user = await t.newUser();
    await t.app.inject({ method: 'POST', url: '/v1/plaid/exchange', headers: user.headers, payload: { publicToken: 'pub1' } });
    const res = await t.app.inject({ method: 'POST', url: '/v1/partners', headers: user.headers, payload: { yourName: 'Sam', partnerName: 'Alex' } });
    const path = new URL(res.json().url).pathname;
    await accept(t, path);
    t.clock.now = new Date('2026-12-22T12:00:00Z');
    const charge = tx('g1', '2026-12-22', 'FANDUEL', 12_345);
    t.bank.pages.push({ added: [charge], modified: [], removed: [], nextCursor: 'c1', hasMore: false });
    await t.app.inject({ method: 'POST', url: '/v1/sync', headers: user.headers });
    t.bank.pages.push({ added: [], modified: [charge], removed: [], nextCursor: 'c2', hasMore: false });
    await t.app.inject({ method: 'POST', url: '/v1/sync', headers: user.headers });
    await new Promise((r) => setTimeout(r, 0));
    const mails = t.email.sent.filter((m) => m.to === 'alex@example.com');
    expect(mails).toHaveLength(1);
    expect(mails[0]!.text).toContain("A payment to FanDuel showed up in Sam's bank account.");
    expect(mails[0]!.text).not.toContain('123');
    const page = (await t.app.inject({ method: 'GET', url: path })).body;
    expect(page).toContain('without a betting payment, checked against Sam');
    expect(page).not.toContain('123.45');
  });

  it('notices when a phone goes quiet for three days, and when it’s back', async () => {
    const t = await makeTestApp();
    const { headers, path } = await invited(t);
    await accept(t, path);
    await status(t, headers, allOn);
    t.clock.now = new Date(t.clock.now.getTime() + 2 * 86_400_000);
    expect(checkQuietPhones(t.ctx)).toBe(0);
    t.clock.now = new Date(t.clock.now.getTime() + 2 * 86_400_000);
    expect(checkQuietPhones(t.ctx)).toBe(1);
    expect(checkQuietPhones(t.ctx)).toBe(0); // once
    await status(t, headers, allOn);
    const page = (await t.app.inject({ method: 'GET', url: path })).body;
    expect(page).toContain("hasn&#39;t opened Redirect in 3 days");
    expect(page).toContain('is checking in with Redirect again');
  });

  it('tells the partner when money leaves the vault, and the app checks in once', async () => {
    const t = await makeTestApp();
    const user = await t.newUser();
    await t.app.inject({ method: 'POST', url: '/v1/plaid/exchange', headers: user.headers, payload: { publicToken: 'pub1' } });
    await t.app.inject({ method: 'PUT', url: '/v1/vault/account', headers: user.headers, payload: { accountId: 'acc_savings' } });
    const res = await t.app.inject({ method: 'POST', url: '/v1/partners', headers: user.headers, payload: { yourName: 'Sam', partnerName: 'Alex' } });
    const path = new URL(res.json().url).pathname;
    await accept(t, path);
    const out = tx('v1', '2026-12-21', 'Transfer to checking', 40_000, { accountId: 'acc_savings' });
    t.bank.pages.push({ added: [out], modified: [], removed: [], nextCursor: 'c1', hasMore: false });
    await t.app.inject({ method: 'POST', url: '/v1/sync', headers: user.headers });
    await new Promise((r) => setTimeout(r, 0));
    const mails = t.email.sent.filter((m) => m.to === 'alex@example.com');
    expect(mails.map((m) => m.text).join()).toContain("Money was moved out of Sam's savings vault.");
    expect(mails.map((m) => m.text).join()).not.toContain('400');

    const vault = async () => (await t.app.inject({ method: 'GET', url: '/v1/vault', headers: user.headers })).json();
    expect((await vault()).lastWithdrawal).toMatchObject({ amountCents: 40_000, isNew: true });
    t.clock.now = new Date(t.clock.now.getTime() + 1_000);
    expect((await t.app.inject({ method: 'POST', url: '/v1/vault/withdrawal-seen', headers: user.headers })).statusCode).toBe(204);
    expect((await vault()).lastWithdrawal).toMatchObject({ isNew: false });
  });

  it('tells the partner when a 24-hour cooling-off starts', async () => {
    const t = await makeTestApp();
    const { headers, path } = await invited(t);
    await accept(t, path);
    const post = (what: string) => t.app.inject({ method: 'POST', url: '/v1/cooling-off', headers, payload: { what } });
    expect((await post('strict')).statusCode).toBe(204);
    expect((await post('everything')).statusCode).toBe(400);
    await new Promise((r) => setTimeout(r, 0));
    expect(t.email.sent.find((m) => m.to === 'alex@example.com')?.text).toContain(
      'Sam asked Redirect to turn off strict mode. It switches off in 24 hours.',
    );
    expect((await t.app.inject({ method: 'GET', url: path })).body).toContain('turn off strict mode');
  });

  it('limits partners, can remove them, and dead links show a friendly page', async () => {
    const t = await makeTestApp();
    const { headers, path } = await invited(t);
    for (let i = 0; i < 2; i++) {
      await t.app.inject({ method: 'POST', url: '/v1/partners', headers, payload: { yourName: 'Sam', partnerName: `P${i}` } });
    }
    const fourth = await t.app.inject({ method: 'POST', url: '/v1/partners', headers, payload: { yourName: 'Sam', partnerName: 'Too many' } });
    expect(fourth.statusCode).toBe(409);
    const { partners } = (await t.app.inject({ method: 'GET', url: '/v1/partners', headers })).json();
    expect((await t.app.inject({ method: 'DELETE', url: `/v1/partners/${partners[0].id}`, headers })).statusCode).toBe(204);
    const gone = await t.app.inject({ method: 'GET', url: path });
    expect(gone.statusCode).toBe(404);
    expect(gone.body).toContain('isn’t active');
  });
});

describe('Betting Blocker (DNS over HTTPS)', () => {
  function query(name: string, id = 0x1234) {
    const labels = name.split('.').flatMap((l) => [Buffer.from([l.length]), Buffer.from(l)]);
    const header = Buffer.alloc(12);
    header.writeUInt16BE(id, 0);
    header.writeUInt16BE(0x0100, 2); // RD
    header.writeUInt16BE(1, 4);
    return Buffer.concat([header, ...labels, Buffer.from([0, 0, 1, 0, 1])]);
  }

  it('answers "no such domain" for betting sites and passes the rest on, with caching', async () => {
    const asked: string[] = [];
    const t = await makeTestApp({
      dnsUpstream: async (q) => {
        asked.push(parseQuestion(q)!.name);
        const reply = Buffer.from(q);
        reply.writeUInt16BE(0x8180, 2);
        return reply;
      },
    });
    const { headers } = await t.newUser();
    const { url } = (await t.app.inject({ method: 'GET', url: '/v1/blocker', headers })).json();
    const path = new URL(url).pathname;
    expect(path).toMatch(/^\/dns-query\/[a-f0-9]{24}$/);
    const ask = (q: Buffer) =>
      t.app.inject({ method: 'POST', url: path, headers: { 'content-type': 'application/dns-message' }, payload: q });

    const blocked = await ask(query('api.draftkings.com'));
    expect(blocked.headers['content-type']).toBe('application/dns-message');
    expect(blocked.rawPayload.readUInt16BE(0)).toBe(0x1234);
    expect(blocked.rawPayload.readUInt16BE(2) & 0xf).toBe(3);
    expect(asked).toEqual([]);

    const ok = await ask(query('apple.com', 0x0001));
    expect(ok.rawPayload.readUInt16BE(2) & 0xf).toBe(0);
    const again = await ask(query('apple.com', 0x0002));
    expect(again.rawPayload.readUInt16BE(0)).toBe(0x0002); // cached reply, this query's ID
    expect(asked).toEqual(['apple.com']);

    // Partners can see it's in use.
    const after = (await t.app.inject({ method: 'GET', url: '/v1/blocker', headers })).json();
    expect(after.lastUsedAt).toBe(t.clock.now.toISOString());

    // GET form, and an unknown key still gets service.
    const get = await t.app.inject({
      method: 'GET',
      url: `/dns-query/unknownkey?dns=${query('fanduel.com').toString('base64url')}`,
    });
    expect(get.rawPayload.readUInt16BE(2) & 0xf).toBe(3);
  });

  it('answers "server failure" instead of hanging when the upstream is down', async () => {
    const t = await makeTestApp({ dnsUpstream: async () => { throw new Error('down'); } });
    const res = await t.app.inject({
      method: 'POST',
      url: '/dns-query',
      headers: { 'content-type': 'application/dns-message' },
      payload: query('apple.com'),
    });
    expect(res.rawPayload.readUInt16BE(2) & 0xf).toBe(2);
  });
});
