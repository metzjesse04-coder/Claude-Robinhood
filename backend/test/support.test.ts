import { describe, expect, it } from 'vitest';
import { makeTestApp } from './helpers.js';

const basic = (password: string) => ({ authorization: `Basic ${Buffer.from(`admin:${password}`).toString('base64')}` });
const PASSWORD = 'correct-horse-battery';

describe('Contact us', () => {
  it('saves the message and emails it to the support address', async () => {
    const t = await makeTestApp({ env: { SUPPORT_EMAIL: 'support@example.com' } });
    const { headers } = await t.newUser();
    const res = await t.app.inject({
      method: 'POST',
      url: '/v1/support',
      headers,
      payload: { message: 'The save button did nothing', replyEmail: 'sam@example.com', appVersion: '0.1.0 (25)' },
    });
    expect(res.json()).toEqual({ sent: true });
    await new Promise((r) => setTimeout(r, 0));
    expect(t.email.sent.at(-1)).toMatchObject({ to: 'support@example.com' });
    expect(t.email.sent.at(-1)!.text).toContain('The save button did nothing');
  });

  it('checks the message and limits it to five an hour', async () => {
    const t = await makeTestApp();
    const { headers } = await t.newUser();
    expect((await t.app.inject({ method: 'POST', url: '/v1/support', headers, payload: { message: '  ' } })).statusCode).toBe(400);
    for (let i = 0; i < 5; i++) {
      const ok = await t.app.inject({ method: 'POST', url: '/v1/support', headers, payload: { message: `hi ${i}` } });
      expect(ok.statusCode).toBe(200);
    }
    expect((await t.app.inject({ method: 'POST', url: '/v1/support', headers, payload: { message: 'again' } })).statusCode).toBe(429);
  });
});

describe('admin page', () => {
  it('is off without a password', async () => {
    const t = await makeTestApp();
    expect((await t.app.inject({ method: 'GET', url: '/admin' })).statusCode).toBe(404);
  });

  it('needs the password, shows numbers and messages, and marks them handled', async () => {
    const t = await makeTestApp({ env: { ADMIN_PASSWORD: PASSWORD } });
    expect((await t.app.inject({ method: 'GET', url: '/admin' })).statusCode).toBe(401);
    expect((await t.app.inject({ method: 'GET', url: '/admin', headers: basic('wrong-password-123') })).statusCode).toBe(401);

    const { headers } = await t.newUser();
    await t.app.inject({ method: 'POST', url: '/v1/support', headers, payload: { message: '<b>Help</b> please' } });
    const page = await t.app.inject({ method: 'GET', url: '/admin', headers: basic(PASSWORD) });
    expect(page.statusCode).toBe(200);
    expect(page.body).toContain('people using Redirect');
    expect(page.body).toContain('&lt;b&gt;Help&lt;/b&gt; please');
    const id = /messages\/(sup_[a-f0-9]+)\/handled/.exec(page.body)![1];

    const done = await t.app.inject({ method: 'POST', url: `/admin/messages/${id}/handled`, headers: basic(PASSWORD) });
    expect(done.statusCode).toBe(303);
    expect((await t.app.inject({ method: 'GET', url: '/admin', headers: basic(PASSWORD) })).body).toContain('Handled');
  });
});
