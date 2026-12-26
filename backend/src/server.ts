import Fastify, { type FastifyError, type FastifyInstance } from 'fastify';
import { z } from 'zod';
import { LedgerError } from './services/ledger.js';
import type { AppContext } from './services/providers.js';
import { adminRoutes } from './routes/admin.js';
import { dnsRoutes } from './routes/dns.js';
import { partnerRoutes } from './routes/partner.js';
import { apiRoutes } from './routes/api.js';
import { privacyRoutes } from './routes/privacy.js';
import { webhookRoutes } from './routes/webhooks.js';

declare module 'fastify' {
  interface FastifyRequest {
    userId: string;
    /** Exact request body, needed to verify Plaid webhook signatures. */
    rawBody?: string;
  }
}

export type AppDeps = Omit<AppContext, 'log'>;

export async function buildApp(
  deps: AppDeps,
  options: { logger?: boolean } = {},
): Promise<{ app: FastifyInstance; ctx: AppContext }> {
  const app = Fastify({
    logger: options.logger ?? true,
    bodyLimit: 1_000_000,
  });
  const ctx: AppContext = { ...deps, log: app.log };

  app.decorateRequest('userId', '');
  app.decorateRequest('rawBody', undefined);

  // Keep the raw JSON body alongside the parsed one.
  app.addContentTypeParser('application/json', { parseAs: 'string' }, (request, body, done) => {
    const text = typeof body === 'string' ? body : body.toString('utf8');
    request.rawBody = text;
    if (text.length === 0) return done(null, {});
    try {
      done(null, JSON.parse(text));
    } catch {
      done(Object.assign(new Error('Invalid JSON body'), { statusCode: 400 }), undefined);
    }
  });

  app.setErrorHandler((error: FastifyError | Error, request, reply) => {
    if (error instanceof z.ZodError) {
      return reply.code(400).send({ error: 'invalid_request', issues: error.issues });
    }
    if (error instanceof LedgerError) {
      return reply.code(error.statusCode).send({ error: 'rejected', message: error.message });
    }
    const statusCode = (error as FastifyError).statusCode;
    if (statusCode && statusCode < 500) {
      return reply.code(statusCode).send({ error: 'bad_request', message: error.message });
    }
    request.log.error({ err: error }, 'unhandled error');
    return reply.code(statusCode ?? 500).send({ error: 'server_error', message: statusCode === 503 ? error.message : 'Something went wrong.' });
  });

  await app.register(async (scope) => apiRoutes(scope, ctx));
  await app.register(async (scope) => webhookRoutes(scope, ctx));
  await app.register(async (scope) => privacyRoutes(scope, ctx));
  await app.register(async (scope) => adminRoutes(scope, ctx));
  await app.register(async (scope) => dnsRoutes(scope, ctx));
  await app.register(async (scope) => partnerRoutes(scope, ctx));
  return { app, ctx };
}
