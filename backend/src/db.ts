import Database from 'better-sqlite3';
import { mkdirSync } from 'node:fs';
import { dirname } from 'node:path';

export type DB = Database.Database;

/**
 * SQLite keeps local development simple. All money is stored in integer cents.
 * Move to Postgres before production; the SQL here is deliberately plain.
 */
export function openDb(path: string): DB {
  if (path !== ':memory:') mkdirSync(dirname(path), { recursive: true });
  const db = new Database(path);
  db.pragma('journal_mode = WAL');
  db.pragma('foreign_keys = ON');
  db.exec(SCHEMA);
  migrate(db);
  return db;
}

/** Adds columns introduced after a database was first created. Safe to run every start. */
function migrate(db: DB) {
  const addColumn = (table: string, column: string, definition: string) => {
    const columns = db.prepare(`PRAGMA table_info(${table})`).all() as Array<{ name: string }>;
    if (!columns.some((c) => c.name === column)) db.exec(`ALTER TABLE ${table} ADD COLUMN ${column} ${definition}`);
  };
  // Automatic saving (weekly sweep).
  addColumn('users', 'legal_name', 'TEXT');
  addColumn('users', 'autosave_from_account', 'TEXT');
  addColumn('users', 'autosave_consented_at', 'TEXT');
  addColumn('ledger_entries', 'sweep_id', 'TEXT');
  // One-time transfers ("Move it now") share the sweeps table.
  addColumn('sweeps', 'kind', "TEXT NOT NULL DEFAULT 'weekly'");
  addColumn('sweeps', 'consent', 'TEXT');
  // Accounts: the app's streak and saves, so they come back on a new phone.
  addColumn('users', 'progress', 'TEXT');
  addColumn('users', 'progress_updated_at', 'TEXT');
  // Check-ins from the app (protection status), for partners.
  addColumn('users', 'last_seen_at', 'TEXT');
  addColumn('users', 'protection', 'TEXT');
  addColumn('users', 'quiet_alerted_at', 'TEXT');
  // Bank watch: gambling payments seen up to here have been shown to the user.
  addColumn('users', 'bank_watch_ack_at', 'TEXT');
  // Betting Blocker: the private DNS address, and when it was last used.
  addColumn('users', 'dns_key', 'TEXT');
  addColumn('users', 'dns_seen_at', 'TEXT');
  // Vault check-in: money that left the vault up to here has been seen.
  addColumn('users', 'vault_out_ack_at', 'TEXT');
  // Bank connections made with Plaid Transfer can move money; others only read.
  addColumn('plaid_items', 'for_transfers', 'INTEGER NOT NULL DEFAULT 0');
  addColumn('users', 'link_for_transfers', 'INTEGER NOT NULL DEFAULT 0');
  // Connections already used for automatic saving were made for transfers.
  db.exec(`UPDATE plaid_items SET for_transfers = 1 WHERE for_transfers = 0 AND id IN
    (SELECT a.item_id FROM accounts a JOIN users u ON u.autosave_from_account = a.id)`);
}

