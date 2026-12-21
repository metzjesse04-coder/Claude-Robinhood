import SwiftUI

/// The app after setup: three tabs, each with one job.
struct MainTabView: View {
    @State private var tab = Tab.savings

    enum Tab { case savings, protection, help }

    var body: some View {
        TabView(selection: $tab) {
            HomeView(openProtection: { tab = .protection })
                .tabItem { Label("Savings", systemImage: "banknote") }
                .tag(Tab.savings)
            ProtectionView()
                .tabItem { Label("Protection", systemImage: "lock.shield") }
                .tag(Tab.protection)
            HelpView()
                .tabItem { Label("Help", systemImage: "heart") }
                .tag(Tab.help)
        }
    }
}

/// Savings tab: the fund, a one-tap "I feel the urge" button, and the projection.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
    let openProtection: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                balanceCard
                urgeButton
                protectionStatus
                ProjectionCard()

                #if DEBUG
                Button("Simulate opening a betting app") { model.showIntercept = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(Color(hex: 0x8A3F06))
                #endif
            }
            .padding(20)
        }
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
    }

    private var header: some View {
        HStack {
            Text("Redirect").font(.title2.bold())
            Spacer()
            Label("\(model.streakDays) day\(model.streakDays == 1 ? "" : "s") bet-free", systemImage: "checkmark.circle")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Theme.accentSoft, in: Capsule())
                .foregroundStyle(Theme.accentDeep)
        }
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Emergency fund").font(.footnote).foregroundStyle(Theme.mutedOnDark)
            Text(Money.format(cents: model.balanceCents)).font(Theme.display(40))
            Text(model.redirects == 0
                 ? "Every urge you redirect lands here."
                 : "From \(model.redirects) urge\(model.redirects == 1 ? "" : "s") redirected")
                .font(.caption).foregroundStyle(Theme.mutedOnDark)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(Theme.ink, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// Lets people redirect an urge without waiting for a blocked app.
    private var urgeButton: some View {
        Button {
            model.showIntercept = true
        } label: {
            Label("Feeling the urge? Save it instead", systemImage: "arrow.uturn.right")
        }
        .buttonStyle(PrimaryButtonStyle())
    }

    private var protectionStatus: some View {
        Button(action: openProtection) {
            HStack(spacing: 14) {
                Image(systemName: screenTime.isAuthorized ? "lock.shield.fill" : "exclamationmark.shield.fill")
                    .font(.title3)
                    .foregroundStyle(screenTime.isAuthorized ? Theme.accent : .orange)
                    .frame(width: 44, height: 44)
                    .background(screenTime.isAuthorized ? Theme.accentSoft : Color.orange.opacity(0.15),
                                in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(screenTime.isAuthorized ? "Protection is on" : "Protection is off")
                        .font(.subheadline.weight(.semibold))
                    Text(screenTime.isAuthorized ? screenTime.protectionSummary : "Tap to turn Screen Time access back on")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
    }
}
