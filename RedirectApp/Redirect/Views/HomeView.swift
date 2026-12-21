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
    @EnvironmentObject private var vault: VaultModel
    @State private var showVaultSetup = false
    let openProtection: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if vault.vaultAccount != nil {
                    vaultCard
                } else {
                    balanceCard
                    if vault.isAvailable { setUpVaultCard }
                }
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
        .refreshable { await vault.refresh() }
        .sheet(isPresented: $showVaultSetup) { VaultSetupView().environmentObject(vault) }
    }

    /// The real balance of the user's own savings account.
    private var vaultCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Your Redirect Vault").font(.footnote).foregroundStyle(Theme.mutedOnDark)
                Spacer()
                Button { showVaultSetup = true } label: {
                    Image(systemName: "gearshape").foregroundStyle(Theme.mutedOnDark)
                }
                .accessibilityLabel("Vault settings")
            }
            Text(vault.balanceCents.map { Money.format(cents: $0) } ?? "—").font(Theme.display(40))
            if let account = vault.vaultAccount {
                Text([account.name, account.mask.map { "••\($0)" }].compactMap { $0 }.joined(separator: " "))
                    .font(.caption).foregroundStyle(Theme.mutedOnDark)
            }
            if let autosave = vault.autosave, vault.autosaveOn {
                autosaveStatus(autosave)
            } else if let awaiting = vault.vault?.awaitingTransferCents, awaiting > 0 {
                Label("Move \(Money.format(cents: awaiting)) from checking to your vault. We'll tick it off when it arrives.",
                      systemImage: "arrow.right.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.mint)
                    .padding(.top, 4)
            } else if let kept = vault.vault?.redirectedCents, kept > 0 {
                Text("\(Money.format(cents: kept)) redirected so far")
                    .font(.caption).foregroundStyle(Theme.mutedOnDark)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(Theme.ink, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private func autosaveStatus(_ autosave: Autosave) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if autosave.inTransitCents > 0 {
                Label("\(Money.format(cents: autosave.inTransitCents)) on its way to your vault", systemImage: "arrow.right.circle")
            }
            if autosave.queuedCents > 0 {
                Label("\(Money.format(cents: autosave.queuedCents)) moves \(autosave.nextSweepText)", systemImage: "calendar")
            }
            if autosave.inTransitCents == 0 && autosave.queuedCents == 0 {
                Label("Automatic saving is on", systemImage: "checkmark.seal")
            }
            if let kept = vault.vault?.redirectedCents, kept > 0 {
                Text("\(Money.format(cents: kept)) redirected so far")
                    .foregroundStyle(Theme.mutedOnDark)
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Theme.mint)
        .padding(.top, 4)
    }

    private var setUpVaultCard: some View {
        Button { showVaultSetup = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "building.columns.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set up your Redirect Vault").font(.subheadline.weight(.semibold))
                    Text("Link a savings account so your fund is real money that earns interest.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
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
