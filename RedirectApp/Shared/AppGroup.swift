import Foundation

/// The App Group lets the main app and the two shield extensions share data.
/// Change this to match the group in project.yml (and your Apple Developer account).
enum AppGroup {
    static let identifier = "group.com.jessemetz.redirect"
}

/// Small key-value store shared by the app and its extensions.
///
/// Extensions run in separate processes with tight memory limits, so this stays
/// Foundation-only. Money is kept in whole cents to avoid floating-point drift.
final class SharedStore {
    static let shared = SharedStore()

    private let defaults: UserDefaults

    init(defaults: UserDefaults? = UserDefaults(suiteName: AppGroup.identifier)) {
        self.defaults = defaults ?? .standard
    }

    private enum Key {
        static let hasOnboarded = "hasOnboarded"
        static let balanceCents = "balanceCents"
        static let redirects = "redirects"
        static let streakStart = "streakStart"
        static let pendingIntercept = "pendingIntercept"
        static let selection = "familyActivitySelection"
        static let strictMode = "strictMode"
        static let blockDownloads = "blockDownloads"
        static let deposits = "deposits"
        static let bestStreakDays = "bestStreakDays"
        static let reasons = "reasons"
        static let goal = "goal"
        static let urges = "urges"
        static let celebrated = "celebratedMilestones"
    }

    var hasOnboarded: Bool {
        get { defaults.bool(forKey: Key.hasOnboarded) }
        set { defaults.set(newValue, forKey: Key.hasOnboarded) }
    }

    var balanceCents: Int {
        get { defaults.integer(forKey: Key.balanceCents) }
        set { defaults.set(newValue, forKey: Key.balanceCents) }
    }

    var redirects: Int {
        get { defaults.integer(forKey: Key.redirects) }
        set { defaults.set(newValue, forKey: Key.redirects) }
    }

    /// When the current gambling-free streak began.
    var streakStart: Date? {
        get { defaults.object(forKey: Key.streakStart) as? Date }
        set { defaults.set(newValue, forKey: Key.streakStart) }
    }

    var streakDays: Int {
        guard let start = streakStart else { return 0 }
        return max(0, Calendar.current.dateComponents([.day], from: start, to: Date()).day ?? 0)
    }

    /// The longest streak so far, including the current one.
    var bestStreakDays: Int {
        get { max(defaults.integer(forKey: Key.bestStreakDays), streakDays) }
        set { defaults.set(newValue, forKey: Key.bestStreakDays) }
    }

    /// Forgets everything stored on this phone (used by "Delete my data").
    func resetAll() {
        for key in [Key.hasOnboarded, Key.balanceCents, Key.redirects, Key.streakStart, Key.pendingIntercept,
                    Key.selection, Key.strictMode, Key.blockDownloads, Key.deposits, Key.bestStreakDays,
                    Key.reasons, Key.goal, Key.urges, Key.celebrated] {
            defaults.removeObject(forKey: key)
        }
    }

    /// After a slip: keep the best streak, start a new one today. Savings are untouched.
    func restartStreak() {
        bestStreakDays = max(bestStreakDays, streakDays)
        streakStart = Date()
    }

    /// Set by the shield when the user taps "Save it in Redirect"; the app reads it
    /// on launch / foreground and opens the intercept screen.
    var pendingIntercept: Date? {
        get { defaults.object(forKey: Key.pendingIntercept) as? Date }
        set { defaults.set(newValue, forKey: Key.pendingIntercept) }
    }

    /// The encoded FamilyActivitySelection (apps, categories, sites) the user chose to block.
    var selectionData: Data? {
        get { defaults.data(forKey: Key.selection) }
        set { defaults.set(newValue, forKey: Key.selection) }
    }

    /// Every amount moved into the fund, newest last. Drives the "your pace" projection.
    var deposits: [Deposit] {
        get {
            guard let data = defaults.data(forKey: Key.deposits) else { return [] }
            return (try? JSONDecoder().decode([Deposit].self, from: data)) ?? []
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.deposits) }
    }

    /// Strict mode: block the common betting websites by name.
    var strictMode: Bool {
        get { defaults.bool(forKey: Key.strictMode) }
        set { defaults.set(newValue, forKey: Key.strictMode) }
    }

    /// Stops any app from being installed (or re-installed) from the App Store.
    var blockDownloads: Bool {
        get { defaults.bool(forKey: Key.blockDownloads) }
        set { defaults.set(newValue, forKey: Key.blockDownloads) }
    }
}

extension SharedStore {
    /// The user's own reasons for quitting, shown when an urge hits (also on the shield).
    var reasons: [String] {
        get { defaults.stringArray(forKey: Key.reasons) ?? [] }
        set { defaults.set(newValue, forKey: Key.reasons) }
    }

    /// What they're saving for.
    var goal: SavingsGoal? {
        get { decode(SavingsGoal.self, Key.goal) }
        set { encode(newValue, Key.goal) }
    }

    /// Every urge they told us about, newest last.
    var urges: [Urge] {
        get { decode([Urge].self, Key.urges) ?? [] }
        set { encode(newValue, Key.urges) }
    }

    /// Milestones already celebrated, e.g. "streak-7", "kept-10000".
    var celebratedMilestones: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.celebrated) ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: Key.celebrated) }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func encode<T: Encodable>(_ value: T?, _ key: String) {
        if let value { defaults.set(try? JSONEncoder().encode(value), forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}

/// What the user is saving for.
struct SavingsGoal: Codable, Equatable {
    var name: String
    var cents: Int
}

/// One urge: when, what set it off, and what they did with it.
struct Urge: Codable, Equatable {
    enum Outcome: String, Codable { case saved, rodeOut }
    let date: Date
    var trigger: String?
    let outcome: Outcome
}

/// One transfer into the emergency fund.
struct Deposit: Codable, Equatable {
    let date: Date
    let cents: Int
}
