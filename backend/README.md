# Redirect — backend

The server behind the Redirect app. It:

- links bank accounts through **Plaid** and receives new transactions by webhook;
- **detects gambling charges** (Plaid's gambling category, card merchant codes,
  and known gambling merchants like DraftKings or `PAYPAL *FANDUEL`);
- runs **mirror savings**: when a gambling charge posts, it moves a matching amount
  into the user's emergency fund, with safety limits;
- records **redirect** deposits from the app's intercept screen;
- holds **withdrawals** for 72 hours, so an urge can't empty the fund in one go.

Money transfers and push notifications are **mocked** until there's a bank partner
and an APNs key. Everything else is real.

## Run it locally

Requires Node 20+.

```sh
cd backend
npm install
cp .env.example .env      # then set ENCRYPTION_KEY (the file says how)
npm run dev               # http://localhost:8080
npm test                  # 39 tests
```

### Check against Plaid's Sandbox

`npm run sandbox-check` runs the real flow against Plaid's test bank: it creates a
test login with gambling and everyday charges, links it through our API, syncs,
and prints how each charge was classified, the mirror transfers, and the
notifications. It needs `PLAID_CLIENT_ID` and `PLAID_SECRET` (sandbox) in the
environment. No real money or bank is involved.

To use real bank linking, add sandbox keys from https://dashboard.plaid.com to `.env`.
Plaid needs a public HTTPS URL to send webhooks to (`PLAID_WEBHOOK_URL`); for local
testing a tunnel such as ngrok or Cloudflare Tunnel works.

## API

All `/v1` routes except `POST /v1/users` need `Authorization: Bearer <token>`.
Amounts are whole **cents**. Endpoints that move money take an `idempotencyKey`;
sending the same key again returns the original result and never moves money twice.

| Method & path | What it does |
|---|---|
| `POST /v1/users` | Creates an account for a new install. Returns `{ userId, token }` (the token is shown only once). |
| `GET /v1/summary` | Balance, held withdrawals, redirect and mirror counts, gambling spend in the last 30 days. |
| `GET/PUT /v1/me/settings` | Mirror savings: `mirrorEnabled`, `mirrorPercent` (1–200), `mirrorDailyCapCents`. |
| `PUT /v1/me/push-token` | Saves the device's APNs token. |
| `DELETE /v1/me` | Deletes the account and revokes bank access. The fund must be withdrawn first. |
| `POST /v1/plaid/link-token` | Starts Plaid Link in the app. |
| `POST /v1/plaid/exchange` | Finishes Plaid Link: `{ publicToken }`. |
| `POST /v1/transfers/redirect` | "Save it instead": `{ amountCents, idempotencyKey }` ($1–$1,000). |
| `POST /v1/withdrawals` | Requests a withdrawal; paid out after the hold. |
| `POST /v1/withdrawals/:id/cancel` | Cancels a withdrawal still on hold. |
| `GET /v1/ledger` | Deposit and withdrawal history. |
| `GET /v1/transactions/gambling` | Gambling charges found in linked accounts. |
| `POST /webhooks/plaid` | Plaid webhooks. Signatures are verified; unsigned calls are rejected. |

## Safety rules (in `src/services/mirror.ts` and `sync.ts`)

- Mirror savings is **off until the user turns it on**.
- It never moves more than the user's **daily cap** (default $200).
- It never pulls money if checking would drop below **$100**
  (`MIRROR_BALANCE_BUFFER_CENTS`), or if the bank won't report the balance. The user
  is told instead, with the 1-800-GAMBLER number.
- **Pending** charges are ignored, so one charge is never counted twice.
- The first sync returns up to two years of history; only charges from **around the
  link date onward** are mirrored.
- Notifications are supportive, never shaming: "One slip doesn't erase your progress."

## Security notes

- Plaid access tokens are **encrypted** at rest (AES-256-GCM, `ENCRYPTION_KEY`).
- API tokens are stored only as SHA-256 hashes.
- Never put bank or Plaid keys in the iOS app; it only talks to this server.

## Before production

- [ ] Real transfers: a bank partner (Plaid Transfer, Dwolla, or a banking-as-a-service
      provider) that holds the emergency fund. Replace `MockTransferProvider`.
- [ ] Real push notifications: an APNs client to replace `LogPushSender`.
- [ ] Sign in with Apple instead of anonymous device tokens; rate limiting.
- [ ] Postgres instead of SQLite, and a job queue for webhook processing.
- [ ] Check Premium (StoreKit) status before running mirror savings.
- [ ] "Reconnect your bank" notifications for Plaid `ITEM` errors.
- [ ] Hosting with HTTPS (e.g. Fly.io, Render, Railway).
