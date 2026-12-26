import Foundation
import NetworkExtension

/// The three automatic layers of protection beyond Screen Time:
/// - Betting Blocker: a DNS setting that stops betting apps and sites reaching
///   their servers, with nothing to pick.
/// - Bank watch: gambling payments spotted in linked bank accounts, and a
///   bet-free streak checked against them.
/// - Support partners: someone the user trusts, told when protection goes off.
@MainActor
final class ProtectModel: ObservableObject {
    // Betting Blocker
    /// The DNS setting is saved on the phone (the user still has to switch it on in Settings).
    @Published private(set) var blockerInstalled = false
    /// On in iOS Settings, so the phone is using it.
    @Published private(set) var blockerOn = false
    // Bank watch
    @Published private(set) var bankWatch: BankWatch?
    // Partners
    @Published private(set) var partners: [Partner] = []
    @Published private(set) var maxPartners = 3

    @Published private(set) var isBusy = false
    @Published var errorMessage: String?

    private let api = RedirectAPI.shared
    var isAvailable: Bool { RedirectAPI.isConfigured }

    /// Newest betting payments the user hasn't seen yet.
    var newCharges: [BankWatch.Charge] { bankWatch?.charges?.filter(\.isNew) ?? [] }
    var watchingBank: Bool { bankWatch?.watching == true }

    func refresh() async {
        await refreshBlocker()
        guard isAvailable, RedirectAPI.hasAccount else { return }
        async let watch = try? api.bankWatch()
        async let list = try? api.partners()
        if let w = await watch { bankWatch = w }
        if let l = await list {
            partners = l.partners
            maxPartners = l.max
        }
    }

    // MARK: Betting Blocker

    func refreshBlocker() async {
        let manager = NEDNSSettingsManager.shared()
        do {
            try await manager.loadFromPreferences()
            blockerInstalled = manager.dnsSettings != nil
            blockerOn = blockerInstalled && manager.isEnabled
        } catch {
            blockerInstalled = false
            blockerOn = false
        }
    }

    /// Saves the Betting Blocker's DNS setting. iOS then asks the user to switch
    /// it on in Settings › General › VPN & Device Management › DNS.
    func installBlocker() async -> Bool {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            let info = try await api.blocker()
            guard let url = URL(string: info.url) else { throw URLError(.badURL) }
            let manager = NEDNSSettingsManager.shared()
            try await manager.loadFromPreferences()
            let settings = NEDNSOverHTTPSSettings(servers: [])
            settings.serverURL = url
            manager.dnsSettings = settings
            manager.localizedDescription = "Redirect Betting Blocker"
            try await manager.saveToPreferences()
            await refreshBlocker()
            return true
        } catch {
            errorMessage = "The Betting Blocker couldn't be set up. Check your connection and try again."
            return false
        }
    }

    func removeBlocker() async {
        let manager = NEDNSSettingsManager.shared()
        try? await manager.loadFromPreferences()
        try? await manager.removeFromPreferences()
        await refreshBlocker()
    }

    // MARK: Bank watch

    func markChargesSeen() async {
        try? await api.markBankWatchSeen()
        if let fresh = try? await api.bankWatch() { bankWatch = fresh }
    }

    // MARK: Partners

    /// Makes a private invite link to send. Nil if it couldn't be made.
    func invite(yourName: String, partnerName: String) async -> PartnerInvite? {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            let invite = try await api.invitePartner(yourName: yourName, partnerName: partnerName)
            if let l = try? await api.partners() { partners = l.partners }
            return invite
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func remove(_ partner: Partner) async {
        do {
            try await api.removePartner(id: partner.id)
            partners.removeAll { $0.id == partner.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Check-ins

    /// Tells the server what's on, so partners hear if protection is turned off.
    /// Only sent once there's something worth reporting (an account with a partner).
    func checkIn(access: Bool, apps: Bool, alerts: Bool, streakDays: Int) {
        guard isAvailable, RedirectAPI.hasAccount else { return }
        let protection = ["access": access, "apps": apps, "blocker": blockerOn, "alerts": alerts]
        Task { try? await api.reportStatus(protection, streakDays: streakDays, appVersion: ContactView.appVersion) }
    }

    /// After "Delete my data".
    func forget() async {
        await removeBlocker()
        bankWatch = nil
        partners = []
    }

    /// "12 Dec" from "2026-12-12".
    static func dayText(_ isoDay: String) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: isoDay) else { return isoDay }
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("MMMd")
        return f.string(from: date)
    }
}
