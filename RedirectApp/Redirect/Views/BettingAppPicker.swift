import SwiftUI
import FamilyControls
import UIKit

/// Apple's app list can't be reordered or filtered by other apps, so this puts
/// the common betting apps above it: tap a name to copy it, then paste it into
/// the list's search bar. Names you've looked up get a check mark.
struct BettingAppPicker: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @Environment(\.dismiss) private var dismiss
    @State private var lookedUp: Set<String> = []
    @State private var copied: String?

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 8)]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(copied.map { "Copied “\($0)”. Tap the search bar below, then Paste." }
                         ?? "Tap a name to copy it, then paste it into the search bar below and tick the app.")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(copied == nil ? Theme.ink : Theme.accentDeep)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .animation(.easeInOut(duration: 0.2), value: copied)

                    ScrollView {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                            ForEach(GamblingApps.common, id: \.self) { name in
                                chip(name)
                            }
                        }
                    }
                    .frame(maxHeight: 132)

                    Text("Most betting apps are under **Sports** or **Games** if you'd rather browse.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                .padding(16)
                .background(Theme.accentSoft)

                FamilyActivityPicker(selection: $screenTime.selection)
            }
            .navigationTitle("Choose betting apps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }

    private func chip(_ name: String) -> some View {
        let done = lookedUp.contains(name)
        return Button {
            UIPasteboard.general.string = name
            lookedUp.insert(name)
            copied = name
        } label: {
            HStack(spacing: 4) {
                if done { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
                Text(name).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 36)
            .foregroundStyle(done ? Color.white : Theme.accentDeep)
            .background(done ? Theme.accent : Theme.card, in: Capsule())
            .overlay(Capsule().stroke(done ? Color.clear : Theme.border))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Copies the name so you can paste it into the search bar")
    }
}
