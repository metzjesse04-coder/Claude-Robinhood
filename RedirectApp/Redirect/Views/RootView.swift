import Combine
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @EnvironmentObject private var vault: VaultModel
    @EnvironmentObject private var account: AccountModel
    @EnvironmentObject private var protect: ProtectModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.hasOnboarded {
                MainTabView()
            } else {
                OnboardingView()
            }
        }
        .fullScreenCover(isPresented: $model.showIntercept) {
            InterceptView().environmentObject(vault).environmentObject(screenTime).environmentObject(protect)
        }
        .task {
            await account.refresh()
            await vault.refresh()
            await protect.refresh()
            await settleCoolingOff()
            checkIn()
        }
        .onReceive(protect.$blockerOn) { screenTime.blockerOn = $0 }
        // A bank just linked: show bank watch, then check again once the history is in.
        .onReceive(vault.$linkCount.dropFirst()) { _ in
            Task {
                await protect.refresh()
                for _ in 0..<6 where protect.bankWatch?.historyReady == false {
                    try? await Task.sleep(nanoseconds: 20_000_000_000)
                    await vault.refresh()
                    await protect.refresh()
                }
            }
        }
        .onChange(of: model.hasOnboarded) { done in
            if done { Task { await PrimeTimeCheckIns.schedule(streakDays: model.streakDays, reasons: model.reasons) } }
        }
        // Signed-in accounts keep a backup of the streak and saves.
        .onReceive(model.$deposits.dropFirst()) { _ in account.backUp(model.progress) }
        .onReceive(model.$bestStreakDays.dropFirst()) { _ in account.backUp(model.progress) }
        .onReceive(model.$streakDays.dropFirst()) { _ in account.backUp(model.progress) }
        .onReceive(model.$reasons.dropFirst()) { _ in account.backUp(model.progress) }
        .onReceive(model.$goal.dropFirst()) { _ in account.backUp(model.progress) }
        .onReceive(model.$urges.dropFirst().debounce(for: .seconds(2), scheduler: RunLoop.main)) { _ in
            account.backUp(model.progress)
        }
        // Celebrate milestones once the intercept is out of the way.
        .sheet(item: Binding(
            get: { model.showIntercept ? nil : model.milestoneToCelebrate },
            set: { if $0 == nil { model.milestoneToCelebrate = nil } }
        )) { milestone in
            MilestoneView(milestone: milestone).environmentObject(model)
        }
        .onReceive(vault.$vault) { summary in
            // The projection grows from the vault's real balance once there is one.
            model.vaultBalanceCents = summary?.account == nil ? nil : summary?.balanceCents
        }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            screenTime.refreshStatus()
            model.refreshStreak()
            model.checkPendingIntercept()
            model.checkMilestones()
            Task {
                await vault.refresh()
                await protect.refresh()
                await settleCoolingOff()
                checkIn()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .redirectOpenIntercept)) { _ in
            model.checkPendingIntercept()
        }
    }

    /// Switches off anything whose 24-hour wait is over, and refreshes the
    /// evening and weekend check-ins.
    private func settleCoolingOff() async {
        if screenTime.applyDueTurnOffs().contains(.transfers) {
            await vault.disableAutosave()
        }
        guard model.hasOnboarded else { return }
        await PrimeTimeCheckIns.schedule(streakDays: model.streakDays, reasons: model.reasons)
    }

    /// Tells the server what's on, so support partners hear if protection goes off.
    private func checkIn() {
        guard model.hasOnboarded else { return }
        protect.checkIn(access: screenTime.isAuthorized,
                        apps: screenTime.isAuthorized && screenTime.blockedItemCount > 0,
                        alerts: screenTime.alertsAllowed,
                        streakDays: model.streakDays)
    }
}
