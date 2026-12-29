import XCTest
@testable import Redirect

final class CheckInTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        c.locale = Locale(identifier: "en_US")
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testCheckInsComeJustBeforePrimeTime() {
        // Friday 2027-01-01, 9 am.
        let times = PrimeTimeCheckIns.times(from: date(2027, 1, 1, 9), days: 3, calendar: calendar)
        let parts = times.map { calendar.dateComponents([.weekday, .hour, .minute], from: $0) }
        XCTAssertEqual(parts.map { "\($0.weekday!) \($0.hour!):\($0.minute!)" }, [
            "6 19:45",               // Friday evening
            "7 11:45", "7 19:45",    // Saturday midday and evening
            "1 12:45", "1 19:45",    // Sunday
        ])
    }

    func testSkipsTimesAlreadyPassed() {
        let times = PrimeTimeCheckIns.times(from: date(2027, 1, 2, 12), days: 1, calendar: calendar)
        XCTAssertEqual(times.count, 1) // Saturday 11:45 has passed; 7:45 pm is left
    }

    func testTwoWeeksStayWellUnderIOSsLimit() {
        XCTAssertLessThan(PrimeTimeCheckIns.times(from: date(2027, 1, 1), days: 14, calendar: calendar).count, 64)
    }

    func testMessagesNeverMentionGames() {
        for i in 0..<12 {
            for when in [date(2027, 1, 2, 11, 45), date(2027, 1, 2, 19, 45)] {
                let words = PrimeTimeCheckIns.message(index: i, at: when, streakDays: 5, reason: "My kids", calendar: calendar)
                let text = (words.title + " " + words.body).lowercased()
                for banned in ["game", "kickoff", "odds", "bet on", "match"] {
                    XCTAssertFalse(text.contains(banned), "\"\(text)\" mentions \(banned)")
                }
            }
        }
    }
}
