import SwiftUI

/// After the user picks apps, checks the phone for betting apps and lists any
/// it finds, so they can make sure each one is ticked. Redirect can't see which
/// apps were ticked, so it asks rather than claims something was missed.
struct FoundAppsCard: View {
    let openPicker: () -> Void
    @State private var found: [String]?

    var body: some View {
        Group {
            if let found, !found.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Betting apps found on this phone", systemImage: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                    Text(found.joined(separator: " · "))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accentDeep)
                    Text("Make sure each of these is ticked. Redirect can't see your picks, so check the list once more.")
                        .font(.caption).foregroundStyle(Theme.muted)
                    Button("Check my picks", action: openPicker)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 36)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            } else if found != nil {
                Label("We checked for \(GamblingApps.common.count) common betting apps and didn't find others.", systemImage: "checkmark.circle")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .onAppear { found = BettingAppScanner.scan() }
    }
}
