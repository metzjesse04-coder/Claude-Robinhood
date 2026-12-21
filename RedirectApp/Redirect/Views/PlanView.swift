import SwiftUI

/// Free vs. Premium, matching the onboarding prototype.
/// Prices are placeholders; purchasing will use StoreKit later.
struct PlanView: View {
    @EnvironmentObject private var model: AppModel
    @State private var yearly = true
    let next: () -> Void

    private let freeFeatures = [
        "Block betting apps and websites",
        "Pause screen: send the bet to savings",
        "One-tap crisis line, 24/7",
        "Gambling-free streak tracking",
    ]
    private let premiumFeatures = [
        "Everything in Free",
        "Growth projections: see your savings in 40 years",
        "Bank linking: catch gambling charges",
        "Mirror savings: match any slip into savings",
        "Accountability partner alerts",
        "Monthly progress insights",
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Choose your plan").font(Theme.display(28))
                        Text("Everything that keeps you safe is free, forever. Premium adds tools to grow what you save.")
                            .font(.subheadline).foregroundStyle(Theme.muted)
                    }

                    Picker("Billing period", selection: $yearly) {
                        Text("Monthly").tag(false)
                        Text("Yearly · save 28%").tag(true)
                    }
                    .pickerStyle(.segmented)

                    planCard(.free)
                    planCard(.premium)

                    Label {
                        Text("Our pledge: we never take money from gambling companies, never sell your data, and never charge you to withdraw your savings.")
                            .font(.footnote)
                    } icon: {
                        Image(systemName: "checkmark.shield")
                    }
                    .foregroundStyle(Theme.accentDeep)
                    .padding(14)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 14))
                }
                .padding(20)
            }

            VStack(spacing: 4) {
                Button(model.plan == .premium ? "Start 14-day free trial" : "Continue with Free") {
                    // TODO: start the StoreKit subscription when Premium is chosen.
                    next()
                }
                .buttonStyle(PrimaryButtonStyle())

                Button("Money tight? Get Premium free with a hardship waiver") {
                    // TODO: hardship waiver request flow.
                    model.plan = .premium
                    next()
                }
                .font(.footnote.weight(.semibold))
                .frame(minHeight: 44)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Theme.ground)
        }
    }

    @ViewBuilder
    private func planCard(_ plan: Plan) -> some View {
        let isPremium = plan == .premium
        let selected = model.plan == plan
        Button {
            model.plan = plan
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(isPremium ? "Premium" : "Free").font(.title3.bold())
                    if isPremium {
                        Text("14 days free")
                            .font(.caption2.bold())
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Theme.mint, in: Capsule())
                            .foregroundStyle(Theme.ink)
                    }
                    Spacer()
                    Text(isPremium ? (yearly ? "$59.99/yr" : "$6.99/mo") : "$0").font(.headline)
                }
                Text(isPremium
                     ? (yearly ? "About $5 a month, billed yearly. Cancel anytime." : "Billed monthly. Cancel anytime.")
                     : "Core protection. Never paywalled.")
                    .font(.footnote)
                    .foregroundStyle(isPremium ? Theme.mutedOnDark : Theme.muted)
                ForEach(isPremium ? premiumFeatures : freeFeatures, id: \.self) { feature in
                    Label(feature, systemImage: "checkmark")
                        .font(.footnote)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(isPremium ? Color.white : Theme.ink)
            .background(isPremium ? Theme.ink : Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(selected ? (isPremium ? Theme.mint : Theme.accent) : Theme.border, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
