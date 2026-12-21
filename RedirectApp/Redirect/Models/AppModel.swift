import Foundation

/// App-wide state: savings balance, projection settings, and whether the
/// intercept screen should be showing.
@MainActor
final class AppModel: ObservableObject {

    @Published var hasOnboarded: Bool {
        didSet { store.hasOnboarded = hasOnboarded }
    }
    @Published private(set) var balanceCents: Int
    @Published private(set) var redirects: Int

    /// Every transfer into the fund; the projection follows these automatically.
    @Published private(set) var deposits: [Deposit]

    // Projection controls (dashboard).
    /// Off: project at the pace they're actually saving. On: "what if I add more".
    @Published var whatIfEnabled = false {
        didSet {
            if whatIfEnabled && !whatIfTouched {
                whatIfWeekly = Self.suggestedWhatIf(pace: baselineWeekly)
            }
        }
    }
    @Published var whatIfWeekly: Double = 50 {
        didSet { whatIfTouched = true }
    }
    private var whatIfTouched = false
    /// What they used to bet in a typical week, if they told us. Fills the
    /// projection before there's any real saving history.
    @Published var betEstimateWeekly: Double? {
        didSet { UserDefaults.standard.set(betEstimateWeekly, forKey: "betEstimateWeekly") }
    }
    @Published var years: Double = 40
    @Published var ratePercent: Double = 7

    @Published var showIntercept = false

    private let store: SharedStore
    private let savings: SavingsService

    init(store: SharedStore = .shared, savings: SavingsService = MockSavingsService()) {
        self.store = store
        self.savings = savings
        self.hasOnboarded = store.hasOnboarded
        self.balanceCents = store.balanceCents
        self.redirects = store.redirects
        // Balances saved before deposits were tracked count as one deposit.
        if store.deposits.isEmpty && store.balanceCents > 0 {
            store.deposits = [Deposit(date: store.streakStart ?? Date(), cents: store.balanceCents)]
        }
        self.deposits = store.deposits
        self.betEstimateWeekly = UserDefaults.standard.object(forKey: "betEstimateWeekly") as? Double
    }

    // MARK: Derived values

    var streakDays: Int { store.streakDays }
    /// The linked vault's real balance, when there is one (set by RootView).
    @Published var vaultBalanceCents: Int?

    /// Starting point for projections: the real vault balance if linked, else what's been redirected here.
    var balance: Double { Double(vaultBalanceCents ?? balanceCents) / 100 }
    var yearsInt: Int { Int(years.rounded()) }
    /// What they've actually been redirecting per week lately.
    var pace: Projection.Pace { Projection.weeklyPace(deposits: deposits) }

    /// True until they've saved something, while we use what they told us they used to bet.
    var usingBetEstimate: Bool { pace.weekly == 0 && betEstimateWeekly != nil }

    /// Their real pace once they've saved; before that, what they used to bet.
    var baselineWeekly: Double { pace.weekly > 0 ? pace.weekly : (betEstimateWeekly ?? 0) }

    /// Nothing to project yet: no savings history and no estimate.
    var needsBetEstimate: Bool { pace.weekly == 0 && betEstimateWeekly == nil }

    /// The weekly amount the projection uses right now.
    var weeklyDollars: Double { whatIfEnabled ? whatIfWeekly : baselineWeekly }

    /// Year-by-year projection for the chart (year 0 = today).
    var chartPoints: [Projection.Point] {
        Projection.yearly(principal: balance, weekly: weeklyDollars,
                          annualRatePercent: ratePercent, years: yearsInt)
    }

    /// The same projection at their real pace, drawn for comparison in what-if mode.
    var pacePoints: [Projection.Point] {
        Projection.yearly(principal: balance, weekly: baselineWeekly,
                          annualRatePercent: ratePercent, years: yearsInt)
    }

    /// A round "a bit more than now" starting point for the what-if stepper.
    nonisolated static func suggestedWhatIf(pace: Double) -> Double {
        min(500, max(10, (pace / 5).rounded(.up) * 5 + 10))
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
        deposits.append(Deposit(date: Date(), cents: cents))
        store.deposits = deposits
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
