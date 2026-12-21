import Foundation

/// Compound-growth math for the "what this could become" projections.
///
/// Uses monthly compounding:  FV = P·(1+i)^n + PMT·((1+i)^n − 1) / i
/// where i = annual rate / 12 and n = months. Results are estimates, not guarantees.
enum Projection {

    struct Point: Identifiable, Equatable {
        let year: Int
        let contributed: Double
        let growth: Double
        var id: Int { year }
        var total: Double { contributed + growth }
    }

    static func monthlyContribution(fromWeekly weekly: Double) -> Double {
        weekly * 52 / 12
    }

    static func futureValue(principal: Double,
                            monthlyContribution: Double,
                            annualRatePercent: Double,
                            years: Int) -> Double {
        let months = Double(years * 12)
        let i = annualRatePercent / 100 / 12
        guard i > 0 else { return principal + monthlyContribution * months }
        let growth = pow(1 + i, months)
        return principal * growth + monthlyContribution * (growth - 1) / i
    }

    /// What a single amount (e.g. one skipped bet) grows to.
    static func futureValue(ofOneTime amount: Double,
                            annualRatePercent: Double,
                            years: Int) -> Double {
        futureValue(principal: amount, monthlyContribution: 0,
                    annualRatePercent: annualRatePercent, years: years)
    }

    static func contributed(principal: Double, monthlyContribution: Double, years: Int) -> Double {
        principal + monthlyContribution * Double(years * 12)
    }

    /// Evenly spaced checkpoints for the bar chart (e.g. 40 years → 8, 16, 24, 32, 40).
    static func points(principal: Double,
                       weekly: Double,
                       annualRatePercent: Double,
                       years: Int,
                       steps: Int = 5) -> [Point] {
        let monthly = monthlyContribution(fromWeekly: weekly)
        let checkpoints = (1...steps).map { max(1, Int((Double(years) * Double($0) / Double(steps)).rounded())) }
        return Array(Set(checkpoints)).sorted().map { year in
            let total = futureValue(principal: principal, monthlyContribution: monthly,
                                    annualRatePercent: annualRatePercent, years: year)
            let paidIn = contributed(principal: principal, monthlyContribution: monthly, years: year)
            return Point(year: year, contributed: paidIn, growth: max(0, total - paidIn))
        }
    }
}

enum Money {
    private static let formatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.maximumFractionDigits = 0
        return f
    }()

    static func format(_ dollars: Double) -> String {
        formatter.string(from: NSNumber(value: dollars.rounded())) ?? "$\(Int(dollars.rounded()))"
    }

    static func format(cents: Int) -> String {
        format(Double(cents) / 100)
    }
}
