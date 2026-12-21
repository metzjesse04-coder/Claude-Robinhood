import { timingSafeEqual } from 'node:crypto';
import { decodeProtectedHeader, importJWK, jwtVerify, type JWK } from 'jose';
import {
  Configuration,
  CountryCode,
  PlaidApi,
  PlaidEnvironments,
  Products,
  type Transaction,
} from 'plaid/legacy'; // plaid v53+ ships the long-standing API under /legacy
import type { Config } from '../config.js';
import { sha256Hex } from '../crypto.js';
import type { BankAccount, BankDataProvider, NormalizedTransaction, SyncPage, WebhookVerifier } from './providers.js';

export function createPlaidClient(config: Config): PlaidApi {
  return new PlaidApi(
    new Configuration({
      basePath: PlaidEnvironments[config.PLAID_ENV],
      baseOptions: {
        headers: {
          'PLAID-CLIENT-ID': config.PLAID_CLIENT_ID ?? '',
          'PLAID-SECRET': config.PLAID_SECRET ?? '',
        },
      },
    }),
  );
}

export function toCents(amount: number): number {
  return Math.round(amount * 100);
}

export function normalizePlaidTransaction(tx: Transaction): NormalizedTransaction {
  return {
    transactionId: tx.transaction_id,
    accountId: tx.account_id,
    amountCents: toCents(tx.amount),
    date: tx.date,
    name: tx.name ?? tx.merchant_name ?? '',
    merchantName: tx.merchant_name ?? null,
    pending: tx.pending,
    category: tx.personal_finance_category?.detailed ?? null,
    mcc: null, // Plaid doesn't return card MCCs for most institutions.
  };
}

export class PlaidBankProvider implements BankDataProvider {
  constructor(
    private readonly client: PlaidApi,
    private readonly webhookUrl: string | undefined,
  ) {}

  async createLinkToken(userId: string): Promise<string> {
    const response = await this.client.linkTokenCreate({
      user: { client_user_id: userId },
      client_name: 'Redirect',
      products: [Products.Transactions],
      country_codes: [CountryCode.Us],
      language: 'en',
      ...(this.webhookUrl ? { webhook: this.webhookUrl } : {}),
    });
    return response.data.link_token;
  }

  async exchangePublicToken(publicToken: string): Promise<{ accessToken: string; itemId: string }> {
    const response = await this.client.itemPublicTokenExchange({ public_token: publicToken });
    return { accessToken: response.data.access_token, itemId: response.data.item_id };
  }

  async syncTransactions(accessToken: string, cursor: string | null): Promise<SyncPage> {
    const response = await this.client.transactionsSync({
      access_token: accessToken,
      count: 500,
      ...(cursor ? { cursor } : {}),
    });
    const data = response.data;
    return {
      added: data.added.map(normalizePlaidTransaction),
      modified: data.modified.map(normalizePlaidTransaction),
      removed: data.removed.map((r) => r.transaction_id).filter((id): id is string => Boolean(id)),
      nextCursor: data.next_cursor,
      hasMore: data.has_more,
    };
  }

  async getAccounts(accessToken: string): Promise<BankAccount[]> {
    const response = await this.client.accountsGet({ access_token: accessToken });
    return response.data.accounts.map((a) => ({
      accountId: a.account_id,
      name: a.name,
      officialName: a.official_name ?? null,
      mask: a.mask ?? null,
      type: String(a.type),
      subtype: a.subtype == null ? null : String(a.subtype),
      currentCents: a.balances.current == null ? null : toCents(a.balances.current),
      availableCents: a.balances.available == null ? null : toCents(a.balances.available),
    }));
  }

  async getAvailableBalanceCents(accessToken: string, accountId: string): Promise<number | null> {
    const response = await this.client.accountsBalanceGet({
      access_token: accessToken,
      options: { account_ids: [accountId] },
    });
    const available = response.data.accounts[0]?.balances.available;
    return available == null ? null : toCents(available);
  }

  async removeItem(accessToken: string): Promise<void> {
    await this.client.itemRemove({ access_token: accessToken });
  }
}

/**
 * Verifies the Plaid-Verification header: an ES256 JWT, signed with a key
 * fetched from Plaid, whose request_body_sha256 claim matches the raw body.
 * https://plaid.com/docs/api/webhooks/webhook-verification/
 */
export class PlaidWebhookVerifier implements WebhookVerifier {
  private readonly keys = new Map<string, JWK>();

  constructor(private readonly client: PlaidApi) {}

  async verify(rawBody: string, verificationHeader: string | undefined): Promise<boolean> {
    if (!verificationHeader) return false;
    try {
      const header = decodeProtectedHeader(verificationHeader);
      if (header.alg !== 'ES256' || !header.kid) return false;

      const jwk = await this.getKey(header.kid);
      const key = await importJWK(jwk, 'ES256');
      const { payload } = await jwtVerify(verificationHeader, key, { maxTokenAge: '5 min' });

      const claimed = Buffer.from(String(payload.request_body_sha256 ?? ''), 'utf8');
      const actual = Buffer.from(sha256Hex(rawBody), 'utf8');
      return claimed.length === actual.length && timingSafeEqual(claimed, actual);
    } catch {
      return false;
    }
  }

  private async getKey(kid: string): Promise<JWK> {
    const cached = this.keys.get(kid);
    if (cached) return cached;
    const response = await this.client.webhookVerificationKeyGet({ key_id: kid });
    const { key } = response.data;
    if (key.expired_at != null) throw new Error('Plaid webhook key has expired');
    const jwk = { kty: key.kty, crv: key.crv, x: key.x, y: key.y, alg: key.alg } as JWK;
    this.keys.set(kid, jwk);
    return jwk;
  }
}
