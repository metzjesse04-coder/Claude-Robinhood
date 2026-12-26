# Redirect — backend

The server behind the Redirect app. It:

- links bank accounts through **Plaid** and receives new transactions by webhook;
- **detects gambling charges** (Plaid's gambling category, card merchant codes,
  and known gambling merchants like DraftKings or `PAYPAL *FANDUEL`);
- runs the **Redirect Vault** (see below): the user's own savings account, linked
  with Plaid, whose balance is the vault total;
- records **redirects** from the app's intercept screen and, with **mirror savings**
  on, asks the user to match each gambling charge; deposits that reach the vault
  tick them off;
- **checks in** when money leaves the vault.

Redirect doesn't hold or move money. Push notifications are mocked until there's
an APNs key. Everything else is real.

## The Redirect Vault

`VAULT_MODE` (in `.env`) decides where saved money lives.

**`linked_savings` (default, live now).** The vault is the user's own savings
account. The app suggests opening a high-yield one at a separate online bank, with
no debit card, so the money is out of easy reach. The user links it with Plaid
and picks it as their vault (`PUT /v1/vault/account`). Then:

- the vault total is that account's balance, refreshed on every sync;
- a redirect or a mirrored gambling charge is saved as `pending` ("move $50 to
  your vault"). When a deposit lands in the vault, it covers pending ones, oldest
  first, which become `completed`;
- when money leaves the vault, the user gets a supportive check-in;
- withdrawals happen in the user's own bank app (`/v1/withdrawals` returns 409).

**Automatic saving (the weekly sweep, `src/services/autosave.ts`).** So nobody has
to open their bank app after every save, the user can give a standing permission
(once) for Redirect to move their saves for them. They pick the checking account
to save from, give their legal name, and agree to the terms (`PUT /v1/autosave`).
Each "Save it instead" during the week then waits as `pending`, and once a week
(`SWEEP_WEEKDAY`/`SWEEP_HOUR_UTC`, default Friday 15:00 UTC) all of it moves in
**one** transfer, which keeps fees to one transfer per user per week:

    checking ──debit (ACH WEB)──▶ Plaid Transfer ──credit (ACH PPD)──▶ vault

- Plaid checks each debit against checking's balance; a debit likely to overdraw
  is declined, the week is skipped, and the saves wait for next week.
- A returned debit puts the saves back in the queue; nothing reaches the vault.
- A failed credit is retried twice, then marked `needs_attention` for a person.
- When the deposit appears on the vault account it is claimed by its sweep, so it
  isn't matched against other saves.
- Between the two legs the money sits briefly in the Plaid Transfer ledger, held
  at Plaid's partner bank (not in a Redirect bank account). Confirm with Plaid
  during the Transfer application that this suits moving money between a user's
  own accounts.

**One-time "Move it now"** (`POST /v1/transfers/move-now`). Without the weekly
permission, a single save can still be moved right away: the user picks the
checking account in the app and authorizes that one transfer (Face ID confirms).
It is the same debit-then-credit as a sweep (`sweeps.kind = 'once'`), so it costs
one transfer fee; `ONE_TIME_MIN_CENTS` (default $10) keeps small saves from losing
a big share to fees. If Plaid declines it, the save still counts and waits for the
weekly transfer or for the user to move it themselves.

`TRANSFER_PROVIDER=plaid` switches it on (it needs Plaid keys; in production, Plaid
must approve Transfer). With `none` the app falls back to "move it yourself".
On Plaid's test system only, `POST /v1/autosave/run-now` runs the sweep at once
so the whole flow can be tried on a phone.

**`custodial` (built, switched off).** A Redirect-held account at a partner bank,
with the 72-hour withdrawal hold (`ledger.ts`, `releaseDueWithdrawals`). It needs a
bank or banking-as-a-service partner, compliance work and legal advice before it
can be turned on; then `MockTransferProvider` is replaced by the partner's API.

**Later: investing.** Once there are users, the vault could offer simple,
diversified investing (Acorns-style) through a licensed brokerage partner. That
would be a third mode behind the same `/v1/vault` API, so the app barely changes.

## Run it locally

Requires Node 20+.

```sh
cd backend
npm install
cp .env.example .env      # then set ENCRYPTION_KEY (the file says how)
npm run dev               # http://localhost:8080
npm test                  # 51 tests
```

### Check against Plaid's Sandbox

`npm run sandbox-check` runs the real flow against Plaid's test bank: it creates a
test login with a checking account (gambling and everyday charges) and a savings
account, links it through our API, picks the savings account as the vault,
redirects $50, syncs, and prints how each charge was classified, the vault (the $50
deposit covers the redirect; a $30 withdrawal gets a check-in), and the
notifications. It needs `PLAID_CLIENT_ID` and `PLAID_SECRET` (sandbox) in the
environment. No real money or bank is involved.

`npm run sandbox-autosave` does the same for automatic saving: it links a test bank
with transfer permission, turns automatic saving on, saves $50 and $25, moves the
clock to Friday, and follows the one $75 transfer from checking to the vault.

To use real bank linking, add sandbox keys from https://dashboard.plaid.com to `.env`.
Plaid needs a public HTTPS URL to send webhooks to (`PLAID_WEBHOOK_URL`); for local
testing a tunnel such as ngrok or Cloudflare Tunnel works.

## Accounts

Every install starts with an anonymous account (`POST /v1/users`), so the app
works without signing up. Signing in with Apple or an email code (`auth.ts`)
attaches that identity to the account. Signing in with the same identity on a
new phone, or after reinstalling, returns a new token for the existing account:
its bank links, vault and backed-up progress come back. If the new phone had
already done something anonymously (a save, a linked bank), it is merged in.

- Apple identity tokens are checked against Apple's keys (`APPLE_BUNDLE_ID`),
  with a nonce so a token can't be replayed.
- Email codes need Resend: set `RESEND_API_KEY` and `EMAIL_FROM` (an address on
  a domain verified in Resend). Without them, the app shows only Apple.

## Hosting (Render)

`render.yaml` at the repo root sets up a Render web service with a 1 GB disk for
the database. In Render: **New → Blueprint**, pick this repository, and enter
`PLAID_CLIENT_ID` and `PLAID_SECRET` when asked. Render builds `backend/` and gives
the service an `https://….onrender.com` address; put that in the iOS app's
`REDIRECT_API_URL` build setting. Then set `PLAID_WEBHOOK_URL` to that address plus
`/webhooks/plaid` so new transactions arrive on their own (the app also calls
`POST /v1/sync` when it opens).

## API

All `/v1` routes except `POST /v1/users` need `Authorization: Bearer <token>`.
Amounts are whole **cents**. Endpoints that move money take an `idempotencyKey`;
sending the same key again returns the original result and never moves money twice.

| Method & path | What it does |
|---|---|
| `POST /v1/users` | Creates an account for a new install. Returns `{ userId, token }` (the token is shown only once). |
| `GET /v1/auth/options` | No token needed. Which sign-in options to show: `{ apple, email }`. |
| `GET /v1/me` | The account: `{ userId, signedIn, email, providers }`. |
| `POST /v1/auth/apple` | Sign in with Apple: `{ identityToken, nonce }` (the raw nonce whose SHA-256 the app put in the request). |
| `POST /v1/auth/email/start` | Emails a 6-digit code: `{ email }`. At most 5 an hour per address. |
| `POST /v1/auth/email/verify` | `{ email, code }`. Codes last 10 minutes, 5 tries. |
| `POST /v1/auth/sign-out` | Stops this phone's token; the account stays. |
| `GET/PUT /v1/me/progress` | The app's streak and saves, backed up for signed-in accounts. |
| `GET /v1/bank-watch` | Gambling payments in linked accounts and a bet-free streak checked against them. `POST /v1/bank-watch/seen` clears "new". |
| `POST /v1/status` | App check-in: `{ protection: { access, apps, blocker, alerts }, streakDays }`. Partners hear when protection goes off. |
| `GET/POST /v1/partners`, `DELETE /v1/partners/:id` | Support partners (up to 3). POST `{ yourName, partnerName }` returns a private link `/p/<token>`. |
| `GET /p/:token` | The partner's page: accept, then status, updates, email alerts. No amounts or bank details. |
| `GET /v1/blocker` | This account's Betting Blocker address (DNS over HTTPS). |
| `POST/GET /dns-query/:key` | The Betting Blocker resolver: betting domains get NXDOMAIN, the rest go to `DNS_UPSTREAM_URL`. Never logged. |
| `POST /v1/support` | The app's Contact us form: `{ message, replyEmail?, appVersion? }`. 5 an hour. |
| `GET /admin` | Password page (`ADMIN_PASSWORD`, any username): user numbers, transfers needing a look, messages. |
| `GET /v1/summary` | Balance, held withdrawals, redirect and mirror counts, gambling spend in the last 30 days. |
| `GET/PUT /v1/me/settings` | Mirror savings: `mirrorEnabled`, `mirrorPercent` (1–200), `mirrorDailyCapCents`. |
| `PUT /v1/me/push-token` | Saves the device's APNs token. |
| `DELETE /v1/me` | Deletes the account and revokes bank access. (Custodial mode: the fund must be withdrawn first.) |
| `POST /v1/plaid/link-token` | Starts Plaid Link in the app. `{ purpose: "autosave" }` asks for transfer permission and shows only checking and savings accounts. |
| `POST /v1/plaid/exchange` | Finishes Plaid Link: `{ publicToken }`. Returns the connection's accounts. |
| `POST /v1/sync` | Pulls the latest transactions and balances now; returns the vault. |
| `GET /v1/accounts` | Linked accounts with their last-known balances. |
| `PUT /v1/vault/account` | Picks the vault: `{ accountId }` (a savings or checking account). |
| `GET /v1/vault` | The vault: account, balance, redirects waiting to be moved, redirects covered, last withdrawal. |
| `POST /v1/transfers/redirect` | "Save it instead": `{ amountCents, idempotencyKey }` ($1–$1,000). Pending until a deposit reaches the vault. |
| `GET /v1/autosave` | Automatic saving: on/off, the checking account, next sweep time, amount queued and in transit, last sweep. |
| `PUT /v1/autosave` | `{ enabled: true, fromAccountId, legalName, consentVersion }` or `{ enabled: false }`. |
| `POST /v1/transfers/move-now` | "Save it instead" and move it now: `{ amountCents, fromAccountId, legalName?, consentVersion, idempotencyKey }`. Returns `on_its_way`, `completed` (test system) or `declined`. |
| `POST /v1/autosave/run-now` | Test system only: runs this week's sweep immediately. |
| `POST /v1/withdrawals` | Custodial mode only: requests a withdrawal, paid out after the hold. |
| `POST /v1/withdrawals/:id/cancel` | Custodial mode only: cancels a withdrawal still on hold. |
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

- [ ] In the app: link checking and the vault account with Plaid Link, and show
      the vault total and "move $X to your vault" reminders.
- [ ] Plaid Transfer approved for production (or swap `PlaidMoneyMover` for Dwolla),
      and the automatic-saving terms reviewed by a lawyer (ACH authorization wording).
- [ ] Plaid `TRANSFER_EVENTS_UPDATE` webhook to advance sweeps sooner than the
      5-minute poll.
- [ ] Real push notifications: an APNs client to replace `LogPushSender`.
- [ ] Sign in with Apple instead of anonymous device tokens; rate limiting.
- [ ] Postgres instead of SQLite, and a job queue for webhook processing.
- [ ] "Reconnect your bank" notifications for Plaid `ITEM` errors.
- [ ] Hosting with HTTPS (e.g. Fly.io, Render, Railway).
