import { newId } from '../crypto.js';
import type {
  BankDataProvider,
  Logger,
  MoneyMover,
  MoveRequest,
  MoveStatus,
  PushSender,
  TransferProvider,
  TransferRequest,
  TransferResult,
} from './providers.js';

/**
 * Pretends every transfer succeeds immediately. Used until a bank partner
 * (e.g. Plaid Transfer, Dwolla, or a banking-as-a-service provider) is set up.
 */
export class MockTransferProvider implements TransferProvider {
  async deposit(request: TransferRequest): Promise<TransferResult> {
    if (request.amountCents <= 0) return { externalId: '', status: 'failed' };
    return { externalId: newId('mock_dep'), status: 'completed' };
  }

  async withdraw(request: TransferRequest): Promise<TransferResult> {
    if (request.amountCents <= 0) return { externalId: '', status: 'failed' };
    return { externalId: newId('mock_wd'), status: 'completed' };
  }
}

/**
 * Linked-savings mode: Redirect never moves money. A redirect is recorded as
 * "pending" until the user's own transfer lands in their vault account, which
 * the sync matches up (see vault.ts). Withdrawals happen at their bank.
 */
export class NoMoneyMovementProvider implements TransferProvider {
  async deposit(request: TransferRequest): Promise<TransferResult> {
    if (request.amountCents <= 0) return { externalId: '', status: 'failed' };
    return { externalId: '', status: 'pending' };
  }

  async withdraw(): Promise<TransferResult> {
    throw new Error('Withdrawals happen at the user’s bank in linked-savings mode.');
  }
}

/** For tests: transfers whose outcome the test controls. */
export class FakeMoneyMover implements MoneyMover {
  started: Array<MoveRequest & { leg: 'debit' | 'credit'; id: string }> = [];
  statuses = new Map<string, MoveStatus>();
  declineNext: string | null = null;
  readonly simulateClear?: (id: string) => Promise<void>;

  constructor(options: { testSystem?: boolean } = {}) {
    if (options.testSystem) this.simulateClear = async (id) => void this.statuses.set(id, 'done');
  }

  async startDebit(req: MoveRequest) {
    return this.start(req, 'debit');
  }
  async startCredit(req: MoveRequest) {
    return this.start(req, 'credit');
  }
  private start(req: MoveRequest, leg: 'debit' | 'credit') {
    if (this.declineNext) {
      const declined = this.declineNext;
      this.declineNext = null;
      return { id: '', declined };
    }
    const id = newId(`fake_${leg}`);
    this.started.push({ ...req, leg, id });
    this.statuses.set(id, 'pending');
    return { id };
  }
  async status(id: string) {
    return { status: this.statuses.get(id) ?? ('pending' as MoveStatus) };
  }
  /** Sets the status of the most recent transfer of one kind. */
  settle(leg: 'debit' | 'credit', status: MoveStatus = 'done') {
    const last = [...this.started].reverse().find((s) => s.leg === leg);
    if (!last) throw new Error(`no ${leg} started`);
    this.statuses.set(last.id, status);
  }
}

/** Logs push notifications instead of sending them. Replace with an APNs client. */
export class LogPushSender implements PushSender {
  constructor(private readonly log: Logger) {}

  async send(apnsToken: string, message: { title: string; body: string }): Promise<void> {
    this.log.info({ apnsToken: `${apnsToken.slice(0, 6)}…`, ...message }, 'push notification (not sent: mock)');
  }
}

/** Used when Plaid keys aren't set: every call fails with a clear message. */
export class UnconfiguredBankProvider implements BankDataProvider {
  private fail(): never {
    throw Object.assign(new Error('Bank linking is not configured. Set PLAID_CLIENT_ID and PLAID_SECRET.'), {
      statusCode: 503,
    });
  }
  async createLinkToken(): Promise<string> {
    this.fail();
  }
  async exchangePublicToken(): Promise<{ accessToken: string; itemId: string }> {
    this.fail();
  }
  async syncTransactions(): Promise<never> {
    this.fail();
  }
  async getAccounts(): Promise<never> {
    this.fail();
  }
  async getAvailableBalanceCents(): Promise<number | null> {
    this.fail();
  }
  async removeItem(): Promise<void> {
    this.fail();
  }
}
