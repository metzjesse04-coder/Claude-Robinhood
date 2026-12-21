import Foundation

/// Moves money from the user's checking account into their emergency fund.
///
/// The real implementation belongs on your server, not in the app: the app asks
/// the server to start a transfer, and the server calls your bank partner
/// (e.g. Plaid Transfer, Dwolla, or a banking-as-a-service provider). Never put
/// bank API keys in the iOS app.
protocol SavingsService {
    func transferToSavings(cents: Int) async throws
}

enum SavingsError: LocalizedError {
    case invalidAmount

    var errorDescription: String? {
        switch self {
        case .invalidAmount: return "Enter an amount greater than $0."
        }
    }
}

/// Stand-in used until the backend exists. Pretends the transfer succeeded.
struct MockSavingsService: SavingsService {
    func transferToSavings(cents: Int) async throws {
        guard cents > 0 else { throw SavingsError.invalidAmount }
        try await Task.sleep(nanoseconds: 600_000_000)
    }
}
