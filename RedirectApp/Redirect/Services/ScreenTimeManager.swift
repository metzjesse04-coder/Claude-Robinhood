import FamilyControls
import ManagedSettings
import Foundation

/// Wraps Apple's Screen Time APIs: permission, the user's chosen apps, and shields.
@MainActor
final class ScreenTimeManager: ObservableObject {

    @Published var selection = FamilyActivitySelection()
    @Published private(set) var isAuthorized = false
    @Published var lastError: String?
    /// Blocks every app rated for adults. Catches all real-money betting apps,
    /// including ones the user didn't pick, but also other adult-rated apps.
    @Published var strictMode: Bool {
        didSet {
            store.strictMode = strictMode
            applyShields()
        }
    }

    private let settings = ManagedSettingsStore()
    private let store: SharedStore

    /// Turns off App Store installs, so a deleted betting app can't simply be
    /// downloaded again. Updates to installed apps keep working.
    @Published var blockDownloads: Bool {
        didSet {
            store.blockDownloads = blockDownloads
            applyShields()
        }
    }

    init(store: SharedStore = .shared) {
        self.store = store
        self.strictMode = store.strictMode
        self.blockDownloads = store.blockDownloads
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

        // Strict mode: App Store rating limit 12+ (300), which hides 17+ apps
        // and stops them opening. Every real-money gambling app is rated 17+.
        settings.appStore.maximumRating = strictMode ? 300 : nil

        // Block downloads: no new or re-downloaded apps until it's turned off.
        settings.application.denyAppInstallation = blockDownloads ? true : nil
    }

    /// Everything Redirect blocks right now, in words.
    var protectionSummary: String {
        var parts: [String] = []
        let apps = selection.applicationTokens.count + selection.categoryTokens.count
        if apps > 0 { parts.append("\(apps) app\(apps == 1 ? "" : "s")") }
        parts.append("\(GamblingDomains.all.count + selection.webDomainTokens.count) betting sites")
        if strictMode { parts.append("all 17+ apps") }
        if blockDownloads { parts.append("app downloads") }
        return parts.joined(separator: " · ")
    }

    /// Removes every block. Should sit behind a cooling-off period in the real app.
    func removeAllShields() {
        settings.clearAllSettings()
    }
}
