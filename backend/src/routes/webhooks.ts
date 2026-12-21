import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { AppContext } from '../services/providers.js';
import { findItemByPlaidId, syncItem } from '../services/sync.js';

const plaidWebhook = z.object({
  webhook_type: z.string(),
  webhook_code: z.string(),
  item_id: z.string().optional(),
});

export async function webhookRoutes(app: FastifyInstance, ctx: AppContext) {
  app.post('/webhooks/plaid', async (request, reply) => {
    const header = request.headers['plaid-verification'];
    const verified = await ctx.webhookVerifier.verify(
      request.rawBody ?? '',
      Array.isArray(header) ? header[0] : header,
    );
    if (!verified) return reply.code(401).send({ error: 'invalid_signature' });

    const body = plaidWebhook.parse(request.body);
    const item = body.item_id ? findItemByPlaidId(ctx, body.item_id) : undefined;

    if (body.webhook_type === 'TRANSACTIONS' && body.webhook_code === 'SYNC_UPDATES_AVAILABLE' && item) {
      // TODO: move to a job queue once there are many users; Plaid expects a quick reply.
      try {
        const result = await syncItem(ctx, item.id);
        ctx.log.info({ itemId: item.id, ...result }, 'transactions synced');
      } catch (err) {
        ctx.log.error({ err, itemId: item.id }, 'transaction sync failed');
      }
    } else if (body.webhook_type === 'ITEM') {
      // e.g. ERROR / PENDING_EXPIRATION: the user needs to reconnect their bank.
      // TODO: push a "reconnect your bank" notification.
      ctx.log.warn({ code: body.webhook_code, itemId: item?.id }, 'item webhook');
    }

    return { received: true };
  });
}
