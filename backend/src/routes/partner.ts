import type { FastifyInstance, FastifyReply } from 'fastify';
import { z } from 'zod';
import { bankWatchSummary } from '../services/bankwatch.js';
import {
  acceptInvite,
  findPartnerByToken,
  partnerView,
  setPartnerEmail,
  STEP_NAMES,
  type PartnerRow,
  type ProtectionStep,
} from '../services/partners.js';
import type { AppContext } from '../services/providers.js';

const ENTITIES: Record<string, string> = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ENTITIES[c] ?? c);

function ago(iso: string | null, now: Date): string {
  if (!iso) return 'not yet';
  const mins = Math.round((now.getTime() - new Date(iso).getTime()) / 60_000);
  if (mins < 2) return 'just now';
  if (mins < 60) return `${mins} minutes ago`;
  const hours = Math.round(mins / 60);
  if (hours < 24) return `${hours} hour${hours === 1 ? '' : 's'} ago`;
  const days = Math.round(hours / 24);
  return `${days} day${days === 1 ? '' : 's'} ago`;
}

const STYLE = `
body{font:17px/1.45 -apple-system,system-ui,sans-serif;margin:0;background:#f6f7f4;color:#14201a}
main{max-width:560px;margin:0 auto;padding:28px 18px 48px}
h1{font-size:30px;line-height:1.15;margin:8px 0 10px}h2{font-size:18px;margin:28px 0 10px}
.muted{color:#5b6660}.card{background:#fff;border:1px solid #e1e6e2;border-radius:18px;padding:16px;margin:12px 0}
.hero{background:#14201a;color:#fff;border-radius:22px;padding:20px}.hero b{font-size:40px;display:block}
.hero span{color:#b9c7c0}.row{display:flex;gap:10px;align-items:flex-start;padding:6px 0}
.ok{color:#0f6e5a}.off{color:#b45309}.dot{width:22px;flex:none;text-align:center}
input{font:inherit;width:100%;box-sizing:border-box;padding:12px;border:1px solid #e1e6e2;border-radius:12px}
button{font:inherit;font-weight:600;background:#0f6e5a;color:#fff;border:0;border-radius:14px;padding:14px;width:100%;margin-top:10px}
.event{border-top:1px solid #eef1ee;padding:10px 0}.event:first-child{border-top:0}
a{color:#0f6e5a}`;

const page = (title: string, body: string) => `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex">
<meta name="referrer" content="no-referrer"><title>${esc(title)}</title><style>${STYLE}</style></head>
<body><main>${body}</main></body></html>`;

const emailSchema = z.union([z.literal('').transform(() => null), z.email().max(254)]);

/**
 * The page a support partner opens from the private link the user sent them.
 * First visit: what this is, and "I'll be their partner". After that: status.
 */
