import Foundation
import UserNotifications

/// What can set off an urge. One tap after each one; patterns show up over time.
enum Trigger: String, CaseIterable, Identifiable {
    case bored, stressed, gameOn, payday, drinking, chasing, lonely, ads, other
    var id: String { rawValue }

    var label: String {
        switch self {
        case .bored: return "Bored"
        case .stressed: return "Stressed"
        case .gameOn: return "A game was on"
        case .payday: return "Just got paid"
        case .drinking: return "Drinking"
        case .chasing: return "Chasing losses"
        case .lonely: return "Lonely"
        case .ads: return "Saw an ad or promo"
        case .other: return "Something else"
        }
    }

    var icon: String {
        switch self {
        case .bored: return "hourglass"
        case .stressed: return "bolt.heart"
        case .gameOn: return "sportscourt"
        case .payday: return "dollarsign.circle"
        case .drinking: return "wineglass"
        case .chasing: return "arrow.uturn.backward"
        case .lonely: return "person"
        case .ads: return "megaphone"
        case .other: return "ellipsis.circle"
        }
    }

    /// One practical idea for next time.
    var tip: String {
        switch self {
        case .bored: return "Have a go-to plan for empty time: a walk, a call, a show you like."
        case .stressed: return "Stress makes betting feel like relief. A few slow breaths or a short walk helps the wave pass."
        case .gameOn: return "Try watching with people who don't bet, or turn on strict mode before game time."
        case .payday: return "Have Redirect move money to your vault on payday, before an urge can reach it."
        case .drinking: return "Drinking lowers your guard. Consider turning on Block app downloads before you go out."
        case .chasing: return "Losses can't be won back by betting more. What's gone is gone; what you keep now is yours."
        case .lonely: return "Reach out to someone. A Gamblers Anonymous meeting or the helpline is there any time."
        case .ads: return "Unsubscribe from betting emails and texts, and self-exclude so they have to stop."
        case .other: return "Noticing an urge is the first step to handling it."
        }
    }
}

/// Patterns across the urges the user has logged.
struct UrgeInsights: Equatable {
    let total: Int
    let rodeOut: Int
    let topTrigger: Trigger?
    let topTriggerCount: Int
    /// e.g. "Sundays"
    let busiestDay: String?
    /// e.g. "evenings"
    let busiestTime: String?

    /// Needs a few urges before patterns mean anything.
    static let minimumUrges = 3

    static func from(_ urges: [Urge], calendar: Calendar = .current) -> UrgeInsights? {
        guard urges.count >= minimumUrges else { return nil }
        let triggers = urges.compactMap { $0.trigger.flatMap(Trigger.init(rawValue:)) }
        let triggerCounts = Dictionary(grouping: triggers, by: { $0 }).mapValues(\.count)
        let top = triggerCounts.max { a, b in a.value == b.value ? a.key.rawValue > b.key.rawValue : a.value < b.value }

        func mode<T: Hashable>(_ values: [T]) -> (T, Int)? {
            Dictionary(grouping: values, by: { $0 }).mapValues(\.count)
                .max { a, b in a.value < b.value }.map { ($0.key, $0.value) }
        }
        let weekdays = urges.map { calendar.component(.weekday, from: $0.date) }
        let hours = urges.map { calendar.component(.hour, from: $0.date) }
        // Only call it a pattern when one day or time stands out.
        let day = mode(weekdays).flatMap { $0.1 >= 2 ? calendar.weekdaySymbols[$0.0 - 1] + "s" : nil }
        let time = mode(hours.map(timeOfDay)).flatMap { $0.1 >= 2 ? $0.0 : nil }

        return UrgeInsights(
            total: urges.count,
            rodeOut: urges.filter { $0.outcome == .rodeOut }.count,
            topTrigger: top?.key,
            topTriggerCount: top?.value ?? 0,
            busiestDay: day,
            busiestTime: time
        )
    }

    static func timeOfDay(_ hour: Int) -> String {
        switch hour {
        case 5..<12: return "mornings"
        case 12..<17: return "afternoons"
        case 17..<22: return "evenings"
        default: return "late at night"
        }
    }
}

/// Something worth celebrating.
struct Milestone: Identifiable, Equatable {
    let id: String
    let title: String
    let message: String
    let icon: String

    static let streakDays = [1, 3, 7, 14, 30, 60, 90, 180, 365]
    static let keptCents = [10_000, 25_000, 50_000, 100_000, 250_000, 500_000, 1_000_000]

    static func streak(_ days: Int) -> Milestone {
        let message: String
        switch days {
        case 1: message = "Your first full day. Every streak starts exactly here."
        case 3: message = "Three days. The hardest stretch is behind you."
        case 7: message = "A whole week bet-free. That's a real habit forming."
        case 14: message = "Two weeks. Urges usually get weaker from here."
        case 30: message = "A month without betting. Look how far you've come."
        case 90: message = "90 days. Many people say this is when life starts to feel different."
        case 365: message = "A full year. You did this, one day at a time."
        default: message = "\(days) days bet-free. Keep going."
        }
        return Milestone(id: "streak-\(days)", title: days == 1 ? "1 day bet-free" : "\(days) days bet-free",
                         message: message, icon: days >= 30 ? "trophy.fill" : "flame.fill")
    }

    static func kept(_ cents: Int) -> Milestone {
        Milestone(id: "kept-\(cents)", title: "\(Money.format(cents: cents)) kept",
                  message: "That's \(Money.format(cents: cents)) that stayed yours instead of going to a sportsbook.",
                  icon: "banknote.fill")
    }

    /// The milestones reached but not yet celebrated, biggest first.
    static func due(streakDays: Int, keptCents: Int, celebrated: Set<String>) -> [Milestone] {
        let streaks: [Milestone] = Self.streakDays.filter { $0 <= streakDays }.reversed().map { Self.streak($0) }
        let kept: [Milestone] = Self.keptCents.filter { $0 <= keptCents }.reversed().map { Self.kept($0) }
        return (streaks + kept).filter { !celebrated.contains($0.id) }
    }

    /// The next streak milestone after `days`, if any.
    static func nextStreak(after days: Int) -> Int? { streakDays.first { $0 > days } }
}

/// A local notification on the morning of the next streak milestone.
enum MilestoneReminder {
    static let identifier = "next-milestone"

    static func schedule(streakStart: Date?, currentDays: Int) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard let start = streakStart, let next = Milestone.nextStreak(after: currentDays),
              let day = Calendar.current.date(byAdding: .day, value: next, to: start) else { return }
        var when = Calendar.current.dateComponents([.year, .month, .day], from: day)
        when.hour = 10
        let content = UNMutableNotificationContent()
        content.title = "\(next) day\(next == 1 ? "" : "s") bet-free today"
        content.body = "That's a milestone. Open Redirect to see how far you've come."
        content.sound = .default
        center.add(UNNotificationRequest(identifier: identifier, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
    }
}
