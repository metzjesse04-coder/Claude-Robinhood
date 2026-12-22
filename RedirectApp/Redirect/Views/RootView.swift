import Combine
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @EnvironmentObject private var vault: VaultModel
    @EnvironmentObject private var account: AccountModel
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
            InterceptView().environmentObject(vault)
        }
        .task {
            await account.refresh()
            await vault.refresh()
        }
        // Signed-in accounts keep a backup of the streak and saves.
        .onReceive(model.$deposits.dropFirst()) { _ in account.backUp(model.progress) }
        .onReceive(model.$bestStreakDays.dropFirst()) { _ in account.backUp(model.progress) }
        .onReceive(model.$streakDays.dropFirst()) { _ in account.backUp(model.progress) }
        .onReceive(vault.$vault) { summary in
            // The projection grows from the vault's real balance once there is one.
            model.vaultBalanceCents = summary?.account == nil ? nil : summary?.balanceCents
        }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            screenTime.refreshStatus()
            model.refreshStreak()
            model.checkPendingIntercept()
            Task { await vault.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .redirectOpenIntercept)) { _ in
            model.checkPendingIntercept()
        }
    }
}
