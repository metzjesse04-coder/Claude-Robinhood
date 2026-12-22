import Foundation
import LinkKit
import UIKit

/// The Redirect Vault: the user's own savings account, linked with Plaid.
/// Redirect shows its balance and tracks redirects. With automatic saving on,
/// a payments provider moves each week's saves from the user's checking to the
/// vault in one transfer; Redirect itself never holds the money.
@MainActor
final class VaultModel: ObservableObject {
    @Published private(set) var vault: VaultSummary?
    @Published private(set) var accounts: [BankAccount] = []
    @Published private(set) var isBusy = false
    @Published var errorMessage: String?

    /// Plaid's handler must stay alive while Link is on screen.
    private var linkHandler: Handler?
    private let api = RedirectAPI.shared

    var isAvailable: Bool { RedirectAPI.isConfigured }
    var hasLinkedBank: Bool { !accounts.isEmpty }
    var vaultAccount: VaultSummary.Account? { vault?.account }
    /// The vault's real balance, once a vault account is chosen.
    var balanceCents: Int? { vault?.account == nil ? nil : vault?.balanceCents }
    var autosave: Autosave? { vault?.autosave }
    var autosaveOn: Bool { autosave?.enabled == true && vault?.account != nil }
    /// Checking accounts the user could save from (never the vault itself).
    var checkingAccounts: [BankAccount] {
        accounts.filter { $0.subtype == "checking" && !$0.isVault }
    }
    var depositAccounts: [BankAccount] {
        accounts.filter(\.canBeVault).sorted { ($0.isSavings ? 0 : 1, $0.name) < ($1.isSavings ? 0 : 1, $1.name) }
    }

    /// Pulls fresh balances and transactions. Called when the app opens.
    func refresh() async {
        guard isAvailable else { return }
        do {
            vault = try await api.sync()
            accounts = try await api.accounts()
        } catch {
            // Quiet on launch: the app still works offline with what it has.
        }
    }

    /// Opens Plaid Link so the user can sign in to their bank.
    /// `forAutosave`: links a checking account that Redirect may move money from.
    func linkBank(forAutosave: Bool = false) async {
        guard isAvailable, !isBusy else { return }
        isBusy = true
        errorMessage = nil
        do {
            let token = try await api.createLinkToken(forAutosave: forAutosave)
            var configuration = LinkTokenConfiguration(token: token) { [weak self] success in
                Task { await self?.finishLink(publicToken: success.publicToken) }
            }
            configuration.onExit = { [weak self] exit in
                Task { @MainActor in
                    self?.isBusy = false
                    self?.linkHandler = nil
                    if let error = exit.error {
                        self?.errorMessage = "Your bank didn't connect: \(error.displayMessage ?? error.errorMessage)"
                    }
                }
            }
            switch Plaid.create(configuration) {
            case let .success(handler):
                linkHandler = handler
                guard let presenter = Self.topViewController() else {
                    throw RedirectAPIError.server(status: 0, message: "Couldn't open the bank sign-in. Try again.")
                }
                handler.open(presentUsing: .viewController(presenter))
            case let .failure(error):
                throw RedirectAPIError.server(status: 0, message: "Couldn't start bank sign-in: \(error.localizedDescription)")
            }
        } catch {
            errorMessage = error.localizedDescription
            isBusy = false
        }
    }

    private func finishLink(publicToken: String) async {
        defer { isBusy = false; linkHandler = nil }
        do {
            accounts = try await api.exchange(publicToken: publicToken)
            vault = try await api.sync()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func chooseVault(_ account: BankAccount) async {
        isBusy = true
        defer { isBusy = false }
        do {
            vault = try await api.setVault(accountId: account.id)
            accounts = try await api.accounts()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Turns on automatic saving from the chosen checking account.
    func enableAutosave(from account: BankAccount, legalName: String) async -> Bool {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            _ = try await api.enableAutosave(fromAccountId: account.id, legalName: legalName,
                                             consentVersion: Self.autosaveConsentVersion)
            vault = try await api.sync()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func disableAutosave() async {
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await api.disableAutosave()
            vault = try await api.sync()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Whether "Move it now" can be offered: a vault, transfers set up, weekly saving off.
    var canMoveNow: Bool { vault?.account != nil && autosave?.available == true && !autosaveOn }
    var oneTimeMinCents: Int { autosave?.oneTimeMinCents ?? 1_000 }
    var needsLegalName: Bool { autosave?.hasLegalName != true }

    /// Saves and moves the money now from the chosen checking account. Nil if it
    /// couldn't reach the server (the caller falls back to "move it yourself").
    func moveNow(cents: Int, from account: BankAccount, legalName: String?) async -> MoveNowResult? {
        errorMessage = nil
        do {
            let result = try await api.moveNow(cents: cents, fromAccountId: account.id, legalName: legalName,
                                               consentVersion: Self.autosaveConsentVersion,
                                               idempotencyKey: UUID().uuidString)
            if let fresh = try? await api.sync() { vault = fresh }
            return result
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    /// Test system only: runs this week's transfer now.
    func runSweepNow() async {
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await api.runSweepNow()
            vault = try await api.sync()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Deletes the server account and bank connections. False if that failed.
    func deleteAccount() async -> Bool {
        isBusy = true
        defer { isBusy = false }
        do {
            try await api.deleteAccount()
            vault = nil
            accounts = []
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Must match AUTOSAVE_CONSENT_VERSION on the server; bump both when the wording changes.
    static let autosaveConsentVersion = "2026-12-21"

    /// Records a redirect so it shows as "waiting to move" until the deposit lands.
    func recordRedirect(cents: Int) async {
        guard vault?.account != nil else { return }
        do {
            _ = try await api.recordRedirect(cents: cents, idempotencyKey: UUID().uuidString)
            vault = try await api.sync()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func topViewController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
