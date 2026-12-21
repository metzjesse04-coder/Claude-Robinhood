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

/// Apple won't let apps pick other apps on the user's behalf, so list the usual
/// suspects to search for in the picker.
struct AppsToLookFor: View {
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
            Text("Pick your betting apps in the list, even with strict mode on. Only apps you pick show Redirect's \"Don't bet\" screen, and they keep showing it if they're deleted and downloaded again.")
                .font(.footnote)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// The strict-mode switch, with an honest note about what else it blocks.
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
                    Text("Hides every app rated 17+, which includes real-money betting apps you didn't pick. Hidden apps don't show Redirect's screen; they just won't open.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .tint(Theme.accent)
            Text("Also blocks other 17+ apps, like Reddit, X and dating apps.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .card()
        .confirmationDialog("Turn off strict mode?", isPresented: $confirmTurnOff, titleVisibility: .visible) {
            Button("Turn off strict mode", role: .destructive) { screenTime.strictMode = false }
            Button("Keep it on", role: .cancel) {}
        } message: {
            Text("Betting apps you didn't pick yourself will be able to open again.")
        }
    }
}
