# Redirect launch checklist

What has to happen between "works on my phone" and "real people use it", in order.
Items marked **(you)** need you, because they involve your identity, money or a signature.

## 1. Run the service (this week, free or cheap)

- [ ] **Admin page.** In Render → redirect-backend → Environment, add `ADMIN_PASSWORD`
      (12+ characters; use a password manager). Then open
      `https://redirect-backend-ysjo.onrender.com/admin`. The browser asks for a username
      (type anything) and the password. It shows how many people use Redirect, how much
      they've saved, transfers that need a look, and messages from **Help → Contact the Redirect team**.
- [ ] **Uptime alerts.** Make a free account at uptimerobot.com → Add monitor → HTTP(s) →
      `https://redirect-backend-ysjo.onrender.com/health`, every 5 minutes. It emails you if
      the server goes down.
- [ ] **Crash reports.** Nothing to install: open App Store Connect → Apps → Redirect →
      TestFlight → Crashes (and Feedback, which shows screenshots testers send by
      shaking the phone / taking a screenshot in TestFlight apps).
- [ ] **Render notifications.** Render → Account settings → Notifications → email on
      failed deploys and service failures.
- [ ] **Backups.** The database lives on Render's disk, which Render snapshots daily.
      Before real users: Render → redirect-backend → Disks → check snapshots are listed.

## 2. Small beta (20–50 people, 2–4 weeks)

- [ ] In App Store Connect → TestFlight → External Testing, create a group and turn on a
      **public link**. The first external build needs a short Apple review (usually a day).
- [ ] Where to find testers: a local Gamblers Anonymous group (ask the secretary first),
      r/problemgambling (read the rules and message the moderators before posting), friends
      who bet more than they'd like.
- [ ] What to watch on the admin page: do people finish setup (blocks on, vault linked)?
      Do they come back after the first week? What do the messages say?
- [ ] Keep `PLAID_ENV=sandbox` during the beta unless Plaid production is approved
      (testers then link Plaid's test banks; the money part is pretend).

## 3. Company and paperwork (before real money moves)

- [ ] **(you)** Form an LLC in your state (often $50–$300 online). Plaid, Apple (to publish
      as a company) and any bank partner will want a business, an EIN (free from the IRS
      website) and a business bank account.
- [ ] **(you)** A domain (e.g. redirectapp.com, about $12/year) with a simple landing page,
      the privacy policy and a support email. The same domain makes email sign-in possible
      (see the README, "Accounts").
- [ ] **(you)** Have a lawyer read: the privacy policy (`/privacy`), terms of service (not
      written yet), and the automatic-saving authorization text in the app. A fintech or
      consumer-finance lawyer is ideal; many offer flat-fee reviews.

## 4. Plaid production and Transfer

Apply in the Plaid Dashboard: **Request production access**, then **Transfer** under
Products. Plaid reviews Transfer more strictly; expect questions and a few weeks.
Draft answers (edit them to be true for you):

**What does your company do?**
> Redirect is an iOS app that helps people quit sports betting and gambling. It blocks the
> betting apps a user chooses (using Apple's Screen Time APIs) and, when an urge hits,
> helps them move the money they were about to bet into their own savings account instead.

**How will you use Plaid?**
> Users link their own checking account and their own savings account (their "vault").
> We use Transactions/Balance to show the vault balance and confirm deposits arrived, and
> Transfer to move money from the user's checking account to the user's savings account,
> at the user's request: either a one-time "Move it now", or a weekly batch of the saves
> they recorded that week, which they authorize in the app.

**Who holds the funds?**
> We never hold customer funds. Every transfer is between two accounts the user owns, in
> the user's name, initiated with the user's explicit authorization. We plan to batch a
> user's saves into at most one transfer per week to keep costs low.

**Expected volume?**
> Beta: under 100 users. First year: a few thousand users, typically $10–$200 per transfer,
> at most one scheduled transfer per user per week plus occasional one-time transfers.

**How do you handle returns and failures?**
> Each debit is authorized first (insufficient-funds declines are shown to the user and
> nothing moves). Returned or failed transfers are marked failed, the user is notified, and
> the save stays recorded but unmoved. Credit-leg failures are retried and then flagged for
> manual review.

**Security?**
> Plaid access tokens are encrypted at rest (AES-256-GCM) on our server and never sent to
> the app. The app holds only a random per-device token. Users can delete all their data in
> the app, which also revokes their Plaid connections.

Things Plaid will likely ask for: company legal name and EIN, website, privacy policy URL,
a short screen recording of the flow (TestFlight on your phone + screen recording works),
and your ACH/NACHA authorization wording (it's in the app's automatic-saving step).

Until Transfer is approved, set `TRANSFER_PROVIDER=none` in production. The app then
falls back to "move it in your bank's app" and still confirms the deposit when it lands.

**Before launch:** link your own real bank in production and move $1 checking → savings
with "Move it now", then once with automatic saving, and watch both land.

## 5. App Store

- [ ] Screenshots (6.7" and 6.1" iPhone), a short description, keywords, support URL,
      privacy policy URL, and the App Privacy questionnaire (data collected: email if
      signed in, financial info if a bank is linked; not used for tracking).
- [ ] App Review notes: explain Screen Time (Family Controls, individual authorization),
      that Redirect never holds money, and give a test path that doesn't need a real bank.
- [ ] Builds must use Xcode 27 / iOS 27 SDK from April 2027: the TestFlight workflow now
      builds on the newest Mac runner with its newest Xcode.
