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

export interface SyncPage {
  added: NormalizedTransaction[];
  modified: NormalizedTransaction[];
  removed: string[];
  nextCursor: string;
  hasMore: boolean;
}

/** Bank data (Plaid in production). */
export interface BankDataProvider {
  createLinkToken(userId: string): Promise<string>;
  exchangePublicToken(publicToken: string): Promise<{ accessToken: string; itemId: string }>;
  syncTransactions(accessToken: string, cursor: string | null): Promise<SyncPage>;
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
  push: PushSender;
  webhookVerifier: WebhookVerifier;
  now: () => Date;
  log: Logger;
}
