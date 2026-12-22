import { expect, it } from 'vitest';
import { makeTestApp } from './helpers.js';

it('serves the privacy policy as a web page', async () => {
  const t = await makeTestApp();
  const res = await t.app.inject({ method: 'GET', url: '/privacy' });
  expect(res.statusCode).toBe(200);
  expect(res.headers['content-type']).toContain('text/html');
  expect(res.body).toContain('Privacy policy');
  expect(res.body).toContain('use the Help tab in the app');
});
