import type { FastifyInstance, FastifyReply } from 'fastify';
import { isBlockedDomain } from '../detection/blocklist.js';
import type { AppContext } from '../services/providers.js';

/**
 * The Betting Blocker: a DNS-over-HTTPS resolver (RFC 8484) the phone uses for
 * every lookup once the user turns it on in iOS Settings. Betting domains get
 * "no such domain", so betting apps and sites can't reach their servers. Every
 * other lookup is passed to an upstream resolver unchanged.
 *
 * Privacy: lookups are never logged or stored. The only thing kept is when each
 * user's blocker was last used (at most every 10 minutes), so a support partner
 * can see it's on.
 *
 * Reliability: if anything goes wrong, answer rather than hang; an unknown key
 * (e.g. a deleted account) still gets service, so a phone never loses internet
 * because of Redirect.
 */

const CACHE_TTL_MS = 30_000;
const CACHE_MAX = 5_000;
const SEEN_EVERY_MS = 10 * 60_000;

interface Question {
  name: string;
  /** Header + question section, for building replies. */
  end: number;
}

/** Reads the first question's name. Null if the message isn't a usable query. */
export function parseQuestion(msg: Buffer): Question | null {
  if (msg.length < 12 || msg.readUInt16BE(4) < 1) return null;
  const labels: string[] = [];
  let i = 12;
  for (;;) {
    if (i >= msg.length) return null;
    const len = msg[i]!;
    if (len === 0) {
      i += 1;
      break;
    }
    if (len > 63 || i + 1 + len > msg.length) return null; // no compression in questions
    labels.push(msg.subarray(i + 1, i + 1 + len).toString('latin1'));
    i += 1 + len;
  }
  if (i + 4 > msg.length) return null;
  return { name: labels.join('.').toLowerCase(), end: i + 4 };
}

/** A reply with just the question and the given response code (3 = no such domain, 2 = server failure). */
export function replyWithCode(query: Buffer, q: Question, rcode: number): Buffer {
  const out = Buffer.from(query.subarray(0, q.end));
  const flags = query.readUInt16BE(2);
  // QR=1, keep opcode and RD, RA=1, set RCODE.
  out.writeUInt16BE(0x8000 | (flags & 0x7900) | 0x0080 | (rcode & 0xf), 2);
  out.writeUInt16BE(1, 4); // one question
  out.writeUInt16BE(0, 6);
  out.writeUInt16BE(0, 8);
  out.writeUInt16BE(0, 10);
  return out;
}

export async function dnsRoutes(app: FastifyInstance, ctx: AppContext) {
  const cache = new Map<string, { reply: Buffer; expires: number }>();
  const seenAt = new Map<string, number>();
  const upstream =
    ctx.dnsUpstream ??
    (async (query: Buffer) => {
      const res = await fetch(ctx.config.DNS_UPSTREAM_URL, {
        method: 'POST',
        headers: { 'content-type': 'application/dns-message', accept: 'application/dns-message' },
        body: new Uint8Array(query),
        signal: AbortSignal.timeout(4_000),
      });
      if (!res.ok) throw new Error(`upstream ${res.status}`);
      return Buffer.from(await res.arrayBuffer());
    });

  app.addContentTypeParser('application/dns-message', { parseAs: 'buffer' }, (_req, body, done) => done(null, body));

  const noteUse = (key: string | undefined) => {
    if (!key) return;
    const now = ctx.now().getTime();
    if ((seenAt.get(key) ?? 0) > now - SEEN_EVERY_MS) return;
    seenAt.set(key, now);
    try {
      ctx.db.prepare('UPDATE users SET dns_seen_at = ? WHERE dns_key = ?').run(ctx.now().toISOString(), key);
    } catch {
      // Never let bookkeeping break someone's internet.
    }
  };

  const answer = async (query: Buffer | undefined, key: string | undefined, reply: FastifyReply) => {
    reply.header('content-type', 'application/dns-message').header('cache-control', 'no-store');
    if (!query) return reply.code(400).send();
    const q = parseQuestion(query);
    if (!q) return reply.code(400).send();
    noteUse(key);
    if (isBlockedDomain(q.name)) return reply.send(replyWithCode(query, q, 3));

    // Cache by everything but the 2-byte ID, then put this query's ID back on.
    const cacheKey = query.subarray(2).toString('base64');
    const hit = cache.get(cacheKey);
    const now = Date.now();
    let body: Buffer;
    if (hit && hit.expires > now) {
      body = Buffer.from(hit.reply);
    } else {
      try {
        body = await upstream(query);
      } catch {
        return reply.send(replyWithCode(query, q, 2));
      }
      if (cache.size >= CACHE_MAX) cache.delete(cache.keys().next().value!);
      cache.set(cacheKey, { reply: Buffer.from(body), expires: now + CACHE_TTL_MS });
    }
    if (body.length >= 2) query.copy(body, 0, 0, 2);
    return reply.send(body);
  };

  // logLevel silent: lookups must never end up in logs.
  for (const path of ['/dns-query', '/dns-query/:key']) {
    app.post<{ Params: { key?: string } }>(path, { logLevel: 'silent' }, async (request, reply) =>
      answer(Buffer.isBuffer(request.body) ? request.body : undefined, request.params.key, reply),
    );
    app.get<{ Params: { key?: string }; Querystring: { dns?: string } }>(
      path,
      { logLevel: 'silent' },
      async (request, reply) =>
        answer(request.query.dns ? Buffer.from(request.query.dns, 'base64url') : undefined, request.params.key, reply),
    );
  }
}
