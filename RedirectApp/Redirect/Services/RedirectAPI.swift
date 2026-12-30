import Foundation
import Security

// MARK: - What the backend returns

struct VaultSummary: Codable, Equatable {
    struct Account: Codable, Equatable {
        let id: String
        let name: String
        let mask: String?
        let subtype: String?
    }
    struct Withdrawal: Codable, Equatable {
        let amountCents: Int
        let date: String
        /// Not yet seen in the app (missing from older servers).
        let isNew: Bool?
    }

    let mode: String
    let account: Account?
    let balanceCents: Int?
    let balanceAsOf: String?
    /// Redirects the user still needs to move into the vault.
    let awaitingTransferCents: Int
    /// Redirects covered by deposits that reached the vault.
    let redirectedCents: Int
    let lastWithdrawal: Withdrawal?
    /// Automatic saving (missing from older servers).
    let autosave: Autosave?
}

/// Automatic saving: once a week, the week's saves move from checking to the vault.
struct Autosave: Codable, Equatable {
    struct Account: Codable, Equatable {
        let id: String
        let name: String
        let mask: String?
        var label: String { mask.map { "\(name) ••\($0)" } ?? name }
    }
    struct Sweep: Codable, Equatable {
        let amountCents: Int
        let status: String
        let note: String?
        let date: String
        let kind: String?
    }

    /// The server can move money (a payments provider is set up).
    let available: Bool
    /// Test system only: "Run this week's transfer now" is allowed.
    let canRunNow: Bool?
    /// Smallest one-time "Move it now" transfer.
    let oneTimeMinCents: Int?
    /// The server already has the account holder's name.
    let hasLegalName: Bool?
    let enabled: Bool
    let consentVersion: String
    let fromAccount: Account?
    let nextSweepAt: String
    /// Saved this week; moves at `nextSweepAt`.
    let queuedCents: Int
    /// Already on its way to the vault.
    let inTransitCents: Int
    let lastSweep: Sweep?

    var nextSweepDate: Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: nextSweepAt) ?? ISO8601DateFormatter().date(from: nextSweepAt)
    }

    /// "Friday, Dec 25"
    var nextSweepText: String {
        guard let date = nextSweepDate else { return "soon" }
        if Calendar.current.isDateInToday(date) { return "later today" }
        if Calendar.current.isDateInTomorrow(date) { return "tomorrow" }
        return "on " + date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

/// The signed-in state of this phone's account.
struct Account: Codable, Equatable {
    let userId: String
    let signedIn: Bool
    let email: String?
    let providers: [String]
}

/// The result of signing in. `token` is set when the phone switched to an existing account.
struct SignInResult: Codable {
    let userId: String
    let signedIn: Bool
    let email: String?
    let providers: [String]
    let token: String?
    let restored: Bool
    let progress: Progress?

    var account: Account { Account(userId: userId, signedIn: signedIn, email: email, providers: providers) }
}

/// The streak and saves kept on the phone, backed up for signed-in accounts.
struct Progress: Codable, Equatable {
    struct Save: Codable, Equatable {
        let date: String
        let cents: Int
    }
    struct Goal: Codable, Equatable {
        let name: String
        let cents: Int
    }
    struct UrgeEntry: Codable, Equatable {
        let date: String
        let trigger: String?
        let outcome: String
    }
    let streakStart: String?
    let bestStreakDays: Int
    let balanceCents: Int
    let redirects: Int
    let deposits: [Save]
    // Added later; optional so older backups still decode.
    var reasons: [String]? = nil
    var goal: Goal? = nil
    var urges: [UrgeEntry]? = nil
}

struct AuthOptions: Codable {
    let apple: Bool
    let email: Bool
}

/// Gambling payments found in linked bank accounts, and a bank-checked streak.
struct BankWatch: Codable, Equatable {
    struct Charge: Codable, Equatable, Identifiable {
        let id: String
        let date: String
        let amountCents: Int
        let merchant: String
        let isNew: Bool
    }
    let watching: Bool
    var accountsWatched: Int? = nil
    var lastChargeDate: String? = nil
    var betFreeSince: String? = nil
    var betFreeDays: Int? = nil
    var spend30dCents: Int? = nil
    var spend365dCents: Int? = nil
    var newCharges: Int? = nil
    var charges: [Charge]? = nil
    /// Only a savings account is linked, which can't show betting.
    var needsSpendingAccount: Bool? = nil
    /// False for the first minutes after linking, while the bank history loads.
    var historyReady: Bool? = nil
}

struct Partner: Codable, Equatable, Identifiable {
    let id: String
    let partnerName: String
    let userName: String
    let accepted: Bool
    let emailAlerts: Bool
}

struct PartnerList: Codable {
    let partners: [Partner]
    let max: Int
}

struct PartnerInvite: Codable {
    let id: String
    let partnerName: String
    let url: String
}

struct BlockerInfo: Codable {
    let url: String
    let lastUsedAt: String?
}

/// The result of "Move it now".
struct MoveNowResult: Codable, Equatable {
    let amountCents: Int
    let fromAccount: Autosave.Account
    /// on_its_way, completed (test system) or declined.
    let status: String
    let message: String?
    let autosave: Autosave
}

struct BankAccount: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let mask: String?
    let type: String
    let subtype: String?
    let currentCents: Int?
    let availableCents: Int?
    let isVault: Bool
    /// Linked so Redirect can move money from it (missing from older servers).
    var canMoveMoney: Bool? = nil

    var canBeVault: Bool { type == "depository" }
    var isSavings: Bool { subtype == "savings" || subtype == "money market" || subtype == "cd" }
    var label: String { mask.map { "\(name) ••\($0)" } ?? name }
}

