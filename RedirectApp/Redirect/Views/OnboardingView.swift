import SwiftUI
import FamilyControls

/// Four steps: welcome → block apps → choose plan → turn on alerts.
struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @State private var step = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Redirect").font(.title2.bold())
                Spacer()
                Text("Step \(step) of 4").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            switch step {
            case 1: WelcomeStep { step = 2 }
            case 2: BlockAppsStep { step = 3 }
            case 3: PlanView { step = 4 }
            default: AlertsStep { model.completeOnboarding() }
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
            Spacer()
            Button("Get started", action: next).buttonStyle(PrimaryButtonStyle())
        }
        .padding(20)
    }
}

private struct BlockAppsStep: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @State private var showPicker = false
    let next: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Choose what to block").font(Theme.display(28)).padding(.top, 24)
            Text("Pick your sportsbook, casino and fantasy apps. For your privacy, Apple only lets you choose them; Redirect never sees which apps you use. We also block common gambling websites automatically.")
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
                          ? "Choose apps to block"
                          : "\(screenTime.blockedItemCount) selected · Edit",
                          systemImage: "lock.app.dashed")
                }
                .buttonStyle(PrimaryButtonStyle(background: Theme.card, foreground: Theme.ink))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border))

                AppsToLookFor()
            }

            if let error = screenTime.lastError {
                Text(error).font(.footnote).foregroundStyle(.red)
            }

            Spacer()
            Button("Continue", action: next)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!screenTime.isAuthorized || screenTime.blockedItemCount == 0)
                .opacity(screenTime.isAuthorized && screenTime.blockedItemCount > 0 ? 1 : 0.5)
        }
        .padding(20)
        .familyActivityPicker(isPresented: $showPicker, selection: $screenTime.selection)
        .onChange(of: showPicker) { isShowing in
            if !isShowing { screenTime.saveAndApply() }
        }
    }
}

/// iOS's own permission box can't be restyled, so show people which button to tap.
private struct PermissionHint: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Next, iOS asks for permission. Tap **Continue**.")
                .font(.subheadline)
            HStack(spacing: 0) {
                Text("Continue")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Theme.accentSoft)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.accent, lineWidth: 2).padding(3))
                Divider()
                Text("Don't Allow")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
            Text("Redirect only uses this to pause the apps you choose. It can't see your messages, photos or what you do in other apps.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Apple won't let apps pick other apps on the user's behalf, so list the usual
/// suspects to search for in the picker.
private struct AppsToLookFor: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Look for these in the list (use the search bar):")
                .font(.subheadline.weight(.semibold))
            Text(GamblingApps.common.joined(separator: " · "))
                .font(.footnote).foregroundStyle(Theme.muted)
            Text("Common betting websites are already blocked for you.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .card()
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
