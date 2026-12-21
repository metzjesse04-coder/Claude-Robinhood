import FamilyControls
import ManagedSettings
import Foundation

/// Wraps Apple's Screen Time APIs: permission, the user's chosen apps, and shields.
@MainActor
final class ScreenTimeManager: ObservableObject {

    @Published var selection = FamilyActivitySelection()
    @Published private(set) var isAuthorized = false
    @Published var lastError: String?

    private let settings = ManagedSettingsStore()
    private let store: SharedStore

    init(store: SharedStore = .shared) {
        self.store = store
        if let data = store.selectionData,
           let saved = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) {
            selection = saved
        }
        refreshStatus()
    }

    var blockedItemCount: Int {
        selection.applicationTokens.count
            + selection.categoryTokens.count
            + selection.webDomainTokens.count
    }

    func refreshStatus() {
        isAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
    }

    /// Asks the user to allow Screen Time access for themselves (iOS 16+).
    func requestAuthorization() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            lastError = nil
        } catch {
            lastError = "Screen Time access wasn't granted. You can allow it in Settings › Screen Time."
        }
        refreshStatus()
    }

    /// Saves the picker's selection and applies the shields.
    func saveAndApply() {
        store.selectionData = try? JSONEncoder().encode(selection)
        applyShields()
    }

    func applyShields() {
        guard isAuthorized else { return }

        settings.shield.applications =
            selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
        settings.shield.applicationCategories =
            selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens)
        settings.shield.webDomains =
            selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
        settings.shield.webDomainCategories =
            selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens)

        // Also block known gambling sites by name, in Safari and in-app browsers.
        settings.webContent.blockedByFilter =
            .specific(Set(GamblingDomains.all.map { WebDomain(domain: $0) }))
    }

    /// Removes every block. Should sit behind a cooling-off period in the real app.
    func removeAllShields() {
        settings.clearAllSettings()
    }
}
