import Foundation
import UserNotifications

/// Gentle check-ins just before the times betting peaks: every evening before
/// 8 pm, and before midday on weekends. They never mention games or odds.
enum PrimeTimeCheckIns {
    static let identifierPrefix = "primetime-"
    private static let onKey = "checkins.primeTime"

    /// On unless the user turns it off in Settings.
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: onKey) }
    }

    /// Hour and minute, by weekday (1 = Sunday … 7 = Saturday).
    static func slots(weekday: Int) -> [(hour: Int, minute: Int)] {
        var slots: [(Int, Int)] = []
        if weekday == 7 { slots.append((11, 45)) } // before Saturday's midday rush
        if weekday == 1 { slots.append((12, 45)) } // before Sunday's 1 pm rush
        slots.append((19, 45))                      // before prime time, every night
        return slots
    }

    /// Every check-in time in the next `days` days, soonest first.
    static func times(from now: Date, days: Int = 14, calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0..<days).flatMap { offset -> [Date] in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return [] }
            let weekday = calendar.component(.weekday, from: day)
            return slots(weekday: weekday).compactMap {
                calendar.date(bySettingHour: $0.hour, minute: $0.minute, second: 0, of: day)
            }
        }
        .filter { $0 > now }
    }

    /// The words for the nth check-in. Varies so it never feels like spam.
    static func message(index: Int, at date: Date, streakDays: Int, reason: String?,
                        calendar: Calendar = .current) -> (title: String, body: String) {
        let midday = calendar.component(.hour, from: date) < 17
        if midday {
            return index.isMultiple(of: 2)
                ? ("Weekend check-in", "Weekends can be the hardest stretch. If an urge shows up today, open Redirect before anything else.")
                : ("How's your weekend going?", "You've got this. One tap turns an urge into savings instead.")
        }
        var options: [(String, String)] = [
            ("Evening check-in", "How are you doing tonight? If an urge shows up, open Redirect first."),
            ("Quick check-in", "Feeling restless? Ride it out with Redirect for 10 minutes. Urges pass."),
            ("Keep it growing", "Every bet you skip goes to your future. Open Redirect to see what it could become."),
        ]
        if streakDays > 0 {
            options.append(("\(streakDays) day\(streakDays == 1 ? "" : "s") bet-free", "Keep the streak going tonight. You're doing something hard, and it's working."))
        }
        if let reason, !reason.isEmpty {
            options.append(("Remember why", "“\(reason)”"))
        }
        return options[index % options.count]
    }

    /// Replaces the scheduled check-ins with the next two weeks' worth (iOS
    /// allows 64 pending notifications; this uses about 18). Call on each open.
    static func schedule(streakDays: Int, reasons: [String], now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(
            withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(identifierPrefix) })
        guard isOn else { return }

        let calendar = Calendar.current
        for (index, date) in times(from: now).enumerated() {
            let daysAhead = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                                    to: calendar.startOfDay(for: date)).day ?? 0
            let reason = reasons.isEmpty ? nil : reasons[index % reasons.count]
            let words = message(index: index, at: date, streakDays: streakDays > 0 ? streakDays + daysAhead : 0,
                                reason: reason)
            let content = UNMutableNotificationContent()
            content.title = words.title
            content.body = words.body
            content.sound = .default
            content.userInfo = ["kind": "checkin"]
            let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            try? await center.add(UNNotificationRequest(
                identifier: identifierPrefix + "\(Int(date.timeIntervalSince1970))",
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }
}
