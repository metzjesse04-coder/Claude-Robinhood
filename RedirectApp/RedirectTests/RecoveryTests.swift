import XCTest
@testable import Redirect

@MainActor
final class RecoveryTests: XCTestCase {
    private func freshModel() -> (AppModel, SharedStore) {
        let store = SharedStore(defaults: UserDefaults(suiteName: "RecoveryTests-\(UUID().uuidString)"))
        store.hasOnboarded = true
        return (AppModel(store: store), store)
    }

    func testReasonsAreTrimmedCappedAndStored() {
        let (model, store) = freshModel()
        model.setReasons(["  For my kids ", "", "Debt", "Peace", "Extra"])
        XCTAssertEqual(model.reasons, ["For my kids", "Debt", "Peace"])
        XCTAssertEqual(store.reasons, model.reasons)
    }

    func testGoalIsStored() {
        let (model, store) = freshModel()
        model.setGoal(SavingsGoal(name: "Emergency fund", cents: 100_000))
        XCTAssertEqual(store.goal, SavingsGoal(name: "Emergency fund", cents: 100_000))
        model.setGoal(nil)
        XCTAssertNil(store.goal)
    }

    func testEachSaveLogsAnUrgeAndTriggersCanBeAdded() {
        let (model, store) = freshModel()
        model.redirect(cents: 2_500)
        XCTAssertEqual(model.urges.count, 1)
        XCTAssertEqual(model.urges[0].outcome, .saved)
        model.setTrigger(.gameOn, forUrgeAt: 0)
        XCTAssertEqual(store.urges.first?.trigger, "gameOn")
        let ride = model.logUrge(.rodeOut)
        XCTAssertEqual(ride, 1)
    }

    func testInsightsNeedThreeUrgesAndFindPatterns() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        let iso = ISO8601DateFormatter()
        // Two Sunday evenings and a Tuesday morning.
        let urges = [
            Urge(date: iso.date(from: "2026-12-06T19:00:00Z")!, trigger: "gameOn", outcome: .saved),
            Urge(date: iso.date(from: "2026-12-13T20:00:00Z")!, trigger: "gameOn", outcome: .rodeOut),
            Urge(date: iso.date(from: "2026-12-15T09:00:00Z")!, trigger: "stressed", outcome: .saved),
        ]
        XCTAssertNil(UrgeInsights.from(Array(urges.prefix(2)), calendar: calendar))
        let insights = UrgeInsights.from(urges, calendar: calendar)
        XCTAssertEqual(insights?.topTrigger, .gameOn)
        XCTAssertEqual(insights?.topTriggerCount, 2)
        XCTAssertEqual(insights?.busiestDay, "Sundays")
        XCTAssertEqual(insights?.busiestTime, "evenings")
        XCTAssertEqual(insights?.rodeOut, 1)
    }

    func testMilestonesCelebrateTheBiggestOnceAndSkipTheRest() {
        let due = Milestone.due(streakDays: 8, keptCents: 12_000, celebrated: ["streak-1"])
        XCTAssertEqual(due.map(\.id), ["streak-7", "streak-3", "kept-10000"])
        XCTAssertEqual(Milestone.nextStreak(after: 8), 14)
        XCTAssertNil(Milestone.nextStreak(after: 365))

        let (model, store) = freshModel()
        store.streakStart = Calendar.current.date(byAdding: .day, value: -8, to: Date())
        model.refreshStreak()
        XCTAssertEqual(model.milestoneToCelebrate?.id, "streak-7")
        model.milestoneToCelebrate = nil
        model.checkMilestones()
        XCTAssertNil(model.milestoneToCelebrate, "already celebrated")
    }

    func testRideItOutClock() {
        XCTAssertEqual(RideItOutView.clock(600), "10:00")
        XCTAssertEqual(RideItOutView.clock(59.2), "1:00")
        XCTAssertEqual(RideItOutView.clock(0), "0:00")
    }
}
