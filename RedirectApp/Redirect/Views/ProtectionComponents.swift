import SwiftUI

/// iOS's own permission box can't be restyled, so show people which button to tap.
struct PermissionHint: View {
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

/// Blocks App Store installs so a deleted betting app can't come straight back.
struct BlockDownloadsToggle: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @State private var confirmTurnOff = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { screenTime.blockDownloads },
                set: { on in
                    if on { screenTime.blockDownloads = true } else { confirmTurnOff = true }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Block app downloads").font(.subheadline.weight(.semibold))
                    Text("Stops betting apps from being downloaded again after you delete them, or new ones from being installed.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .tint(Theme.accent)
            Text("While it's on, you can't install any new app. Turn it off here when you need one; apps you already have still update.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .card()
        .confirmationDialog("Allow app downloads again?", isPresented: $confirmTurnOff, titleVisibility: .visible) {
            Button("Allow downloads", role: .destructive) { screenTime.blockDownloads = false }
            Button("Keep blocking", role: .cancel) {}
        } message: {
            Text("Any app, including betting apps, could be downloaded again. If this is an urge, give it 15 minutes first.")
        }
    }
}

/// Explains why picking apps still matters: only picked apps get the
/// "Don't bet. Put it in Redirect instead." screen.
struct PickAppsReminder: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Pick your betting apps in the list. Only apps you pick show Redirect's \"Don't bet\" screen when you open them.")
                .font(.footnote)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// The strict-mode switch: blocks the common betting websites.
struct StrictModeToggle: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @State private var confirmTurnOff = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { screenTime.strictMode },
                set: { on in
                    if on { screenTime.strictMode = true } else { confirmTurnOff = true }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Strict mode").font(.subheadline.weight(.semibold))
                    Text("Blocks \(GamblingDomains.all.count) common betting websites, like draftkings.com, fanduel.com and stake.com, in Safari and other browsers.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .tint(Theme.accent)
            Text("Pair it with Block app downloads so deleted betting apps can't be downloaded again.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .card()
        .confirmationDialog("Turn off strict mode?", isPresented: $confirmTurnOff, titleVisibility: .visible) {
            Button("Turn off strict mode", role: .destructive) { screenTime.strictMode = false }
            Button("Keep it on", role: .cancel) {}
        } message: {
            Text("Betting websites will open again in your browser.")
        }
    }
}

/// Shown when notifications are off: the shield's "Save it in Redirect" button
/// opens the app through a notification, so without them it can't reach you.
struct AlertsOffCard: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Notifications are off", systemImage: "bell.slash.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(red: 0.70, green: 0.33, blue: 0.04))
            Text("When you tap \"Save it in Redirect\" on a blocked app, Redirect opens through a notification. Without them, that button can't reach you.")
                .font(.footnote)
            Button("Turn on notifications") {
                Task { await screenTime.fixAlerts() }
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
    }
}
