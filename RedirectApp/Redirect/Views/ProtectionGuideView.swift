import SwiftUI

/// Keys for the guide's checklist, shared with the Home screen's progress card.
enum ProtectionChecklist {
    static let stateKey = "guide.stateSelfExclusionDone"
    static let appsKey = "guide.appSelfExclusionDone"
    static let bankKey = "guide.bankBlockDone"
    static let selectedStateKey = "guide.selectedState"
    static let stepCount = 3

    /// A web search for the state's official program. Programs and their sites
    /// change often, so we search rather than hard-code links that could go stale.
    static func stateSearchURL(for state: String) -> URL {
        var components = URLComponents(string: "https://www.google.com/search")!
        components.queryItems = [
            URLQueryItem(name: "q", value: "\(state) official gambling voluntary self-exclusion program")
        ]
        return components.url!
    }

    static let states = [
        "Alabama", "Alaska", "Arizona", "Arkansas", "California", "Colorado", "Connecticut",
        "Delaware", "District of Columbia", "Florida", "Georgia", "Hawaii", "Idaho", "Illinois",
        "Indiana", "Iowa", "Kansas", "Kentucky", "Louisiana", "Maine", "Maryland",
        "Massachusetts", "Michigan", "Minnesota", "Mississippi", "Missouri", "Montana",
        "Nebraska", "Nevada", "New Hampshire", "New Jersey", "New Mexico", "New York",
        "North Carolina", "North Dakota", "Ohio", "Oklahoma", "Oregon", "Pennsylvania",
        "Rhode Island", "South Carolina", "South Dakota", "Tennessee", "Texas", "Utah",
        "Vermont", "Virginia", "Washington", "West Virginia", "Wisconsin", "Wyoming",
    ]
}

/// Walks the user through the protections that stop a bet before the money moves:
/// state self-exclusion, self-exclusion inside each betting app, and bank blocks.
struct ProtectionGuideView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @AppStorage(ProtectionChecklist.stateKey) private var stateDone = false
    @AppStorage(ProtectionChecklist.appsKey) private var appsDone = false
    @AppStorage(ProtectionChecklist.bankKey) private var bankDone = false
    @AppStorage(ProtectionChecklist.selectedStateKey) private var selectedState = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Redirect blocks betting apps on this phone. These steps stop bets everywhere else too: the gambling companies and your bank refuse the money before it moves.")
                        .foregroundStyle(Theme.muted)

                    GuideStep(number: 1, title: "Join your state’s self-exclusion list", isDone: $stateDone) {
                        Text("This is the strongest step. Once you’re on the list, licensed sportsbooks and casinos in your state must close your account and refuse your deposits.")
                        Bullet("You usually pick a length, often 1 year, 5 years or lifetime. Most programs can’t be undone early, so choose what you can commit to.")
                        Bullet("Signing up is usually an online form with a photo ID. Some states have separate lists for casinos and online betting; join every one that applies.")
                        Bullet("Use only your state’s official site, ending in .gov or run by the state lottery or gaming commission.")

                        Picker("Your state", selection: $selectedState) {
                            Text("Choose your state").tag("")
                            ForEach(ProtectionChecklist.states, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.menu)

                        Button {
                            openURL(ProtectionChecklist.stateSearchURL(for: selectedState))
                        } label: {
                            Label("Find \(selectedState.isEmpty ? "my state’s" : selectedState + "’s") program", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(selectedState.isEmpty)
                        .opacity(selectedState.isEmpty ? 0.5 : 1)
                    }

                    GuideStep(number: 2, title: "Self-exclude in each betting app", isDone: $appsDone) {
                        Text("Do this for every sportsbook, casino or fantasy app you have an account with, including ones in other states.")
                        Bullet("In the app or website, look under Account or Settings → Responsible Gaming → Self-exclusion (sometimes “Take a break” or “Close account”).")
                        Bullet("Redirect blocks these apps, so you may not be able to open them. Instead, contact the company’s customer support by chat, email or phone and ask them to self-exclude you. They’re required to help.")
                    }

                    GuideStep(number: 3, title: "Ask your bank to block gambling", isDone: $bankDone) {
                        Text("Some banks and card issuers can decline gambling payments for you.")
                        Bullet("In your banking app, look under card settings or card controls for “gambling” or “merchant blocks.”")
                        Bullet("If you don’t see it, call the number on the back of your card and ask: “Can you block gambling transactions on my account?” Do this for each card you use.")
                        Bullet("Also remove saved cards and bank accounts from PayPal, Venmo or Cash App if you’ve used them to bet.")
                    }

                    Link(destination: URL(string: "tel:18004262537")!) {
                        Label("Talk to someone now: 1-800-GAMBLER", systemImage: "phone")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border))
                    }
                    .foregroundStyle(Theme.ink)
                }
                .padding(20)
            }
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .navigationTitle("Stop bets before they happen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct GuideStep<Content: View>: View {
    let number: Int
    let title: String
    @Binding var isDone: Bool
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(number)")
                    .font(.subheadline.bold())
                    .frame(width: 28, height: 28)
                    .background(isDone ? Theme.accent : Theme.accentSoft, in: Circle())
                    .foregroundStyle(isDone ? .white : Theme.accentDeep)
                    .accessibilityHidden(true)
                Text(title).font(.headline)
            }
            content
                .font(.subheadline)
            Toggle("I’ve done this", isOn: $isDone)
                .font(.subheadline.weight(.semibold))
                .tint(Theme.accent)
        }
        .card()
    }
}

private struct Bullet: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•").accessibilityHidden(true)
            Text(text).foregroundStyle(Theme.muted)
        }
    }
}
