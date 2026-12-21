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

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()
    private let decoder = JSONDecoder()

    // MARK: Endpoints

    func createLinkToken() async throws -> String {
        struct Response: Decodable { let linkToken: String }
        let response: Response = try await send("POST", "/v1/plaid/link-token")
        return response.linkToken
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

    // MARK: Plumbing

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
        return try decoder.decode(T.self, from: data)
    }

    private static let tokenKey = "redirect.apiToken"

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
