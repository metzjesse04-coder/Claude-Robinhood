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
