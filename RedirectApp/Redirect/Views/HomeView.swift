import SwiftUI

/// The app after setup: four tabs, each with one job.
struct MainTabView: View {
    @State private var tab = Tab.home

    enum Tab { case home, progress, protection, help }

    var body: some View {
        TabView(selection: $tab) {
            HomeView(openProtection: { tab = .protection }, openProgress: { tab = .progress })
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(Tab.home)
            ProgressTab()
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(Tab.progress)
            ProtectionView()
                .tabItem { Label("Protection", systemImage: "lock.shield") }
                .tag(Tab.protection)
            HelpView()
                .tabItem { Label("Help", systemImage: "heart") }
                .tag(Tab.help)
        }
    }
}

/// Home: what you've kept, one big button for an urge, and what's left to protect.
/// Everything else lives on the Progress tab, so this screen stays calm.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @EnvironmentObject private var vault: VaultModel
    @EnvironmentObject private var account: AccountModel
    @EnvironmentObject private var protect: ProtectModel
    @State private var showVaultSetup = false
    @State private var showSettings = false
    @State private var showStreak = false
    @State private var showRideItOut = false
    let openProtection: () -> Void
    let openProgress: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let charge = protect.newCharges.first {
                    NewChargeCard(charge: charge)
                }
                if let out = vault.newWithdrawal { withdrawalCard(out) }
                FutureValueHero(onOpen: openProgress)
                VStack(spacing: 0) {
                    if vault.vaultAccount != nil { vaultCard } else { balanceCard }
                }
                Button { showRideItOut = true } label: {
                    Label("Ride out an urge", systemImage: "wind")
                }
                .buttonStyle(SecondaryButtonStyle())
                if screenTime.fullyProtected {
                    protectionStatus
                } else {
                    SetupChecklist()
                }
                if vault.vaultAccount == nil && vault.isAvailable { setUpVaultCard }

                #if DEBUG
                Button("Simulate opening a betting app") { model.showIntercept = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(Color(hex: 0x8A3F06))
                #endif
            }
            .padding(20)
        }
        // The urge button is always one tap away, never below the fold.
        .safeAreaInset(edge: .bottom) {
            urgeButton
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .background(Theme.ground.shadow(.drop(color: .black.opacity(0.06), radius: 8, y: -4)))
        }
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .refreshable { await vault.refresh() }
        .sheet(isPresented: $showVaultSetup) { VaultSetupView().environmentObject(vault).environmentObject(screenTime) }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(model)
                .environmentObject(screenTime)
                .environmentObject(vault)
                .environmentObject(account)
                .environmentObject(protect)
        }
        .sheet(isPresented: $showStreak) { StreakView().environmentObject(model) }
        .fullScreenCover(isPresented: $showRideItOut) {
            RideItOutView {}.environmentObject(model)
        }
    }

    /// Streak and goal, along the bottom of the dark card.
    private var heroFooter: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(Theme.inkBorder).frame(height: 1).padding(.vertical, 6)
            Button { showStreak = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "flame.fill").foregroundStyle(.orange)
                    Text("\(model.streakDays) day\(model.streakDays == 1 ? "" : "s") bet-free")
                        .fontWeight(.semibold)
                    if model.bestStreakDays > model.streakDays {
                        Text("· best \(model.bestStreakDays)").foregroundStyle(Theme.mutedOnDark)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.mutedOnDark)
                }
                .font(.subheadline)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows your streak")
            if let watch = protect.bankWatch, watch.watching, let days = watch.betFreeDays {
                Label("Bank-checked: \(days) day\(days == 1 ? "" : "s") with no betting payment",
                      systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.mint)
            }
            if let goal = model.goal {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(goal.name).font(.caption.weight(.semibold))
                        Spacer()
                        Text("\(Money.format(cents: model.goalProgressCents)) of \(Money.format(cents: goal.cents))")
                            .font(.caption).monospacedDigit().foregroundStyle(Theme.mutedOnDark)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.inkRaised)
                            Capsule().fill(Theme.mint)
                                .frame(width: max(6, geo.size.width * min(Double(model.goalProgressCents) / Double(max(goal.cents, 1)), 1)))
                        }
                    }
                    .frame(height: 6)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The real balance of the user's own savings account. Tap to manage it.
    private var vaultCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { showVaultSetup = true } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Your Redirect Vault").font(.footnote).foregroundStyle(Theme.mutedOnDark)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.mutedOnDark)
                    }
                    Text(vault.balanceCents.map { Money.format(cents: $0) } ?? "—").font(Theme.display(40))
                        .contentTransition(.numericText())
                    if let account = vault.vaultAccount {
                        Text([[account.name, account.mask.map { "••\($0)" }].compactMap { $0 }.joined(separator: " "),
                              balanceUpdatedText].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(Theme.mutedOnDark)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens your vault")
            if let autosave = vault.autosave, vault.isReady {
                autosaveStatus(autosave)
            } else if vault.needsFinishing {
                Button { showVaultSetup = true } label: {
                    Label("Finish setting up your vault", systemImage: "arrow.right.circle.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Theme.inkRaised, in: Capsule())
                }
                .foregroundStyle(Theme.mint)
                .padding(.top, 4)
            } else if let kept = vault.vault?.redirectedCents, kept > 0 {
                Text("\(Money.format(cents: kept)) redirected so far")
                    .font(.caption).foregroundStyle(Theme.mutedOnDark)
            }
            heroFooter
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(Theme.ink, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// Money left the vault: a kind check-in, not a telling-off.
    private func withdrawalCard(_ out: VaultSummary.Withdrawal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Money left your vault", systemImage: "arrow.up.right.circle.fill")
                .font(.headline).foregroundStyle(Color(red: 0.70, green: 0.33, blue: 0.04))
            Text("\(Money.format(cents: out.amountCents)) moved out on \(ProtectModel.dayText(out.date)). If it was planned, that's okay. If today is hard, you don't have to face it alone.")
                .font(.subheadline)
            HStack(spacing: 10) {
                Button("It was planned") { Task { await vault.markWithdrawalSeen() } }
                    .buttonStyle(SecondaryButtonStyle())
                Button("I'm struggling") {
                    showRideItOut = true
                    Task { await vault.markWithdrawalSeen() }
                }
                    .buttonStyle(PrimaryButtonStyle())
            }
            Link("Talk to someone: 1-800-GAMBLER", destination: URL(string: "tel:18004262537")!)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
        }
        .card()
    }

    /// "Updated 5 min ago", from when the bank balance was last read.
    private var balanceUpdatedText: String? {
        guard let raw = vault.vault?.balanceAsOf else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = f.date(from: raw) ?? ISO8601DateFormatter().date(from: raw) else { return nil }
        if Date().timeIntervalSince(date) < 60 { return "Updated just now" }
        return "Updated " + date.formatted(.relative(presentation: .named))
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
                    Text("Link a savings account so what you keep is real money that earns interest.")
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
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                Text("Redirect").font(.largeTitle.bold())
            }
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: account.isSignedIn ? "person.crop.circle.fill" : "gearshape.fill")
                    .font(.system(size: account.isSignedIn ? 34 : 18))
                    .foregroundStyle(account.isSignedIn ? Theme.accent : Theme.muted)
                    .frame(width: 38, height: 38)
                    .background(account.isSignedIn ? Color.clear : Theme.card, in: Circle())
                    .overlay(Circle().stroke(account.isSignedIn ? Color.clear : Theme.border))
            }
            .accessibilityLabel(account.isSignedIn ? "Account and settings" : "Settings")
        }
        .padding(.top, 4)
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Kept from betting").font(.footnote).foregroundStyle(Theme.mutedOnDark)
            Text(Money.format(cents: model.balanceCents)).font(Theme.display(40))
                .contentTransition(.numericText())
            Text(model.redirects == 0
                 ? "Every urge you redirect counts here."
                 : "From \(model.redirects) urge\(model.redirects == 1 ? "" : "s") redirected")
                .font(.caption).foregroundStyle(Theme.mutedOnDark)
            heroFooter
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(Theme.ink, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// Lets people redirect an urge without waiting for a blocked app.
    private var urgeButton: some View {
        Button {
            model.showIntercept = true
        } label: {
            Label("I'm feeling the urge", systemImage: "hand.raised.fill")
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
                    Text("This phone is protected")
                        .font(.subheadline.weight(.semibold))
                    Text(screenTime.protectionSummary)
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

/// Progress: the streak, the goal and the why, urge patterns, every save, and
/// what it could grow into.
struct ProgressTab: View {
    @EnvironmentObject private var model: AppModel
    @State private var showStreak = false
    @State private var showAllSaves = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    streakCard
                    MotivationCard()
                    if let insights = model.insights {
                        InsightsCard(insights: insights)
                    } else {
                        insightsTeaser
                    }
                    if !model.deposits.isEmpty { recentSaves }
                    ProjectionCard()
                }
                .padding(20)
            }
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .navigationTitle("Progress")
            .sheet(isPresented: $showStreak) { StreakView().environmentObject(model) }
        }
    }

    private var streakCard: some View {
        Button { showStreak = true } label: {
            HStack(spacing: 0) {
                stat("\(model.streakDays)", "day\(model.streakDays == 1 ? "" : "s") bet-free", icon: "flame.fill", tint: .orange)
                Divider().frame(height: 44)
                stat("\(model.bestStreakDays)", "best streak", icon: "trophy.fill", tint: Theme.accent)
                Divider().frame(height: 44)
                stat("\(model.urges.count)", "urges handled", icon: "hand.raised.fill", tint: Theme.accent)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private func stat(_ value: String, _ label: String, icon: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(tint).accessibilityHidden(true)
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var insightsTeaser: some View {
        HStack(spacing: 14) {
            Image(systemName: "sparkle.magnifyingglass")
                .font(.title3).foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44)
                .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Your urge patterns").font(.subheadline.weight(.semibold))
                Text("After \(UrgeInsights.minimumUrges) urges, you'll see when they hit and what sets them off.")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
        }
        .card()
    }

    /// The last few saves, so progress feels real.
    private var recentSaves: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent saves").font(.headline)
                Spacer()
                Text("\(model.redirects) total").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            ForEach(Array(model.recentDeposits.prefix(showAllSaves ? 50 : 5).enumerated()), id: \.offset) { _, deposit in
                HStack(spacing: 12) {
                    Image(systemName: "arrow.uturn.right")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 32, height: 32)
                        .background(Theme.accentSoft, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Saved instead of bet").font(.subheadline.weight(.semibold))
                        Text(dayText(deposit.date)).font(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Text("+" + Money.format(cents: deposit.cents))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.accent)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
            if model.recentDeposits.count > 5 {
                Button(showAllSaves ? "Show fewer" : "Show all \(model.recentDeposits.count)") {
                    withAnimation { showAllSaves.toggle() }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
            }
        }
        .card()
    }

    private func dayText(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return "Today, \(time)" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday, \(time)" }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

}
