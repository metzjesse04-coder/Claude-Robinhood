import type { Config } from '../config.js';
import type { DB } from '../db.js';

/** A bank transaction in our own shape, independent of Plaid's SDK types. */
export interface NormalizedTransaction {
  transactionId: string;
  accountId: string;
  /** Positive = money leaving the account (Plaid's convention). */
  amountCents: number;
  date: string;
  name: string;
  merchantName: string | null;
  pending: boolean;
  category: string | null;
  mcc: string | null;
}

/** A bank account on a linked connection, with Plaid's last-known balances. */
export interface BankAccount {
  accountId: string;
  name: string;
  officialName: string | null;
  mask: string | null;
  type: string;
  subtype: string | null;
  currentCents: number | null;
  availableCents: number | null;
}

export interface SyncPage {
  added: NormalizedTransaction[];
  modified: NormalizedTransaction[];
  removed: string[];
  nextCursor: string;
  hasMore: boolean;
}

/** Bank data (Plaid in production). */
export interface BankDataProvider {
  /** `forTransfers`: the account will be used for automatic saving (checking or vault). */
  createLinkToken(userId: string, options?: { forTransfers?: boolean }): Promise<string>;
  exchangePublicToken(publicToken: string): Promise<{ accessToken: string; itemId: string }>;
  syncTransactions(accessToken: string, cursor: string | null): Promise<SyncPage>;
  /** Every account on the connection, with cached balances (no extra Plaid fee). */
  getAccounts(accessToken: string): Promise<BankAccount[]>;
  /** Available balance of one account, or null if the bank doesn't report it. */
  getAvailableBalanceCents(accessToken: string, accountId: string): Promise<number | null>;
  /** Revokes our access to the bank connection (on account deletion). */
  removeItem(accessToken: string): Promise<void>;
}

export interface TransferRequest {
  userId: string;
  amountCents: number;
  idempotencyKey: string;
  /** The checking account to pull from or pay out to, when known. */
  accountId?: string | null;
}

export interface TransferResult {
  externalId: string;
  status: 'completed' | 'pending' | 'failed';
}

/** Moves money between the user's checking account and their emergency fund. */
export interface TransferProvider {
  deposit(request: TransferRequest): Promise<TransferResult>;
  withdraw(request: TransferRequest): Promise<TransferResult>;
}

export type MoveStatus = 'pending' | 'done' | 'failed';

/**
 * Moves money between two of the same user's own bank accounts, in two legs:
 * a debit from checking and a credit to the vault. Redirect never holds it.
 */
export interface MoneyMover {
  /** Starts the debit from checking. `declined` explains a refusal (e.g. not enough money). */
  startDebit(req: MoveRequest): Promise<{ id: string; declined?: string }>;
  /** Starts the credit into the vault (once the debit has cleared). */
  startCredit(req: MoveRequest): Promise<{ id: string; declined?: string }>;
  /** Where a debit or credit stands; `reason` explains a failure. */
  status(id: string, leg: 'debit' | 'credit'): Promise<{ status: MoveStatus; reason?: string }>;
  /** Test systems only: makes a transfer clear at once. Absent in production. */
  simulateClear?(id: string, leg: 'debit' | 'credit'): Promise<void>;
}

export interface MoveRequest {
  accessToken: string;
  accountId: string;
  amountCents: number;
  legalName: string;
  idempotencyKey: string;
}

/** Checks a Sign in with Apple identity token. Throws if it isn't valid. */
export interface AppleTokenVerifier {
  verify(identityToken: string): Promise<{ subject: string; email: string | null; nonce: string | null }>;
}

/** Sends email (sign-in codes). */
export interface EmailSender {
  send(to: string, subject: string, text: string): Promise<void>;
}

export interface PushSender {
  send(apnsToken: string, message: { title: string; body: string }): Promise<void>;
}

/** Checks that a webhook really came from Plaid. */
export interface WebhookVerifier {
  verify(rawBody: string, verificationHeader: string | undefined): Promise<boolean>;
}

export interface Logger {
  info(obj: object, msg?: string): void;
  warn(obj: object, msg?: string): void;
  error(obj: object, msg?: string): void;
}

export interface AppContext {
  db: DB;
  config: Config;
  bank: BankDataProvider;
  transfers: TransferProvider;
  /** Automatic saving (weekly sweep). Null when TRANSFER_PROVIDER is none. */
  mover: MoneyMover | null;
  push: PushSender;
  apple: AppleTokenVerifier;
  /** Null when email isn't configured: email sign-in is then hidden. */
  email: EmailSender | null;
  webhookVerifier: WebhookVerifier;
  /** Betting Blocker upstream resolver; tests replace it. Defaults to DNS_UPSTREAM_URL. */
  dnsUpstream?: (query: Buffer) => Promise<Buffer>;
  now: () => Date;
  log: Logger;
}