export async function partnerRoutes(app: FastifyInstance, ctx: AppContext) {
  app.addContentTypeParser('application/x-www-form-urlencoded', { parseAs: 'string' }, (_req, body, done) => {
    done(null, Object.fromEntries(new URLSearchParams(typeof body === 'string' ? body : body.toString('utf8'))));
  });

  const notFound = (reply: FastifyReply) =>
    reply
      .code(404)
      .type('text/html')
      .send(
        page(
          'Link not found',
          '<h1>This link isn’t active</h1><p class="muted">It may have been removed. Ask for a new invite from the Redirect app.</p>',
        ),
      );

  const find = (token: string) => (token.length >= 20 && token.length <= 64 ? findPartnerByToken(ctx, token) : undefined);

  app.get<{ Params: { token: string } }>('/p/:token', { logLevel: 'warn' }, async (request, reply) => {
    const partner = find(request.params.token);
    if (!partner) return notFound(reply);
    reply.header('cache-control', 'no-store').type('text/html');
    return reply.send(partner.accepted_at ? dashboard(partner, request.params.token) : invite(partner, request.params.token));
  });

  app.post<{ Params: { token: string } }>('/p/:token/accept', { logLevel: 'warn' }, async (request, reply) => {
    const partner = find(request.params.token);
    if (!partner) return notFound(reply);
    const email = emailSchema.safeParse(String((request.body as Record<string, unknown> | undefined)?.email ?? '').trim());
    acceptInvite(ctx, partner, email.success ? email.data : null);
    return reply.redirect(`/p/${request.params.token}`, 303);
  });

  app.post<{ Params: { token: string } }>('/p/:token/email', { logLevel: 'warn' }, async (request, reply) => {
    const partner = find(request.params.token);
    if (!partner) return notFound(reply);
    const email = emailSchema.safeParse(String((request.body as Record<string, unknown> | undefined)?.email ?? '').trim());
    if (email.success) setPartnerEmail(ctx, partner, email.data);
    return reply.redirect(`/p/${request.params.token}`, 303);
  });

  function invite(p: PartnerRow, token: string) {
    const name = esc(p.user_name);
    return page(
      `${p.user_name} asked you to be their support partner`,
      `<p class="muted">Redirect · Quit gambling</p>
<h1>Hi ${esc(p.partner_name)}, ${name} asked you to be their support partner</h1>
<p>${name} is using Redirect to stop gambling. They trust you to keep an eye out, so they're not doing this alone.</p>
<div class="card">
<div class="row"><div class="dot">✓</div><div>You'll see whether ${name}'s protection is on: betting app blocks and the Betting Blocker.</div></div>
<div class="row"><div class="dot">✓</div><div>You'll hear if protection is turned off, if Redirect goes quiet for 3 days, or if a payment to a betting site shows up at their bank.</div></div>
<div class="row"><div class="dot">✕</div><div>You won't see amounts, balances, their bank, or anything else on their phone.</div></div>
</div>
<form method="post" action="/p/${esc(token)}/accept">
<p><b>Email alerts</b> <span class="muted">(optional)</span><br>
<input type="email" name="email" placeholder="you@example.com" autocomplete="email"></p>
<button>I'll be ${name}'s partner</button>
</form>
<p class="muted">Keep this link private: anyone with it can see this page. ${name} can remove you at any time.</p>`,
    );
  }

  function dashboard(p: PartnerRow, token: string) {
    const v = partnerView(ctx, p);
    const now = ctx.now();
    const name = esc(v.userName);
    const bank = bankWatchSummary(ctx, p.user_id);
    const quiet = v.lastSeenAt && now.getTime() - new Date(v.lastSeenAt).getTime() > 72 * 3_600_000;
    const blockerRecent = v.blockerSeenAt && now.getTime() - new Date(v.blockerSeenAt).getTime() < 24 * 3_600_000;

    const steps = (Object.keys(STEP_NAMES) as ProtectionStep[])
      .map((s) => {
        let on = v.protection?.[s];
        // The blocker reports itself: if lookups arrived today, it's on, whatever the app last said.
        if (s === 'blocker' && blockerRecent) on = true;
        const label = STEP_NAMES[s].charAt(0).toUpperCase() + STEP_NAMES[s].slice(1);
        if (on === undefined) return `<div class="row"><div class="dot muted">–</div><div>${label}: <span class="muted">not set up</span></div></div>`;
        return `<div class="row"><div class="dot ${on ? 'ok' : 'off'}">${on ? '✓' : '!'}</div><div>${label}: <b class="${on ? 'ok' : 'off'}">${on ? 'on' : 'off'}</b></div></div>`;
      })
      .join('');

    const streak = bank.watching
      ? `<b>${bank.betFreeDays} day${bank.betFreeDays === 1 ? '' : 's'}</b><span>without a betting payment, checked against ${name}'s bank</span>`
      : v.streakDays !== null
        ? `<b>${v.streakDays} day${v.streakDays === 1 ? '' : 's'}</b><span>bet-free, as ${name} reports it</span>`
        : `<b>Getting started</b><span>${name} is setting up Redirect</span>`;

    const events = v.events.length
      ? v.events
          .map(
            (e) =>
              `<div class="event">${esc(e.text)}<br><span class="muted">${esc(ago(e.created_at, now))}</span></div>`,
          )
          .join('')
      : '<p class="muted">Nothing yet. You\'ll see updates here.</p>';

    return page(
      `${v.userName}'s progress`,
      `<p class="muted">Redirect · Support partner</p>
<h1>${name}'s progress</h1>
<div class="hero">${streak}</div>
<h2>Protection</h2>
<div class="card">${steps}
<p class="muted" style="margin:8px 0 0">Last check-in: <b class="${quiet ? 'off' : ''}">${esc(ago(v.lastSeenAt, now))}</b>${
        quiet ? `. Redirect hasn't been opened in a while; it may have been deleted.` : ''
      }</p></div>
<h2>Updates</h2>
<div class="card">${events}</div>
<h2>How to help</h2>
<div class="card">
<p>Be calm and kind. Shame makes people hide gambling; support helps them stop. If you see an alert, try: "Hey, I got an alert from Redirect. How are you doing?"</p>
<p>Slips are common. What matters is getting back on track, not a perfect record.</p>
<p>Ask ${name} if they'd like you to hold their Screen Time passcode, so blocks can't be removed on a bad night.</p>
<p>Support for you too: <a href="https://www.gam-anon.org">Gam-Anon</a> (for family and friends) · National Problem Gambling Helpline <a href="tel:18005224700">1-800-522-4700</a>, 24/7.</p>
</div>
<h2>Email alerts</h2>
<form class="card" method="post" action="/p/${esc(token)}/email">
<input type="email" name="email" placeholder="you@example.com" value="${esc(p.partner_email ?? '')}">
<button>Save</button>
<p class="muted">${ctx.email ? 'Leave empty to stop emails.' : 'Email alerts will start once Redirect turns on email. Updates always appear on this page.'}</p>
</form>
<p class="muted">Bookmark this page. Keep the link private.</p>`,
    );
  }
}
