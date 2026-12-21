import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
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
            InterceptView()
        }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            screenTime.refreshStatus()
            model.checkPendingIntercept()
        }
        .onReceive(NotificationCenter.default.publisher(for: .redirectOpenIntercept)) { _ in
            model.checkPendingIntercept()
        }
    }
}
