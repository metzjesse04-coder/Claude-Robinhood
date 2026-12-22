import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @EnvironmentObject private var vault: VaultModel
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
        .task { await vault.refresh() }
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
