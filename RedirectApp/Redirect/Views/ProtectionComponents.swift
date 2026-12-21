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
                    Text("Blocks every app rated 17+, which includes all real-money betting apps, even ones you didn't pick or install later.")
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
