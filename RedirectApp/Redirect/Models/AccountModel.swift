import AuthenticationServices
import CryptoKit
import Foundation

/// The user's Redirect account: Sign in with Apple or an email code. Optional;
/// it saves progress so it comes back on a new phone or after reinstalling.
@MainActor
final class AccountModel: ObservableObject {
    @Published private(set) var account: Account?
    @Published private(set) var emailAvailable = false
    @Published private(set) var isBusy = false
    @Published var errorMessage: String?
    /// Set after signing in to an account that already existed.
    @Published private(set) var restoredAccount = false

    private let api = RedirectAPI.shared
    /// The raw nonce for the Apple request in flight (Apple gets its SHA-256).
    private var appleNonce: String?

    var isAvailable: Bool { RedirectAPI.isConfigured }
    var isSignedIn: Bool { account?.signedIn == true }
    /// What to show for "Signed in as …".
    var displayName: String {
        guard let account, account.signedIn else { return "" }
        if let email = account.email {
            return email.hasSuffix("privaterelay.appleid.com") ? "Apple ID (email hidden)" : email
        }
        return account.providers.contains("apple") ? "Apple ID" : "Your account"
    }

    /// Loads the account, if this phone has one, and which sign-in options exist.
    func refresh() async {
        guard isAvailable else { return }
        if let options = try? await api.authOptions() { emailAvailable = options.email }
        guard RedirectAPI.hasAccount else { account = nil; return }
        account = try? await api.account()
    }

    // MARK: Sign in with Apple

    /// Fills in the Apple request: just the email, and a fresh nonce.
    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        appleNonce = nonce
        request.requestedScopes = [.email]
        request.nonce = Self.sha256(nonce)
    }

    /// Finishes Sign in with Apple. Returns the saved progress if an existing account came back.
    func completeApple(_ result: Result<ASAuthorization, Error>) async -> Progress?? {
        switch result {
        case let .failure(error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                errorMessage = "Apple sign-in didn't finish. Please try again."
            }
            return nil
        case let .success(authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let data = credential.identityToken,
                  let token = String(data: data, encoding: .utf8),
                  let nonce = appleNonce else {
                errorMessage = "Apple sign-in didn't finish. Please try again."
                return nil
            }
            return await run { try await self.api.signInWithApple(identityToken: token, nonce: nonce) }
        }
    }

    // MARK: Email

    /// Sends a six-digit code. True if it was sent.
    func sendCode(to email: String) async -> Bool {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            try await api.startEmailSignIn(email: email)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func verify(email: String, code: String) async -> Progress?? {
        await run { try await self.api.verifyEmail(email: email, code: code) }
    }

    // MARK: Sign out and backup

    func signOut() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await api.signOut()
            account = nil
            restoredAccount = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Backs up the streak and saves (only for signed-in accounts).
    func backUp(_ progress: Progress) {
        guard isSignedIn else { return }
        Task { try? await api.saveProgress(progress) }
    }

    /// After "Delete my data": forget the account here too.
    func forget() {
        account = nil
        restoredAccount = false
    }

    // MARK: Helpers

    /// Runs a sign-in call. Nil on failure; .some(progress) on success, where the
    /// inner value is the progress to restore if an existing account came back.
    private func run(_ call: @escaping () async throws -> SignInResult) async -> Progress?? {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            let result = try await call()
            account = result.account
            restoredAccount = result.restored
            return .some(result.restored ? result.progress : nil)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private static func randomNonce(length: Int = 32) -> String {
        let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in chars.randomElement(using: &generator)! })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
