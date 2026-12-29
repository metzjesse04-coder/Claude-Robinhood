import type { FastifyInstance } from 'fastify';
import { loadConfig } from '../src/config.js';
import { openDb } from '../src/db.js';
import { buildApp } from '../src/server.js';
import { FakeMoneyMover, MockTransferProvider, NoMoneyMovementProvider } from '../src/services/mocks.js';
import type {
  AppContext,
  AppleTokenVerifier,
  EmailSender,
  BankAccount,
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

  linkOptions: Array<{ forTransfers?: boolean } | undefined> = [];
  async createLinkToken(userId: string, options?: { forTransfers?: boolean }) {
    this.linkOptions.push(options);
    return `link-sandbox-${userId}`;
  }
  async exchangePublicToken(publicToken: string) {
    return { accessToken: `access-${publicToken}`, itemId: `plaid-item-${publicToken}` };
  }
  async syncTransactions(_accessToken: string, cursor: string | null) {
    this.syncCalls.push(cursor);
    return this.pages.shift() ?? { added: [], modified: [], removed: [], nextCursor: cursor ?? 'c0', hasMore: false };
  }
  accounts: BankAccount[] = [
    { accountId: 'acc_checking', name: 'Everyday Checking', officialName: null, mask: '0000', type: 'depository', subtype: 'checking', currentCents: 500_000, availableCents: 500_000 },
    { accountId: 'acc_savings', name: 'High-Yield Savings', officialName: null, mask: '1111', type: 'depository', subtype: 'savings', currentCents: 120_000, availableCents: 120_000 },
    { accountId: 'acc_card', name: 'Rewards Card', officialName: null, mask: '2222', type: 'credit', subtype: 'credit card', currentCents: 30_000, availableCents: null },
  ];
  async getAccounts() {
    return this.accounts.map((a) => ({ ...a }));
  }
  async getAvailableBalanceCents() {
    return this.balanceCents;
  }
  async removeItem(accessToken: string) {
    this.removed.push(accessToken);
  }
}

/** Sign in with Apple stand-in: the "token" is JSON with the claims. */
export const fakeApple: AppleTokenVerifier = {
  async verify(identityToken: string) {
    const claims = JSON.parse(identityToken) as { sub: string; email?: string; nonce?: string; bad?: boolean };
    if (claims.bad) throw new Error('bad token');
    return { subject: claims.sub, email: claims.email ?? null, nonce: claims.nonce ?? null };
  },
};

export class FakeEmail implements EmailSender {
  sent: Array<{ to: string; subject: string; text: string }> = [];
  async send(to: string, subject: string, text: string) {
    this.sent.push({ to, subject, text });
  }
  /** The six-digit code in the last email to this address. */
  lastCode(to: string): string {
    const mail = [...this.sent].reverse().find((m) => m.to === to);
    return mail?.subject.slice(0, 6) ?? '';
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
  mover: FakeMoneyMover;
  email: FakeEmail;
  /** Creates a user and returns auth headers for it. */
  newUser(): Promise<{ userId: string; headers: Record<string, string> }>;
}

export async function makeTestApp(options: { vaultMode?: 'linked_savings' | 'custodial'; autosave?: boolean; testSystem?: boolean; noEmail?: boolean; env?: Record<string, string>; dnsUpstream?: (q: Buffer) => Promise<Buffer> } = {}): Promise<TestApp> {
  const mover = new FakeMoneyMover({ testSystem: options.testSystem });
  const email = new FakeEmail();
  const bank = new FakeBank();
  const push = new FakePush();
  const clock = { now: new Date('2026-12-21T12:00:00Z') };
  const vaultMode = options.vaultMode ?? 'linked_savings';
  const config = loadConfig({
    ENCRYPTION_KEY: 'ab'.repeat(32),
    DATABASE_PATH: ':memory:',
    VAULT_MODE: vaultMode,
    // The older weekly schedule and $10 minimum keep these tests' dates simple.
    SWEEP_EVERY: 'week',
    ONE_TIME_MIN_CENTS: '1000',
    ...options.env,
  });
  const { app, ctx } = await buildApp(
    {
      db: openDb(':memory:'),
      config,
      bank,
      transfers: vaultMode === 'custodial' ? new MockTransferProvider() : new NoMoneyMovementProvider(),
      mover: options.autosave ? mover : null,
      push,
      webhookVerifier: { verify: async (_body, header) => header === 'valid' },
      apple: fakeApple,
      email: options.noEmail ? null : email,
      dnsUpstream: options.dnsUpstream,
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
    mover,
    email,
    async newUser() {
      const res = await app.inject({ method: 'POST', url: '/v1/users' });
      const { userId, token } = res.json();
      return { userId, headers: { authorization: `Bearer ${token}` } };
    },
  };
}