const SCHEMA = `
CREATE TABLE IF NOT EXISTS users (
  id                      TEXT PRIMARY KEY,
  token_hash              TEXT NOT NULL UNIQUE,
  apns_token              TEXT,
  mirror_enabled          INTEGER NOT NULL DEFAULT 0,
  mirror_percent          INTEGER NOT NULL DEFAULT 100,
  mirror_daily_cap_cents  INTEGER NOT NULL DEFAULT 20000,
  created_at              TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS plaid_items (
  id                TEXT PRIMARY KEY,
  user_id           TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  plaid_item_id     TEXT NOT NULL UNIQUE,
  access_token_enc  TEXT NOT NULL,
  cursor            TEXT,
  created_at        TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS transactions (
  id               TEXT PRIMARY KEY,           -- Plaid transaction_id
  user_id          TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  item_id          TEXT NOT NULL REFERENCES plaid_items(id) ON DELETE CASCADE,
  account_id       TEXT NOT NULL,
  amount_cents     INTEGER NOT NULL,           -- positive = money out (Plaid's convention)
  date             TEXT NOT NULL,
  name             TEXT NOT NULL,
  merchant_name    TEXT,
  pending          INTEGER NOT NULL,
  category         TEXT,
  is_gambling      INTEGER NOT NULL,
  gambling_reason  TEXT,
  created_at       TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS transactions_gambling ON transactions(user_id, is_gambling, date);

CREATE TABLE IF NOT EXISTS ledger_entries (
  id                     TEXT PRIMARY KEY,
  user_id                TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  kind                   TEXT NOT NULL CHECK (kind IN ('redirect', 'mirror', 'withdrawal')),
  amount_cents           INTEGER NOT NULL,     -- positive = into savings, negative = out
  status                 TEXT NOT NULL CHECK (status IN ('pending', 'completed', 'failed', 'held', 'canceled', 'skipped')),
  idempotency_key        TEXT NOT NULL,
  source_transaction_id  TEXT,
  external_id            TEXT,
  available_at           TEXT,
  note                   TEXT,
  created_at             TEXT NOT NULL,
  UNIQUE (user_id, idempotency_key)
);
CREATE INDEX IF NOT EXISTS ledger_user_status ON ledger_entries(user_id, status);

-- Weekly automatic transfers from checking to the vault (one per user per week).
CREATE TABLE IF NOT EXISTS sweeps (
  id                       TEXT PRIMARY KEY,
  user_id                  TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  week                     TEXT NOT NULL,      -- weekly: the sweep time (ISO); once: once:<key>
  kind                     TEXT NOT NULL DEFAULT 'weekly',  -- weekly | once
  consent                  TEXT,               -- once: the authorization the user agreed to
  amount_cents             INTEGER NOT NULL,
  from_account_id          TEXT NOT NULL,
  to_account_id            TEXT NOT NULL,
  -- scheduled → debit_pending → credit_pending → completed, or skipped / failed
  status                   TEXT NOT NULL,
  debit_id                 TEXT,
  credit_id                TEXT,
  credit_attempts          INTEGER NOT NULL DEFAULT 0,
  note                     TEXT,
  claimed_transaction_id   TEXT,               -- the vault deposit this sweep became
  created_at               TEXT NOT NULL,
  updated_at               TEXT NOT NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS one_sweep_per_week ON sweeps(user_id, week);
CREATE INDEX IF NOT EXISTS sweeps_status ON sweeps(status);

-- Ways to sign in to an account: Sign in with Apple or an email address.
CREATE TABLE IF NOT EXISTS identities (
  id           TEXT PRIMARY KEY,
  user_id      TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  provider     TEXT NOT NULL CHECK (provider IN ('apple', 'email')),
  subject      TEXT NOT NULL,          -- Apple's stable user id, or the lower-cased email
  email        TEXT,
  created_at   TEXT NOT NULL,
  UNIQUE (provider, subject)
);
CREATE INDEX IF NOT EXISTS identities_user ON identities(user_id);

-- Extra API tokens: one per signed-in phone (the first phone uses users.token_hash).
CREATE TABLE IF NOT EXISTS sessions (
  token_hash   TEXT PRIMARY KEY,
  user_id      TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at   TEXT NOT NULL
);

-- One-time sign-in codes sent by email.
-- Support partners: someone the user trusts, who sees their status on a private page.
CREATE TABLE IF NOT EXISTS partners (
  id             TEXT PRIMARY KEY,
  user_id        TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash     TEXT NOT NULL UNIQUE,     -- the private link's secret, hashed
  user_name      TEXT NOT NULL,            -- how the user wants to be named to this partner
  partner_name   TEXT NOT NULL,
  partner_email  TEXT,                     -- for alerts; optional, given by the partner
  accepted_at    TEXT,
  created_at     TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS partners_user ON partners(user_id);

-- Things a partner is told about: protection turned off, a gambling payment, gone quiet.
CREATE TABLE IF NOT EXISTS partner_events (
  id          TEXT PRIMARY KEY,
  user_id     TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  type        TEXT NOT NULL,
  detail      TEXT,
  ref         TEXT,                        -- e.g. the bank transaction, so it's told once
  created_at  TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS partner_events_user ON partner_events(user_id, created_at);
CREATE UNIQUE INDEX IF NOT EXISTS partner_events_once ON partner_events(user_id, ref) WHERE ref IS NOT NULL;

-- Messages sent from the app's "Contact us" form.
CREATE TABLE IF NOT EXISTS support_messages (
  id           TEXT PRIMARY KEY,
  user_id      TEXT REFERENCES users(id) ON DELETE CASCADE,
  message      TEXT NOT NULL,
  reply_email  TEXT,
  app_version  TEXT,
  created_at   TEXT NOT NULL,
  handled_at   TEXT
);

CREATE TABLE IF NOT EXISTS email_codes (
  email          TEXT PRIMARY KEY,
  code_hash      TEXT NOT NULL,
  expires_at     TEXT NOT NULL,
  attempts       INTEGER NOT NULL DEFAULT 0,
  sent_count     INTEGER NOT NULL DEFAULT 0,  -- codes sent in the current hour
  window_start   TEXT NOT NULL
);

-- Bank accounts on each linked connection. One of them can be the user's vault.
CREATE TABLE IF NOT EXISTS accounts (
  id                 TEXT PRIMARY KEY,           -- Plaid account_id
  user_id            TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  item_id            TEXT NOT NULL REFERENCES plaid_items(id) ON DELETE CASCADE,
  name               TEXT NOT NULL,
  official_name      TEXT,
  mask               TEXT,
  type               TEXT NOT NULL,
  subtype            TEXT,
  current_cents      INTEGER,
  available_cents    INTEGER,
  balance_as_of      TEXT,
  is_vault           INTEGER NOT NULL DEFAULT 0,
  vault_since        TEXT
);
CREATE UNIQUE INDEX IF NOT EXISTS one_vault_per_user ON accounts(user_id) WHERE is_vault = 1;

-- Money seen moving in or out of the vault account (linked-savings mode).
CREATE TABLE IF NOT EXISTS vault_activity (
  transaction_id   TEXT PRIMARY KEY,
  user_id          TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  account_id       TEXT NOT NULL,
  amount_cents     INTEGER NOT NULL,             -- positive = into the vault
  date             TEXT NOT NULL,
  matched_cents    INTEGER NOT NULL DEFAULT 0,   -- how much of a deposit paid off redirects
  created_at       TEXT NOT NULL
);
`;
