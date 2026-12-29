import SwiftUI
import FamilyControls

/// Welcome → save your progress (optional account) → block betting apps →
/// Betting Blocker → support partner (optional) → alerts. Everything is free.
struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @EnvironmentObject private var account: AccountModel
    @EnvironmentObject private var protect: ProtectModel
    @State private var step = 1

    /// Steps that need the server only appear when the app can reach it.
    private var steps: [Step] {
        account.isAvailable ? [.welcome, .account, .block, .blocker, .partner, .alerts] : [.welcome, .block, .alerts]
    }
    private enum Step { case welcome, account, block, blocker, partner, alerts }
    private var current: Step { steps[min(step, steps.count) - 1] }
    private func next() { withAnimation { step = min(step + 1, steps.count) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if step > 1 {
                        Button {
                            withAnimation { step -= 1 }
                        } label: {
                            Image(systemName: "chevron.left").font(.headline)
                        }
                        .accessibilityLabel("Back")
                    }
                    Text("Redirect").font(.title2.bold())
                    Spacer()
                    Text("Step \(step) of \(steps.count)").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                }
                HStack(spacing: 6) {
                    ForEach(1...steps.count, id: \.self) { i in
                        Capsule()
                            .fill(i <= step ? Theme.accent : Theme.border)
                            .frame(height: 4)
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: step)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            switch current {
            case .welcome: WelcomeStep(next: next)
            case .account: SignUpView(onboarding: true, finish: next)
            case .block: BlockAppsStep(next: next)
            case .blocker: BlockerSetupView(onboarding: true, done: next)
            case .partner: PartnerStep(next: next)
            case .alerts: AlertsStep { model.completeOnboarding() }
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
    }
}

private struct WelcomeStep: View {
    @EnvironmentObject private var model: AppModel
    @State private var weekly = 50.0
    let next: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("What could your betting money be worth?")
                    .font(Theme.display(30))
                    .padding(.top, 20)
                FutureValueHero(welcomeWeekly: $weekly)
                Text("Redirect blocks betting before it starts and moves that money into savings in your name.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
                VStack(alignment: .leading, spacing: 12) {
                    WelcomePoint(icon: "shield.lefthalf.filled", text: "Blocks sportsbooks, prediction markets and sweepstakes casinos")
                    WelcomePoint(icon: "person.2", text: "Lets someone you trust have your back")
                    WelcomePoint(icon: "heart", text: "Free. No ads, no subscriptions, never sold")
                }
            }
            .padding(20)
        }
        // Always on screen, however tall the phone or the text size.
        .safeAreaInset(edge: .bottom) {
            Button("Start saving instead") {
                model.betEstimateWeekly = weekly
                next()
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(Theme.ground.shadow(.drop(color: .black.opacity(0.06), radius: 8, y: -4)))
        }
        .onAppear { if let saved = model.betEstimateWeekly { weekly = saved } }
    }
}

private struct WelcomePoint: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
                .frame(width: 32, height: 32)
                .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            Text(text).font(.subheadline.weight(.medium))
        }
    }
}

private struct BlockAppsStep: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @State private var showPicker = false
    let next: () -> Void

    private var canContinue: Bool {
        screenTime.isAuthorized && screenTime.blockedItemCount > 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Choose what to block").font(Theme.display(28)).padding(.top, 24)
                Text("Pick the betting apps you want Redirect to step in on. When you open one, you'll see \"Don't bet. Put it in Redirect instead.\" Redirect never sees which apps you use.")
                    .foregroundStyle(Theme.muted)

                if !screenTime.isAuthorized {
                    PermissionHint()
                    Button("Allow Screen Time access") {
                        Task { await screenTime.requestAuthorization() }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                } else {
                    Button {
                        showPicker = true
                    } label: {
                        Label(screenTime.blockedItemCount == 0
                              ? "Choose betting apps"
                              : "\(screenTime.blockedItemCount) selected · Edit",
                              systemImage: "lock.app.dashed")
                    }
                    .buttonStyle(PrimaryButtonStyle(background: Theme.card, foreground: Theme.ink))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border))

                    if screenTime.blockedItemCount > 0 && !showPicker {
                        FoundAppsCard { showPicker = true }
                    }

                    Text("Extra protection").font(.headline).padding(.top, 8)
                    StrictModeToggle()
                    BlockDownloadsToggle()
                }

                if let error = screenTime.lastError {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                Button("Continue", action: next)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canContinue)
                    .opacity(canContinue ? 1 : 0.5)
                if screenTime.isAuthorized && !canContinue {
                    Text("Pick at least one betting app to continue.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(Theme.ground)
        }
        .sheet(isPresented: $showPicker) { BettingAppPicker().environmentObject(screenTime) }
        .onChange(of: showPicker) { isShowing in
            if !isShowing { screenTime.saveAndApply() }
        }
    }
}

/// Optional: invite someone to be a support partner.
private struct PartnerStep: View {
    @EnvironmentObject private var protect: ProtectModel
    @State private var showInvite = false
    let next: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Image(systemName: "person.2.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(Theme.accent)
            Text("Who's in your corner?").font(Theme.display(28))
            Text("Invite a partner, friend or sponsor. They get a private page and a heads-up if your protection is turned off, Redirect goes quiet, or a betting payment shows up. Never amounts or your bank.")
                .foregroundStyle(Theme.muted)
            if !protect.partners.isEmpty {
                Label("Invite made for \(protect.partners.map(\.partnerName).joined(separator: ", "))", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accentDeep)
            }
            Spacer()
            if protect.partners.isEmpty {
                Button("Invite a partner") { showInvite = true }.buttonStyle(PrimaryButtonStyle())
                Button("Skip for now", action: next)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(Theme.muted)
            } else {
                Button("Continue", action: next).buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(20)
        .sheet(isPresented: $showInvite) { InvitePartnerView().environmentObject(protect) }
    }
}

private struct AlertsStep: View {
    let finish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Image(systemName: "bell.badge")
                .font(.system(size: 44))
                .foregroundStyle(Theme.accent)
            Text("Turn on alerts").font(Theme.display(28))
            Text("When you tap “Save it in Redirect” on a blocked app, Redirect sends you a notification that opens your transfer. Without alerts, that step can’t reach you.")
                .foregroundStyle(Theme.muted)
            Spacer()
            Button("Allow notifications") {
                Task {
                    await RedirectNotifications.requestPermission()
                    finish()
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            Button("Not now", action: finish)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(Theme.muted)
        }
        .padding(20)
    }
}
