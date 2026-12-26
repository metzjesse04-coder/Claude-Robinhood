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
            updateProtectionReminder()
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
        updateProtectionReminder()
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

    // MARK: Protection checklist

    enum Step: String, CaseIterable, Identifiable {
        case access, apps, blocker, alerts
        var id: String { rawValue }

        var title: String {
            switch self {
            case .access: return "Allow Screen Time access"
            case .apps: return "Block your betting apps"
            case .blocker: return "Turn on the Betting Blocker"
            case .alerts: return "Turn on alerts"
            }
        }

        var why: String {
            switch self {
            case .access: return "Redirect can't step in without it."
            case .apps: return "So opening one shows Redirect instead."
            case .blocker: return "Stops betting apps and sites everywhere, with nothing to pick."
            case .alerts: return "The \"Save it in Redirect\" button needs them."
            }
        }

        var action: String {
            switch self {
            case .access: return "Allow"
            case .apps: return "Choose apps"
            case .blocker: return "Set up"
            case .alerts: return "Turn on"
            }
        }
    }

    func isDone(_ step: Step) -> Bool {
        switch step {
        case .access: return isAuthorized
        case .apps: return isAuthorized && blockedItemCount > 0
        case .blocker: return blockerOn
        case .alerts: return alertsAllowed
        }
    }

    var stepsDone: Int { Step.allCases.filter(isDone).count }
    var fullyProtected: Bool { stepsDone == Step.allCases.count }
    var nextStep: Step? { Step.allCases.first { !isDone($0) } }

    /// Whether the Betting Blocker is on (set from ProtectModel).
    @Published var blockerOn = false

    /// Does a step directly where it can. Returns false for `.apps` (the picker)
    /// and `.blocker` (its setup screen), which need a screen of their own.
    func complete(_ step: Step) async -> Bool {
        switch step {
        case .access: await requestAuthorization()
        case .alerts: await fixAlerts()
        case .apps, .blocker: return false
        }
        return true
    }

    /// A nudge tomorrow evening if nothing is blocked yet; cancelled once something is.
    func updateProtectionReminder() {
        let id = "protection-reminder"
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard !(isAuthorized && blockedItemCount > 0), store.hasOnboarded || isAuthorized else { return }
        let content = UNMutableNotificationContent()
        content.title = "You're not protected yet"
        content.body = "Take 30 seconds to block your betting apps, so Redirect can step in when an urge hits."
        content.sound = .default
        var when = DateComponents()
        when.hour = 19
        when.minute = 0
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let day = Calendar.current.dateComponents([.year, .month, .day], from: tomorrow)
        when.year = day.year; when.month = day.month; when.day = day.day
        center.add(UNNotificationRequest(identifier: id, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
    }

    /// Removes every block. Should sit behind a cooling-off period in the real app.
    func removeAllShields() {
        settings.clearAllSettings()
    }
}
