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
    @State private var found: [String] = []

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 8)]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(copied.map { "Copied “\($0)”. Tap Search, then tap it again and choose Paste." }
                         ?? "Tap a name to copy it, then paste it into Search and tick the app.")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(copied == nil ? Theme.ink : Theme.accentDeep)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .animation(.easeInOut(duration: 0.2), value: copied)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if !found.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Label("FOUND ON THIS PHONE", systemImage: "magnifyingglass")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.orange)
                                    LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                                        ForEach(found, id: \.self) { name in chip(name) }
                                    }
                                }
                            }
                            ForEach(GamblingApps.groups) { group in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(group.title.uppercased())
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(Theme.muted)
                                    LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                                        ForEach(group.apps, id: \.self) { name in
                                            chip(name)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.bottom, 4)
                    }
                    .scrollIndicators(.visible)
                    .frame(maxHeight: 230)

                    HStack {
                        Text("\(lookedUp.count) of \(GamblingApps.common.count) looked up")
                        Spacer()
                        Label("Scroll for more", systemImage: "arrow.down")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accentDeep)

                    Text("Only apps on this phone show up. Most betting apps are under **Sports** or **Games** if you'd rather browse.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                .padding(16)
                .background(Theme.accentSoft)

                FamilyActivityPicker(selection: $screenTime.selection)
            }
            .onAppear { found = BettingAppScanner.scan() }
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
