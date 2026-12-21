# Redirect — iOS app

Redirect helps people stop gambling. When someone tries to open a betting app or
site, iOS blocks it, and Redirect offers to send the money they were about to bet
to an emergency fund instead, showing what that money could grow to.

This folder is the starting iOS project: a SwiftUI app plus the two Screen Time
extensions. Money transfers are mocked for now.

## What's here

| Path | What it does |
|---|---|
| `project.yml` | XcodeGen spec. Generates the Xcode project, Info.plists and entitlements. |
| `Redirect/App/` | App entry point; routes notification taps to the intercept screen. |
| `Redirect/Views/` | Onboarding (3 steps), tabs for Savings (fund, projection chart), Protection (blocked apps, strict mode, self-exclusion guide) and Help, plus the Intercept + Saved screens. The app is free. |
| `Redirect/Models/Projection.swift` | Compound-growth math (monthly compounding) used by the dashboard and intercept. |
| `Redirect/Models/AppModel.swift` | App state: balance, streak, projection settings. |
| `Redirect/Services/ScreenTimeManager.swift` | Screen Time permission, the app picker selection, and shields. |
| `Redirect/Services/GamblingDomains.swift` | Gambling websites blocked by name. |
| `Redirect/Services/SavingsService.swift` | Transfer interface + mock. Replace with a call to your backend. |
| `RedirectShieldConfiguration/` | Extension that draws the custom block screen. |
| `RedirectShieldAction/` | Extension that handles the block screen's buttons. |
| `Shared/` | Code and data shared by the app and extensions through an App Group. |
| `RedirectTests/` | Unit tests for the projection math. |

## How the intercept works on iOS

1. The user picks apps in Apple's picker. `ScreenTimeManager` shields them.
2. Opening a blocked app shows the custom shield: "Don't bet. Put it in Redirect
   instead." with **Save it in Redirect** and **Close**.
3. **Save it in Redirect** runs `ShieldActionExtension`, which records a pending
   intercept in the App Group and posts a local notification. (A shield can't
   open its app directly.)
4. Tapping the notification opens the app on `InterceptView`: amount picker,
   "this could become $X", Face ID confirmation, then the transfer.

## Setup (on a Mac)

Requires Xcode 15+ and an iPhone on iOS 16+. **The Screen Time features don't work
in the Simulator**, so test on a real device.

1. Install XcodeGen: `brew install xcodegen`
2. The bundle IDs are already set. These must exist in your Apple Developer account:
   - App IDs `com.jessemetz.redirect`, `com.jessemetz.redirect.ShieldConfiguration`
     and `com.jessemetz.redirect.ShieldAction`
   - App Group `group.com.jessemetz.redirect`
3. Set `DEVELOPMENT_TEAM` in `project.yml` to your Apple Developer team ID.
4. Generate and open the project:
   ```sh
   cd RedirectApp
   xcodegen generate
   open Redirect.xcodeproj
   ```
5. In your Apple Developer account, create the App Group and enable the
   **Family Controls** and **App Groups** capabilities for all three bundle IDs
   (Xcode's automatic signing usually does this for you).
6. Run the `Redirect` scheme on your iPhone. Run tests with ⌘U.

In Debug builds the Home screen has a **Simulate opening a betting app** button,
so you can test the intercept screen without the shield.

## Before the App Store

- **Family Controls distribution entitlement:** development builds work without
  it, but App Store and TestFlight builds need Apple's approval. Request it early
  (it can take weeks): https://developer.apple.com/contact/request/family-controls-distribution
  You'll need a request for each of the three bundle IDs.
- Enroll in the Apple Developer Program as an **organization**; apps that move
  money get extra review.
- Publish a privacy policy. This app handles sensitive health and financial data.

## Next steps

- [ ] Backend: Plaid Link, gambling-charge detection (MCC 7995 + merchant names),
      transfers, and push notifications. Replace `MockSavingsService`.
- [ ] Real cooling-off: lift a shield only after a timer, and alert the
      accountability partner.
- [ ] Accountability partner invites and alerts, including when Screen Time
      access is turned off.
- [ ] Paid features, if ever: decide later. Everything is free for now.
- [ ] Optional: a filtering DNS setting for broader website blocking.
