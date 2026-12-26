import type { FastifyInstance } from 'fastify';
import type { AppContext } from '../services/providers.js';

/**
 * The privacy policy the app links to (App Store Connect needs a URL too).
 * DRAFT: have it reviewed before launch. Set SUPPORT_EMAIL to show a contact address.
 */
export async function privacyRoutes(app: FastifyInstance, ctx: AppContext) {
  app.get('/privacy', async (_request, reply) => {
    const contact = ctx.config.SUPPORT_EMAIL
      ? `email <a href="mailto:${ctx.config.SUPPORT_EMAIL}">${ctx.config.SUPPORT_EMAIL}</a>`
      : 'use the Help tab in the app';
    reply.type('text/html; charset=utf-8');
    return PAGE.replace('{{CONTACT}}', contact);
  });
}

const PAGE = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Redirect · Privacy policy</title>
<style>
  body { font: 17px/1.55 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; color: #14201A;
         background: #F6F7F4; margin: 0; padding: 32px 20px 64px; }
  main { max-width: 680px; margin: 0 auto; }
  h1 { font-size: 30px; margin: 0 0 4px; } h2 { font-size: 20px; margin: 32px 0 8px; }
  p, li { color: #2B3A32; } .muted { color: #5B6660; font-size: 15px; }
  a { color: #0F6E5A; }
</style></head><body><main>
<h1>Privacy policy</h1>
<p class="muted">Redirect · Last updated December 22, 2026</p>

<p>Redirect helps you stop betting: it pauses the betting apps you choose and helps you save the money
instead. We collect as little as we can, we never sell your data, and we never show ads.</p>

<h2>What stays on your phone</h2>
<ul>
  <li><b>Which apps you block.</b> Apple's Screen Time keeps your choices private: Redirect itself can't see
      which apps you picked or what you do in them, and nothing about them is sent to us.</li>
  <li><b>Your streak, your saves and your settings.</b> These are stored on your phone.</li>
</ul>

<h2>What we keep on our server</h2>
<ul>
  <li><b>Your account.</b> A random ID for your phone. If you create an account to save your progress, we also
      keep how you sign in: your Apple ID's private identifier and email (which can be Apple's "Hide My Email"
      relay address), or the email address you gave us. We use your email only to send sign-in codes and
      important account messages, never marketing.</li>
  <li><b>Your progress</b>, if you created an account: your bet-free streak and the saves you've recorded, so
      they come back if you change phones.</li>
</ul>
<ul>
  <li><b>Betting Blocker</b>, if you turn it on: your phone asks our server to look up website names. We
      block betting sites and pass every other lookup to Cloudflare's public resolver. We never log or store
      which sites you look up; we only note when your blocker was last used, so a support partner can see it's on.</li>
  <li><b>Support partners</b>, if you invite one: the names you enter, the email your partner chooses to
      give for alerts, and your app's check-ins (which protections are on, your streak, and when you last opened
      Redirect). Partners never see amounts, balances, your bank, or your other apps.</li>
  <li><b>Messages you send us</b> from Contact us, with the reply email you choose to give and your app
      version, so we can help.</li>
</ul>
<p>If you set up a vault or link a bank, also:</p>
<ul>
  <li><b>Bank information from Plaid.</b> When you link a bank through Plaid, we receive your accounts' names,
      last four digits, balances and transactions. We use them to show your vault balance, notice when money
      reaches your vault, and spot gambling payments, so we can count your bet-free days and, if you have a
      support partner, tell them a betting payment appeared (never the amount). We never see or store your bank password.
      Plaid's own privacy policy is at <a href="https://plaid.com/legal">plaid.com/legal</a>.</li>
  <li><b>Your saves and transfers.</b> The amounts you chose to save and the status of any transfer.</li>
  <li><b>Your legal name</b>, only if you turn on automatic saving or "Move it now": banks require the account
      holder's name for transfers.</li>
  <li><b>A notification token</b>, if you allow notifications, so we can tell you when money reaches your vault.</li>
</ul>
<p>Bank access tokens are encrypted. Data is stored with our hosting provider in the United States.</p>

<h2>Moving money</h2>
<p>Redirect never holds your money. If you turn on automatic saving or use "Move it now", our payments provider,
Plaid, moves the amount you chose from your checking account to your own savings account, with your
authorization. You can turn automatic saving off at any time in the app.</p>

<h2>Who we share data with</h2>
<p>Only the services that run Redirect: Plaid (bank linking and transfers), our hosting provider, Apple
(Sign in with Apple and notifications), and our email provider (sign-in codes). We don't sell or rent your data, and we don't share it with gambling companies, advertisers
or data brokers. We may disclose information if the law requires it.</p>

<h2>Deleting your data</h2>
<p>In the app, open <b>Settings → Delete my data</b>. That deletes your account, sign-in details, progress
and saves from our server,
removes our access to your banks, and clears the app's data on your phone. Deleting the app also removes
everything stored on your phone. Your money stays in your own bank accounts.</p>

<h2>Children</h2>
<p>Redirect is for adults 18 and over and isn't directed at children.</p>

<h2>Changes and contact</h2>
<p>If we change this policy, we'll update the date above and tell you in the app about important changes.
Questions? {{CONTACT}}.</p>

<p class="muted">If you're struggling right now, the National Problem Gambling Helpline is free and open 24/7:
<a href="tel:18005224700">1-800-522-4700</a>.</p>
</main></body></html>`;
