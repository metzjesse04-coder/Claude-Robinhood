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

    /// Plaid transfers are switched on for this server.
    var transfersAvailable: Bool { autosave?.available == true }
    /// Everything set up: a vault, a checking account to save from, and the
    /// user's one-time approval. After this, saving is a single tap.
    var isReady: Bool { autosaveOn }
    /// The vault exists, transfers are offered, but setup isn't finished.
    var needsFinishing: Bool { vault?.account != nil && transfersAvailable && !isReady }
    /// The checking account saves come from.
    var fromAccount: BankAccount? {
        guard let id = autosave?.fromAccount?.id else { return nil }
        return accounts.first { $0.id == id }
    }
    var oneTimeMinCents: Int { autosave?.oneTimeMinCents ?? 1_000 }

    /// Each save of at least `oneTimeMinCents` moves right away; smaller ones,
    /// or all of them if this is off, go in the weekly transfer.
    @Published var moveRightAway: Bool = UserDefaults.standard.object(forKey: "vault.moveRightAway") as? Bool ?? true {
        didSet { UserDefaults.standard.set(moveRightAway, forKey: "vault.moveRightAway") }
    }

    /// Whether a save of this size moves now (true) or with the weekly transfer.
    func movesNow(cents: Int) -> Bool { isReady && moveRightAway && cents >= oneTimeMinCents }

    /// Money left the vault and the user hasn't been asked about it yet.
    var newWithdrawal: VaultSummary.Withdrawal? {
        guard let out = vault?.lastWithdrawal, out.isNew == true else { return nil }
        return out
    }

    func markWithdrawalSeen() async {
        try? await api.markVaultWithdrawalSeen()
        if let fresh = try? await api.sync() { vault = fresh }
    }

    /// One save: moved now with Plaid, or queued for this week's Plaid transfer.
    /// Without a ready vault, nothing is sent (the app counts it locally).
    func save(cents: Int) async -> MoveNowResult? {
        guard isReady else { return nil }
        if movesNow(cents: cents), let from = fromAccount {
            return await moveNow(cents: cents, from: from, legalName: nil)
        }
        await recordRedirect(cents: cents)
        return nil
    }

    /// Saves and moves the money now from the chosen checking account. Nil if it
    /// couldn't reach the server.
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
    static let autosaveConsentVersion = "2026-12-29"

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
