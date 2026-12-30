import XCTest
@testable import Redirect

@MainActor
final class ProtectTests: XCTestCase {
    func testBankWatchDecodesBothShapes() throws {
        let off = try JSONDecoder().decode(BankWatch.self, from: Data(#"{"watching":false}"#.utf8))
        XCTAssertFalse(off.watching)
        XCTAssertNil(off.betFreeDays)

        let on = try JSONDecoder().decode(BankWatch.self, from: Data(#"""
        {"watching":true,"accountsWatched":2,"watchingSince":"2026-12-01T00:00:00Z","historyFrom":"2025-01-02",
         "lastChargeDate":"2026-12-01","betFreeSince":"2026-12-02","betFreeDays":19,"spend30dCents":2500,
         "spend365dCents":12500,"newCharges":1,
         "charges":[{"id":"t1","date":"2026-12-01","amountCents":2500,"merchant":"DraftKings","isNew":true}]}
        """#.utf8))
        XCTAssertEqual(on.betFreeDays, 19)
        XCTAssertEqual(on.charges?.first?.merchant, "DraftKings")
    }

    func testNewChargesComeFromTheBankWatch() {
        let model = ProtectModel()
        XCTAssertTrue(model.newCharges.isEmpty)
        XCTAssertFalse(model.watchingBank)
    }

    func testDayTextReadsServerDates() {
        XCTAssertFalse(ProtectModel.dayText("2026-12-01").contains("2026-12-01"))
        XCTAssertEqual(ProtectModel.dayText("not a date"), "not a date")
    }

    func testStrictModeListStaysUnderApplesLimit() {
        XCTAssertLessThanOrEqual(GamblingDomains.all.count, 50)
        XCTAssertTrue(GamblingDomains.all.contains("kalshi.com"))
        XCTAssertEqual(Set(GamblingDomains.all).count, GamblingDomains.all.count)
    }
}

@MainActor
final class CoolingOffTests: XCTestCase {
    func testStrictModeTurnsOffOnlyAfter24Hours() {
        let suite = "cooling-off-tests"
        UserDefaults().removePersistentDomain(forName: suite)
        let screenTime = ScreenTimeManager(store: SharedStore(defaults: UserDefaults(suiteName: suite)!))
        screenTime.cancelTurnOff(.strict)
        screenTime.strictMode = true
        let start = Date()
        screenTime.startTurnOff(.strict, now: start)
        XCTAssertTrue(screenTime.applyDueTurnOffs(now: start.addingTimeInterval(23 * 3600)).isEmpty)
        XCTAssertTrue(screenTime.strictMode)
        XCTAssertEqual(screenTime.applyDueTurnOffs(now: start.addingTimeInterval(24 * 3600 + 1)), [.strict])
        XCTAssertFalse(screenTime.strictMode)
        XCTAssertNil(screenTime.pendingTurnOff(.strict))
    }

    func testKeepItOnCancelsTheWait() {
        let suite = "cooling-off-tests-2"
        UserDefaults().removePersistentDomain(forName: suite)
        let screenTime = ScreenTimeManager(store: SharedStore(defaults: UserDefaults(suiteName: suite)!))
        screenTime.cancelTurnOff(.downloads)
        screenTime.blockDownloads = true
        let start = Date()
        screenTime.startTurnOff(.downloads, now: start)
        screenTime.cancelTurnOff(.downloads)
        XCTAssertTrue(screenTime.applyDueTurnOffs(now: start.addingTimeInterval(48 * 3600)).isEmpty)
        XCTAssertTrue(screenTime.blockDownloads)
    }
}

final class BankDataTests: XCTestCase {
    func testBankWatchStatesDecode() throws {
        let savingsOnly = try JSONDecoder().decode(BankWatch.self, from: Data(#"{"watching":false,"needsSpendingAccount":true}"#.utf8))
        XCTAssertEqual(savingsOnly.needsSpendingAccount, true)
        let loading = try JSONDecoder().decode(BankWatch.self, from: Data(#"{"watching":true,"historyReady":false,"accountsWatched":1}"#.utf8))
        XCTAssertEqual(loading.historyReady, false)
    }

    func testAccountsSayWhetherMoneyCanMove() throws {
        let json = #"{"id":"a","name":"Checking","mask":"0000","type":"depository","subtype":"checking","currentCents":1,"availableCents":1,"isVault":false,"canMoveMoney":false}"#
        XCTAssertEqual(try JSONDecoder().decode(BankAccount.self, from: Data(json.utf8)).canMoveMoney, false)
        let old = #"{"id":"a","name":"Checking","mask":null,"type":"depository","subtype":"checking","currentCents":null,"availableCents":null,"isVault":false}"#
        XCTAssertNil(try JSONDecoder().decode(BankAccount.self, from: Data(old.utf8)).canMoveMoney)
    }
}
