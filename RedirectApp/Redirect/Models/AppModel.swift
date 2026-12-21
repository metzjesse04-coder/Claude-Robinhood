import Foundation

enum Plan: String, CaseIterable {
    case free, premium
}

/// App-wide state: savings balance, projection settings, and whether the
/// intercept screen should be showing.
@MainActor
final class AppModel: ObservableObject {

    @Published var hasOnboarded: Bool {
        didSet { store.hasOnboarded = hasOnboarded }
    }
    @Published var plan: Plan {
        didSet { store.planRawValue = plan.rawValue }
    }
    @Published private(set) var balanceCents: Int
    @Published private(set) var redirects: Int

    // Projection controls (dashboard).
    @Published var weeklyDollars: Double = 50
    @Published var years: Double = 40
    @Published var ratePercent: Double = 7

    @Published var showIntercept = false

    private let store: SharedStore
    private let savings: SavingsService

    init(store: SharedStore = .shared, savings: SavingsService = MockSavingsService()) {
        self.store = store
        self.savings = savings
        self.hasOnboarded = store.hasOnboarded
        self.plan = Plan(rawValue: store.planRawValue ?? "") ?? .free
        self.balanceCents = store.balanceCents
        self.redirects = store.redirects
    }

    // MARK: Derived values

    var streakDays: Int { store.streakDays }
    var balance: Double { Double(balanceCents) / 100 }
    var yearsInt: Int { Int(years.rounded()) }
    var monthly: Double { Projection.monthlyContribution(fromWeekly: weeklyDollars) }

    var projectedTotal: Double {
        Projection.futureValue(principal: balance, monthlyContribution: monthly,
                               annualRatePercent: ratePercent, years: yearsInt)
    }

    var projectedContributed: Double {
        Projection.contributed(principal: balance, monthlyContribution: monthly, years: yearsInt)
    }

    var chartPoints: [Projection.Point] {
        Projection.points(principal: balance, weekly: weeklyDollars,
                          annualRatePercent: ratePercent, years: yearsInt)
    }

    func futureValue(ofOneTime dollars: Double) -> Double {
        Projection.futureValue(ofOneTime: dollars, annualRatePercent: ratePercent, years: yearsInt)
    }

    // MARK: Actions

    func completeOnboarding() {
        if store.streakStart == nil { store.streakStart = Date() }
        hasOnboarded = true
    }

    /// Moves money into the emergency fund (mocked until a bank partner is wired up).
    func redirect(cents: Int) async throws {
        try await savings.transferToSavings(cents: cents)
        balanceCents += cents
        redirects += 1
        store.balanceCents = balanceCents
        store.redirects = redirects
    }

    /// Opens the intercept screen if the shield asked for it in the last 15 minutes.
    func checkPendingIntercept() {
        guard let requested = store.pendingIntercept else { return }
        store.pendingIntercept = nil
        if Date().timeIntervalSince(requested) < 15 * 60 {
            showIntercept = true
        }
    }
}
