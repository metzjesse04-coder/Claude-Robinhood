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

    /// Why they're quitting, in their own words (shown when an urge hits).
    @Published private(set) var reasons: [String]
    /// What they're saving for.
    @Published private(set) var goal: SavingsGoal?
    /// Urges they've handled, newest last.
    @Published private(set) var urges: [Urge]
    /// A milestone to celebrate now (RootView shows it).
    @Published var milestoneToCelebrate: Milestone?

    /// Days since the last bet (or since setup), and the longest run so far.
    @Published private(set) var streakDays: Int
    @Published private(set) var bestStreakDays: Int

    private let store: SharedStore

    init(store: SharedStore = .shared) {
        self.store = store
        self.hasOnboarded = store.hasOnboarded
        self.streakDays = store.streakDays
        self.bestStreakDays = store.bestStreakDays
        self.reasons = store.reasons
        self.goal = store.goal
        self.urges = store.urges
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

    /// Patterns in their urges, once there are a few.
    var insights: UrgeInsights? { UrgeInsights.from(urges) }

    /// What counts toward the goal: the vault's real balance if linked, else what they've kept.
    var goalProgressCents: Int { vaultBalanceCents ?? balanceCents }

    /// The most recent saves, newest first.
    var recentDeposits: [Deposit] { Array(deposits.suffix(5).reversed()) }

    // MARK: Actions

    func completeOnboarding() {
        if store.streakStart == nil { store.streakStart = Date() }
        hasOnboarded = true
        refreshStreak()
    }

    /// Re-reads the streak (the day may have changed since the app was opened).
    func refreshStreak() {
        streakDays = store.streakDays
        bestStreakDays = store.bestStreakDays
        MilestoneReminder.schedule(streakStart: store.streakStart, currentDays: streakDays)
        checkMilestones()
    }

    // MARK: Recovery tools

    func setReasons(_ new: [String]) {
        reasons = new.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.prefix(3).map { $0 }
        store.reasons = reasons
    }

    func setGoal(_ new: SavingsGoal?) {
        goal = new
        store.goal = new
    }

    /// Logs an urge they handled. Returns its index so a trigger can be added after.
    @discardableResult
    func logUrge(_ outcome: Urge.Outcome) -> Int {
        urges.append(Urge(date: Date(), trigger: nil, outcome: outcome))
        store.urges = urges
        return urges.count - 1
    }

    func setTrigger(_ trigger: Trigger?, forUrgeAt index: Int) {
        guard urges.indices.contains(index) else { return }
        urges[index].trigger = trigger?.rawValue
        store.urges = urges
    }

    /// Queues the biggest milestone reached but not yet celebrated; marks the rest as seen.
    func checkMilestones() {
        guard hasOnboarded, milestoneToCelebrate == nil else { return }
        let due = Milestone.due(streakDays: streakDays, keptCents: balanceCents, celebrated: store.celebratedMilestones)
        guard let first = due.first else { return }
        store.celebratedMilestones.formUnion(due.map(\.id))
        milestoneToCelebrate = first
    }

    /// After a slip: a new streak starts today. Savings and the best streak are kept.
    func restartStreak() {
        store.restartStreak()
        refreshStreak()
    }

    // MARK: Backup (signed-in accounts)

    /// The streak and saves, in the shape the server backs up.
    var progress: Progress {
        let iso = ISO8601DateFormatter()
        return Progress(
            streakStart: store.streakStart.map { iso.string(from: $0) },
            bestStreakDays: bestStreakDays,
            balanceCents: balanceCents,
            redirects: redirects,
            deposits: deposits.suffix(5_000).map { Progress.Save(date: iso.string(from: $0.date), cents: $0.cents) },
            reasons: reasons,
            goal: goal.map { Progress.Goal(name: $0.name, cents: $0.cents) },
            urges: urges.suffix(5_000).map {
                Progress.UrgeEntry(date: iso.string(from: $0.date), trigger: $0.trigger, outcome: $0.outcome.rawValue)
            }
        )
    }

    /// Brings back progress saved to the account (signing in on a new phone).
    /// Keeps whatever this phone already has: the earlier streak start, the
    /// longer best streak, and every save from both.
    func restore(_ saved: Progress) {
        let iso = ISO8601DateFormatter()
        if let raw = saved.streakStart, let start = iso.date(from: raw) {
            store.streakStart = min(start, store.streakStart ?? start)
        }
        store.bestStreakDays = max(store.bestStreakDays, saved.bestStreakDays)

        let restored = saved.deposits.compactMap { s in iso.date(from: s.date).map { Deposit(date: $0, cents: s.cents) } }
        var seen = Set<String>()
        let merged = (deposits + restored)
            .sorted { $0.date < $1.date }
            .filter { seen.insert("\(Int($0.date.timeIntervalSince1970))-\($0.cents)").inserted }
        deposits = merged
        balanceCents = max(merged.reduce(0) { $0 + $1.cents }, saved.balanceCents)
        redirects = max(merged.count, saved.redirects)
        store.deposits = deposits
        store.balanceCents = balanceCents
        store.redirects = redirects

        if reasons.isEmpty, let saved = saved.reasons { setReasons(saved) }
        if goal == nil, let saved = saved.goal { setGoal(SavingsGoal(name: saved.name, cents: saved.cents)) }
        if let savedUrges = saved.urges {
            let restoredUrges = savedUrges.compactMap { u -> Urge? in
                guard let date = iso.date(from: u.date), let outcome = Urge.Outcome(rawValue: u.outcome) else { return nil }
                return Urge(date: date, trigger: u.trigger, outcome: outcome)
            }
            var seenUrges = Set<Int>()
            urges = (urges + restoredUrges).sorted { $0.date < $1.date }
                .filter { seenUrges.insert(Int($0.date.timeIntervalSince1970)).inserted }
            store.urges = urges
        }
        // Don't re-celebrate what was celebrated on the old phone.
        store.celebratedMilestones.formUnion(
            Milestone.due(streakDays: store.streakDays, keptCents: balanceCents, celebrated: []).map(\.id))
        refreshStreak()
    }

    /// Forgets everything on this phone and goes back to the welcome screen.
    func resetAll() {
        store.resetAll()
        balanceCents = 0
        redirects = 0
        deposits = []
        betEstimateWeekly = nil
        vaultBalanceCents = nil
        reasons = []
        goal = nil
        urges = []
        milestoneToCelebrate = nil
        refreshStreak()
        hasOnboarded = false
    }

    /// Records a save. With a linked vault, VaultModel tells the server too;
    /// without one this is a personal tally of money kept from betting.
    func redirect(cents: Int) {
        guard cents > 0 else { return }
        balanceCents += cents
        redirects += 1
        deposits.append(Deposit(date: Date(), cents: cents))
        store.deposits = deposits
        store.balanceCents = balanceCents
        store.redirects = redirects
        logUrge(.saved)
        checkMilestones()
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
