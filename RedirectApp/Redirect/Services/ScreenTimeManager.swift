import FamilyControls
import UIKit
import ManagedSettings
import Foundation
import UserNotifications

/// Wraps Apple's Screen Time APIs: permission, the user's chosen apps, and shields.
@MainActor
final class ScreenTimeManager: ObservableObject {

    @Published var selection = FamilyActivitySelection()
    @Published private(set) var isAuthorized = false
    @Published var lastError: String?
    /// Whether Redirect may show notifications. The shield's "Save it in Redirect"
    /// button reaches the app through one, so without it that button does nothing.
    @Published private(set) var alertsAllowed = true
    /// Blocks the common betting websites by name, in Safari and in-app browsers.
    /// Off until the user turns it on; picked apps are handled separately.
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
        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            alertsAllowed = settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional
                || settings.authorizationStatus == .ephemeral
        }
    }

    /// Asks for notifications, or opens Settings if the user said no before.
    func fixAlerts() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            await RedirectNotifications.requestPermission()
        } else if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            await UIApplication.shared.open(url)
        }
        refreshStatus()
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

        // Strict mode: block known betting sites by name, in Safari and in-app browsers.
        settings.webContent.blockedByFilter = strictMode
            ? .specific(Set(GamblingDomains.all.map { WebDomain(domain: $0) }))
            : nil

        // Earlier test builds used an App Store age limit for strict mode; always clear it.
        settings.appStore.maximumRating = nil

        // Block downloads: no new or re-downloaded apps until it's turned off.
        settings.application.denyAppInstallation = blockDownloads ? true : nil
    }

    /// Everything Redirect blocks right now, in words.
    var protectionSummary: String {
        var parts: [String] = []
        let apps = selection.applicationTokens.count + selection.categoryTokens.count
        if apps > 0 { parts.append("\(apps) app\(apps == 1 ? "" : "s")") }
        let sites = (strictMode ? GamblingDomains.all.count : 0) + selection.webDomainTokens.count
        if sites > 0 { parts.append("\(sites) betting site\(sites == 1 ? "" : "s")") }
        if blockDownloads { parts.append("app downloads") }
        return parts.isEmpty ? "Nothing picked yet" : parts.joined(separator: " · ")
    }

    /// Removes every block. Should sit behind a cooling-off period in the real app.
    func removeAllShields() {
        settings.clearAllSettings()
    }
}
