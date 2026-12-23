import { timingSafeEqual } from 'node:crypto';
import type { FastifyInstance, FastifyReply, FastifyRequest } from 'fastify';
import type { AppContext } from '../services/providers.js';
import { adminStats, listSupportMessages, markHandled } from '../services/support.js';

const ENTITIES: Record<string, string> = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ENTITIES[c] ?? c);
const dollars = (cents: number) => `$${(cents / 100).toLocaleString('en-US', { maximumFractionDigits: 0 })}`;

/**
 * A small password-protected page for running Redirect: how many people use it,
 * transfers that need a look, and messages from the app's "Contact us" form.
 * Off unless ADMIN_PASSWORD is set. The browser asks for the password (any username).
 */
export async function adminRoutes(app: FastifyInstance, ctx: AppContext) {
  const password = ctx.config.ADMIN_PASSWORD;
  if (!password) return;

  app.addHook('onRequest', async (request: FastifyRequest, reply: FastifyReply) => {
    const header = request.headers.authorization ?? '';
    const given = header.startsWith('Basic ')
      ? Buffer.from(header.slice(6), 'base64').toString('utf8').split(':').slice(1).join(':')
      : '';
    const a = Buffer.from(given);
    const b = Buffer.from(password);
    if (a.length !== b.length || !timingSafeEqual(a, b)) {
      return reply.header('WWW-Authenticate', 'Basic realm="Redirect admin"').code(401).send('Password needed');
    }
  });

  app.get('/admin', async (_request, reply) => {
    const s = adminStats(ctx);
    const messages = listSupportMessages(ctx);
    const tile = (label: string, value: string | number, warn = false) =>
      `<div class="tile${warn ? ' warn' : ''}"><b>${value}</b><span>${label}</span></div>`;
    const rows = messages
      .map((m) => {
        const when = new Date(m.created_at).toLocaleString('en-US', { timeZone: 'America/New_York' });
        const reply = m.reply_email
          ? `<a href="mailto:${esc(m.reply_email)}">${esc(m.reply_email)}</a>`
          : 'no reply email';
        const action = m.handled_at
          ? '<em>Handled</em>'
          : `<form method="post" action="/admin/messages/${esc(m.id)}/handled"><button>Mark handled</button></form>`;
        return `<div class="msg${m.handled_at ? ' done' : ''}">
  <div class="meta">${esc(when)} ET · app ${esc(m.app_version ?? '?')} · ${reply}</div>
  <p>${esc(m.message).replace(/\n/g, '<br>')}</p>
  ${action}
</div>`;
      })
      .join('\n');
    return reply.type('text/html').send(`<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Redirect admin</title>
<style>
body{font:16px -apple-system,system-ui,sans-serif;margin:0;background:#f6f7f4;color:#14201a}
main{max-width:760px;margin:0 auto;padding:24px 16px}
h1{font-size:28px;margin:0 0 16px}h2{font-size:18px;margin:28px 0 10px}
.tiles{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:10px}
.tile{background:#fff;border:1px solid #e1e6e2;border-radius:14px;padding:14px}
.tile b{display:block;font-size:24px}.tile span{color:#5b6660;font-size:13px}
.tile.warn{border-color:#d97706;background:#fff7ed}
.msg{background:#fff;border:1px solid #e1e6e2;border-radius:14px;padding:14px;margin-bottom:10px}
.msg.done{opacity:.55}.meta{color:#5b6660;font-size:13px}
button{background:#0f6e5a;color:#fff;border:0;border-radius:10px;padding:8px 14px;font-weight:600}
</style></head><body><main>
<h1>Redirect</h1>
<div class="tiles">
${tile('people using Redirect', s.users)}
${tile('new this week', s.newThisWeek)}
${tile('with an account', s.signedIn)}
${tile('with a vault', s.withVault)}
${tile('automatic saving on', s.autosaveOn)}
${tile('saves this week', s.savesThisWeek)}
${tile('saved this week', dollars(s.savedCentsThisWeek))}
${tile('saved all time', dollars(s.savedCentsAllTime))}
${tile('transfers needing a look', s.transfersNeedingAttention, s.transfersNeedingAttention > 0)}
${tile('open messages', s.openMessages, s.openMessages > 0)}
</div>
<h2>Messages from the app</h2>
${rows || '<p>No messages yet.</p>'}
</main></body></html>`);
  });

  app.post<{ Params: { id: string } }>('/admin/messages/:id/handled', async (request, reply) => {
    markHandled(ctx, request.params.id);
    return reply.redirect('/admin', 303);
  });
}
