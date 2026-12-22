import XCTest
@testable import Redirect

final class StreakTests: XCTestCase {
    private var defaults: UserDefaults!
    private var store: SharedStore!

    override func setUp() {
        defaults = UserDefaults(suiteName: "StreakTests-\(UUID().uuidString)")
        store = SharedStore(defaults: defaults)
    }

    func testRestartKeepsBestStreakAndSavings() {
        store.streakStart = Calendar.current.date(byAdding: .day, value: -12, to: Date())
        store.balanceCents = 7_500
        XCTAssertEqual(store.streakDays, 12)

        store.restartStreak()
        XCTAssertEqual(store.streakDays, 0)
        XCTAssertEqual(store.bestStreakDays, 12)
        XCTAssertEqual(store.balanceCents, 7_500)
    }

    func testBestStreakFollowsCurrentWhenLonger() {
        store.bestStreakDays = 3
        store.streakStart = Calendar.current.date(byAdding: .day, value: -5, to: Date())
        XCTAssertEqual(store.bestStreakDays, 5)
    }

    func testResetAllForgetsEverything() {
        store.hasOnboarded = true
        store.balanceCents = 100
        store.deposits = [Deposit(date: Date(), cents: 100)]
        store.strictMode = true
        store.resetAll()
        XCTAssertFalse(store.hasOnboarded)
        XCTAssertEqual(store.balanceCents, 0)
        XCTAssertTrue(store.deposits.isEmpty)
        XCTAssertFalse(store.strictMode)
        XCTAssertNil(store.streakStart)
    }
}
