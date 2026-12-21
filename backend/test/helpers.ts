import type { FastifyInstance } from 'fastify';
import { loadConfig } from '../src/config.js';
import { openDb } from '../src/db.js';
import { buildApp } from '../src/server.js';
import { MockTransferProvider } from '../src/services/mocks.js';
import type {
  AppContext,
  BankDataProvider,
  NormalizedTransaction,
  PushSender,
  SyncPage,
} from '../src/services/providers.js';

export class FakeBank implements BankDataProvider {
  pages: SyncPage[] = [];
  balanceCents: number | null = 500_000;
  removed: string[] = [];
  syncCalls: Array<string | null> = [];

  async createLinkToken(userId: string) {
    return `link-sandbox-${userId}`;
  }
  async exchangePublicToken(publicToken: string) {
    return { accessToken: `access-${publicToken}`, itemId: `plaid-item-${publicToken}` };
  }
  async syncTransactions(_accessToken: string, cursor: string | null) {
    this.syncCalls.push(cursor);
    return this.pages.shift() ?? { added: [], modified: [], removed: [], nextCursor: cursor ?? 'c0', hasMore: false };
  }
  async getAvailableBalanceCents() {
    return this.balanceCents;
  }
  async removeItem(accessToken: string) {
    this.removed.push(accessToken);
  }
}

export class FakePush implements PushSender {
  sent: Array<{ token: string; body: string }> = [];
  async send(token: string, message: { title: string; body: string }) {
    this.sent.push({ token, body: message.body });
  }
}

export function tx(overrides: Partial<NormalizedTransaction> = {}): NormalizedTransaction {
  return {
    transactionId: `tx_${Math.random().toString(36).slice(2)}`,
    accountId: 'acc_checking',
    amountCents: 5_000,
    date: '2026-12-21',
    name: 'DraftKings',
    merchantName: 'DraftKings',
    pending: false,
    category: null,
    mcc: null,
    ...overrides,
  };
}

export interface TestApp {
  app: FastifyInstance;
  ctx: AppContext;
  bank: FakeBank;
  push: FakePush;
  clock: { now: Date };
  /** Creates a user and returns auth headers for it. */
  newUser(): Promise<{ userId: string; headers: Record<string, string> }>;
}

export async function makeTestApp(): Promise<TestApp> {
  const bank = new FakeBank();
  const push = new FakePush();
  const clock = { now: new Date('2026-12-21T12:00:00Z') };
  const config = loadConfig({ ENCRYPTION_KEY: 'ab'.repeat(32), DATABASE_PATH: ':memory:' });
  const { app, ctx } = await buildApp(
    {
      db: openDb(':memory:'),
      config,
      bank,
      transfers: new MockTransferProvider(),
      push,
      webhookVerifier: { verify: async (_body, header) => header === 'valid' },
      now: () => clock.now,
    },
    { logger: false },
  );

  return {
    app,
    ctx,
    bank,
    push,
    clock,
    async newUser() {
      const res = await app.inject({ method: 'POST', url: '/v1/users' });
      const { userId, token } = res.json();
      return { userId, headers: { authorization: `Bearer ${token}` } };
    },
  };
}