struct RedirectEntry: Codable {
    let id: String
    let kind: String
    let amountCents: Int
    let status: String
}

enum RedirectAPIError: LocalizedError {
    case notConfigured
    case server(status: Int, message: String?)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Bank linking isn't set up in this build yet."
        case let .server(status, message):
            return message ?? "Something went wrong (\(status)). Please try again."
        }
    }
}

// MARK: - Client

/// Talks to the Redirect backend. The app never holds bank keys: it only gets a
/// one-time Plaid Link token from the server and hands back Plaid's public token.
actor RedirectAPI {
    static let shared = RedirectAPI()

    /// From the REDIRECT_API_URL build setting (Info.plist key RedirectAPIURL).
    nonisolated static let baseURL: URL? = {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "RedirectAPIURL") as? String,
              !raw.trimmingCharacters(in: .whitespaces).isEmpty,
              let url = URL(string: raw.trimmingCharacters(in: .whitespaces)),
              url.scheme == "https" || url.host == "localhost"
        else { return nil }
        return url
    }()

    nonisolated static var isConfigured: Bool { baseURL != nil }

    /// This install has an account on the server (it has talked to it before).
    nonisolated static var hasAccount: Bool { Keychain.read(tokenKey) != nil }

    /// The privacy policy, served by the backend.
    nonisolated static var privacyURL: URL? { baseURL?.appendingPathComponent("privacy") }

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()
    private let decoder = JSONDecoder()

    // MARK: Endpoints

    /// `forAutosave`: asks the bank for transfer permission and shows only checking and savings.
    func createLinkToken(forAutosave: Bool = false) async throws -> String {
        struct Response: Decodable { let linkToken: String }
        let response: Response = try await send("POST", "/v1/plaid/link-token",
                                                body: ["purpose": forAutosave ? "autosave" : "general"])
        return response.linkToken
    }

    func enableAutosave(fromAccountId: String, legalName: String, consentVersion: String) async throws -> Autosave {
        try await send("PUT", "/v1/autosave", body: [
            "enabled": true, "fromAccountId": fromAccountId,
            "legalName": legalName, "consentVersion": consentVersion,
        ])
    }

    func disableAutosave() async throws -> Autosave {
        try await send("PUT", "/v1/autosave", body: ["enabled": false])
    }

    /// Records a save and moves it right away from checking to the vault (one transfer).
    func moveNow(cents: Int, fromAccountId: String, legalName: String?, consentVersion: String,
                 idempotencyKey: String) async throws -> MoveNowResult {
        var body: [String: Any] = [
            "amountCents": cents, "fromAccountId": fromAccountId,
            "consentVersion": consentVersion, "idempotencyKey": idempotencyKey,
        ]
        if let legalName, !legalName.isEmpty { body["legalName"] = legalName }
        return try await send("POST", "/v1/transfers/move-now", body: body)
    }

    /// Test system only: runs this week's transfer now.
    func runSweepNow() async throws -> Autosave {
        try await send("POST", "/v1/autosave/run-now")
    }

    func exchange(publicToken: String) async throws -> [BankAccount] {
        struct Response: Decodable { let accounts: [BankAccount] }
        let response: Response = try await send("POST", "/v1/plaid/exchange", body: ["publicToken": publicToken])
        return response.accounts
    }

    func accounts() async throws -> [BankAccount] {
        struct Response: Decodable { let accounts: [BankAccount] }
        let response: Response = try await send("GET", "/v1/accounts")
        return response.accounts
    }

    func setVault(accountId: String) async throws -> VaultSummary {
        try await send("PUT", "/v1/vault/account", body: ["accountId": accountId])
    }

    /// Pulls the latest balances and transactions, then returns the vault.
    func sync() async throws -> VaultSummary {
        try await send("POST", "/v1/sync")
    }

    func recordRedirect(cents: Int, idempotencyKey: String) async throws -> RedirectEntry {
        try await send("POST", "/v1/transfers/redirect",
                       body: ["amountCents": cents, "idempotencyKey": idempotencyKey])
    }

    // MARK: Bank watch, check-ins, partners, Betting Blocker

    func bankWatch() async throws -> BankWatch { try await send("GET", "/v1/bank-watch") }

    func markBankWatchSeen() async throws {
        let _: Empty = try await send("POST", "/v1/bank-watch/seen")
    }

    func markVaultWithdrawalSeen() async throws {
        let _: Empty = try await send("POST", "/v1/vault/withdrawal-seen")
    }

    /// A 24-hour cooling-off started: support partners hear about it now.
    func startCoolingOff(_ what: String) async throws {
        let _: Empty = try await send("POST", "/v1/cooling-off", body: ["what": what])
    }

    func reportStatus(_ protection: [String: Bool], streakDays: Int, appVersion: String) async throws {
        let _: Empty = try await send("POST", "/v1/status", body: [
            "protection": protection, "streakDays": streakDays, "appVersion": appVersion,
        ])
    }

    func partners() async throws -> PartnerList { try await send("GET", "/v1/partners") }

    func invitePartner(yourName: String, partnerName: String) async throws -> PartnerInvite {
        try await send("POST", "/v1/partners", body: ["yourName": yourName, "partnerName": partnerName])
    }

    func removePartner(id: String) async throws {
        let _: Empty = try await send("DELETE", "/v1/partners/\(id)")
    }

    func blocker() async throws -> BlockerInfo { try await send("GET", "/v1/blocker") }

    // MARK: Support

    func sendSupportMessage(_ message: String, replyEmail: String?, appVersion: String) async throws {
        struct Sent: Decodable { let sent: Bool }
        var body: [String: Any] = ["message": message, "appVersion": appVersion]
        if let replyEmail, !replyEmail.isEmpty { body["replyEmail"] = replyEmail }
        let _: Sent = try await send("POST", "/v1/support", body: body)
    }

    // MARK: Accounts

    func authOptions() async throws -> AuthOptions { try await send("GET", "/v1/auth/options") }

    func account() async throws -> Account { try await send("GET", "/v1/me") }

    func signInWithApple(identityToken: String, nonce: String) async throws -> SignInResult {
        let result: SignInResult = try await send("POST", "/v1/auth/apple",
                                                  body: ["identityToken": identityToken, "nonce": nonce])
        adopt(result)
        return result
    }

    func startEmailSignIn(email: String) async throws {
        struct Sent: Decodable { let sent: Bool }
        let _: Sent = try await send("POST", "/v1/auth/email/start", body: ["email": email])
    }

    func verifyEmail(email: String, code: String) async throws -> SignInResult {
        let result: SignInResult = try await send("POST", "/v1/auth/email/verify", body: ["email": email, "code": code])
        adopt(result)
        return result
    }

    /// Signs this phone out; next time it starts a fresh anonymous account.
    func signOut() async throws {
        guard Self.hasAccount else { return }
        let _: Empty = try await send("POST", "/v1/auth/sign-out")
        Keychain.delete(Self.tokenKey)
    }

    func saveProgress(_ progress: Progress) async throws {
        struct Saved: Decodable {}
        let data = try JSONEncoder().encode(progress)
        let body = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let _: Saved = try await send("PUT", "/v1/me/progress", body: body)
    }

    /// Signing in to an existing account hands this phone a new token for it.
    private func adopt(_ result: SignInResult) {
        if let token = result.token { Keychain.save(token, for: Self.tokenKey) }
    }

    /// Deletes the account on the server and revokes every bank connection.
    func deleteAccount() async throws {
        guard Self.hasAccount else { return }
        let _: Empty = try await send("DELETE", "/v1/me")
        Keychain.delete(Self.tokenKey)
    }

    // MARK: Plumbing

    /// For endpoints that answer with no body (204).
    private struct Empty: Decodable {}

    private func send<T: Decodable>(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> T {
        guard let base = Self.baseURL else { throw RedirectAPIError.notConfigured }
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if status == 401 { Keychain.delete(Self.tokenKey) } // stale token: get a new one next time
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
            throw RedirectAPIError.server(status: status, message: message)
        }
        if data.isEmpty, let empty = Empty() as? T { return empty }
        return try decoder.decode(T.self, from: data)
    }

    nonisolated private static let tokenKey = "redirect.apiToken"

    /// This install's API token, created on first use and kept in the Keychain.
    private func token() async throws -> String {
        if let saved = Keychain.read(Self.tokenKey) { return saved }
        guard let base = Self.baseURL else { throw RedirectAPIError.notConfigured }
        var request = URLRequest(url: base.appendingPathComponent("/v1/users"))
        request.httpMethod = "POST"
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 201 else { throw RedirectAPIError.server(status: status, message: nil) }
        struct Created: Decodable { let token: String }
        let token = try decoder.decode(Created.self, from: data).token
        Keychain.save(token, for: Self.tokenKey)
        return token
    }
}

/// Minimal Keychain storage for the API token (only on this device, after first unlock).
enum Keychain {
    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.jessemetz.redirect",
         kSecAttrAccount as String: key]
    }

    static func save(_ value: String, for key: String) {
        delete(key)
        var item = query(key)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func read(_ key: String) -> String? {
        var item = query(key)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        SecItemDelete(query(key) as CFDictionary)
    }
}
