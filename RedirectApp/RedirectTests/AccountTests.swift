import XCTest
@testable import Redirect

@MainActor
final class AccountTests: XCTestCase {
    func testNonceHashIsLowercaseHexSHA256() {
        // Must match the server's sha256Hex(rawNonce).
        XCTAssertEqual(AccountModel.sha256("abc"),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testRestoreMergesSavesAndKeepsTheLongerStreak() {
        let store = SharedStore(defaults: UserDefaults(suiteName: "AccountTests-\(UUID().uuidString)"))
        let iso = ISO8601DateFormatter()
        let today = Date()
        store.streakStart = Calendar.current.date(byAdding: .day, value: -2, to: today)
        store.deposits = [Deposit(date: iso.date(from: "2026-12-22T10:00:00Z")!, cents: 1_000)]
        store.balanceCents = 1_000
        store.redirects = 1
        let model = AppModel(store: store)

        model.restore(Progress(
            streakStart: iso.string(from: Calendar.current.date(byAdding: .day, value: -30, to: today)!),
            bestStreakDays: 45,
            balanceCents: 7_500,
            redirects: 2,
            deposits: [
                .init(date: "2026-12-01T10:00:00Z", cents: 5_000),
                .init(date: "2026-12-10T10:00:00Z", cents: 2_500),
                .init(date: "2026-12-22T10:00:00Z", cents: 1_000), // the same save, already on this phone
            ]
        ))

        XCTAssertEqual(model.streakDays, 30)
        XCTAssertEqual(model.bestStreakDays, 45)
        XCTAssertEqual(model.deposits.count, 3)
        XCTAssertEqual(model.balanceCents, 8_500)
        XCTAssertEqual(model.redirects, 3)
    }

    func testProgressRoundTripsThroughJSON() throws {
        let progress = Progress(streakStart: nil, bestStreakDays: 0, balanceCents: 0, redirects: 0, deposits: [])
        let data = try JSONEncoder().encode(progress)
        XCTAssertEqual(try JSONDecoder().decode(Progress.self, from: data), progress)
    }
}
