import SwiftUI
import FamilyControls

/// Welcome → save your progress (optional account) → protect this phone →
/// turn on alerts. Everything is free.
struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @EnvironmentObject private var account: AccountModel
    @State private var step = 1

    /// The account step only appears when the app can reach the server.
    private var steps: [Step] { account.isAvailable ? [.welcome, .account, .block, .alerts] : [.welcome, .block, .alerts] }
    private enum Step { case welcome, account, block, alerts }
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
            case .alerts: AlertsStep { model.completeOnboarding() }
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
    }
}

private struct WelcomeStep: View {
    let next: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("Turn the urge to bet into money you keep.")
                .font(Theme.display(34))
            Text("When you try to open a betting app, Redirect pauses it and helps you send that money to your emergency fund instead.")
                .foregroundStyle(Theme.muted)
            VStack(alignment: .leading, spacing: 12) {
                WelcomePoint(icon: "lock.shield", text: "Blocks betting apps and sites on this phone")
                WelcomePoint(icon: "arrow.uturn.right.circle", text: "Turns each urge into savings")
                WelcomePoint(icon: "chart.line.uptrend.xyaxis", text: "Shows what your savings could grow into")
                WelcomePoint(icon: "heart", text: "Free. No ads, no subscriptions")
            }
            .padding(.top, 8)
            Spacer()
            Button("Get started", action: next).buttonStyle(PrimaryButtonStyle())
        }
        .padding(20)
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
