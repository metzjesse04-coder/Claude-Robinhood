import XCTest
@testable import Redirect

/// Expected values match the design prototype (monthly compounding).
final class ProjectionTests: XCTestCase {

    func testFortyYearsAtSevenPercentWithStartingBalance() {
        let monthly = Projection.monthlyContribution(fromWeekly: 50)
        let total = Projection.futureValue(principal: 1_240, monthlyContribution: monthly,
                                           annualRatePercent: 7, years: 40)
        XCTAssertEqual(total, 588_935.72, accuracy: 0.5)
    }

    func testFortyYearsAtFourPercent() {
        let monthly = Projection.monthlyContribution(fromWeekly: 50)
        let total = Projection.futureValue(principal: 0, monthlyContribution: monthly,
                                           annualRatePercent: 4, years: 40)
        XCTAssertEqual(total, 256_091.62, accuracy: 0.5)
    }

    func testOneSkippedFiftyDollarBet() {
        let value = Projection.futureValue(ofOneTime: 50, annualRatePercent: 7, years: 40)
        XCTAssertEqual(value, 815.57, accuracy: 0.01)
    }

    func testZeroRateIsSimpleSum() {
        let total = Projection.futureValue(principal: 100, monthlyContribution: 10,
                                           annualRatePercent: 0, years: 2)
        XCTAssertEqual(total, 340, accuracy: 0.001)
    }

    func testChartPointsSplitSavedAndGrowth() {
        let points = Projection.points(principal: 1_240, weekly: 50, annualRatePercent: 7, years: 40)
        XCTAssertEqual(points.map(\.year), [8, 16, 24, 32, 40])
        XCTAssertEqual(points.last!.total, 588_935.72, accuracy: 0.5)
        XCTAssertEqual(points.last!.contributed, 105_240, accuracy: 0.5)
    }

    func testShortHorizonDoesNotRepeatYears() {
        let points = Projection.points(principal: 0, weekly: 50, annualRatePercent: 7, years: 2)
        XCTAssertEqual(points.map(\.year), [1, 2])
    }
}

/// The projection follows what's actually being deposited.
final class PaceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    func testNoDepositsMeansNoPace() {
        XCTAssertEqual(Projection.weeklyPace(deposits: [], now: now), .init(weekly: 0, weeks: 0))
    }

    func testFirstWeekCountsAsOneWeek() {
        let pace = Projection.weeklyPace(deposits: [Deposit(date: daysAgo(2), cents: 4_000)], now: now)
        XCTAssertEqual(pace.weekly, 40, accuracy: 0.001)
        XCTAssertEqual(pace.weeks, 1)
    }

    func testAveragesOverWeeksSinceFirstDeposit() {
        let deposits = [Deposit(date: daysAgo(28), cents: 6_000), Deposit(date: daysAgo(3), cents: 2_000)]
        let pace = Projection.weeklyPace(deposits: deposits, now: now)
        XCTAssertEqual(pace.weekly, 20, accuracy: 0.001)   // $80 over 4 weeks
        XCTAssertEqual(pace.weeks, 4)
    }

    func testOldDepositsFallOutOfTheWindow() {
        let deposits = [Deposit(date: daysAgo(200), cents: 100_000), Deposit(date: daysAgo(10), cents: 12_000)]
        let pace = Projection.weeklyPace(deposits: deposits, now: now, windowWeeks: 12)
        XCTAssertEqual(pace.weekly, 10, accuracy: 0.001)   // only the $120 in the last 12 weeks
        XCTAssertEqual(pace.weeks, 12)
    }

    func testYearlyPointsStartTodayAndMatchFutureValue() {
        let points = Projection.yearly(principal: 1_240, weekly: 50, annualRatePercent: 7, years: 40)
        XCTAssertEqual(points.count, 41)
        XCTAssertEqual(points.first!.total, 1_240, accuracy: 0.001)
        XCTAssertEqual(points.last!.total, 588_935.72, accuracy: 0.5)
    }

    func testCompactMoney() {
        XCTAssertEqual(Money.compact(0), "$0")
        XCTAssertEqual(Money.compact(950), "$950")
        XCTAssertEqual(Money.compact(1_500), "$1.5K")
        XCTAssertEqual(Money.compact(250_000), "$250K")
        XCTAssertEqual(Money.compact(1_200_000), "$1.2M")
    }

    func testWhatIfSuggestionIsABitMoreThanPace() {
        XCTAssertEqual(AppModel.suggestedWhatIf(pace: 0), 10)
        XCTAssertEqual(AppModel.suggestedWhatIf(pace: 23), 35)
    }
}

/// iOS only answers canOpenURL for schemes declared in Info.plist.
final class ScannerTests: XCTestCase {
    func testEverySchemeIsDeclaredInInfoPlist() {
        let declared = Bundle.main.object(forInfoDictionaryKey: "LSApplicationQueriesSchemes") as? [String] ?? []
        let schemes = BettingAppScanner.schemes.map(\.scheme)
        XCTAssertLessThanOrEqual(declared.count, 50)
        XCTAssertEqual(Set(schemes), Set(declared))
    }

    func testEveryScannedAppIsInTheChooserList() {
        for entry in BettingAppScanner.schemes {
            XCTAssertTrue(GamblingApps.common.contains(entry.app), "\(entry.app) missing from GamblingApps")
        }
    }
}
