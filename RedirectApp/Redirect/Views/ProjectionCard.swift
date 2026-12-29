import SwiftUI
import Charts

/// "What this could become": follows what the user actually redirects, with an
/// optional what-if amount to see where adding more would take them.
struct ProjectionCard: View {
    @EnvironmentObject private var model: AppModel
    /// The year the user is touching on the chart; nil shows the horizon.
    @State private var selectedYear: Int?

    private var points: [Projection.Point] { model.chartPoints }
    private var shown: Projection.Point? {
        guard let last = points.last else { return nil }
        guard let year = selectedYear else { return last }
        return points.first { $0.year == year } ?? last
    }
    private var paceAtHorizon: Double { model.pacePoints.last?.total ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            modePicker
            if model.needsBetEstimate && !model.whatIfEnabled {
                BetEstimatePrompt()
            } else {
                headline
                chart
                legend
                controls
            }
            Text("Estimates only, not guaranteed. 4% reflects a high-yield savings rate; 7% reflects long-run stock index averages, which can lose value.")
                .font(.caption2).foregroundStyle(Theme.muted)
        }
        .card()
        .animation(.easeInOut(duration: 0.25), value: model.whatIfEnabled)
        .animation(.easeInOut(duration: 0.25), value: model.betEstimateWeekly)
    }

    // MARK: Pieces

    private var modePicker: some View {
        PillPicker(options: [(false, "My pace"), (true, "What if I add more")],
                   selection: $model.whatIfEnabled)
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(headlineLabel)
                .font(.footnote.weight(.medium)).foregroundStyle(Theme.muted)
            Text(Money.format(shown?.total ?? 0))
                .font(Theme.display(38)).foregroundStyle(Theme.accent)
                .monospacedDigit()
            if let shown {
                Text("You put in \(Money.format(shown.contributed)) · growth adds \(Money.format(shown.growth))")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
            if model.whatIfEnabled, selectedYear == nil, model.baselineWeekly > 0,
               let total = shown?.total, total > paceAtHorizon {
                Label("\(Money.format(total - paceAtHorizon)) more than \(model.usingBetEstimate ? "what you used to bet" : "your current pace")", systemImage: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accentDeep)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Theme.accentSoft, in: Capsule())
                    .padding(.top, 4)
            }
        }
    }

    private var headlineLabel: String {
        let year = selectedYear ?? model.yearsInt
        let when = year == 0 ? "Today" : "In \(year) year\(year == 1 ? "" : "s")"
        if model.whatIfEnabled {
            return "\(when), adding \(Money.format(model.whatIfWeekly)) a week"
        }
        if model.usingBetEstimate {
            return "\(when), if you save the \(Money.format(model.baselineWeekly)) a week you used to bet"
        }
        return model.pace.weekly > 0 ? "\(when), at your current pace" : "\(when), with what you've saved so far"
    }

    private var chart: some View {
        Chart {
            ForEach(points) { point in
                AreaMark(x: .value("Year", point.year), y: .value("Total", point.total),
                         series: .value("Series", "growth"), stacking: .unstacked)
                    .foregroundStyle(
                        LinearGradient(colors: [Theme.accent.opacity(0.35), Theme.accent.opacity(0.04)],
                                       startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
            }
            ForEach(points) { point in
                AreaMark(x: .value("Year", point.year), y: .value("Saved", point.contributed),
                         series: .value("Series", "saved"), stacking: .unstacked)
                    .foregroundStyle(Theme.contributed.opacity(0.55))
                    .interpolationMethod(.monotone)
            }
            if model.whatIfEnabled {
                ForEach(model.pacePoints) { point in
                    LineMark(x: .value("Year", point.year), y: .value("Total", point.total),
                             series: .value("Series", "pace"))
                        .foregroundStyle(Theme.muted)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                        .interpolationMethod(.monotone)
                }
            }
            ForEach(points) { point in
                LineMark(x: .value("Year", point.year), y: .value("Total", point.total),
                         series: .value("Series", "total"))
                    .foregroundStyle(Theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if let shown {
                if selectedYear != nil {
                    RuleMark(x: .value("Year", shown.year))
                        .foregroundStyle(Theme.border)
                        .lineStyle(StrokeStyle(lineWidth: 1))
                }
                PointMark(x: .value("Year", shown.year), y: .value("Total", shown.total))
                    .symbolSize(90)
                    .foregroundStyle(Theme.accent)
                PointMark(x: .value("Year", shown.year), y: .value("Total", shown.total))
                    .symbolSize(25)
                    .foregroundStyle(.white)
            }
        }
        .chartXScale(domain: 0...max(1, model.yearsInt))
        .chartXAxis {
            AxisMarks(values: xTicks) { value in
                let year = value.as(Int.self) ?? 0
                AxisValueLabel(anchor: year == 0 ? .topLeading : (year == model.yearsInt ? .topTrailing : .top)) {
                    Text(year == 0 ? "Now" : "\(year)y")
                }
                .foregroundStyle(Theme.muted)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(Theme.border)
                AxisValueLabel {
                    if let dollars = value.as(Double.self) {
                        Text(Money.compact(dollars))
                    }
                }
                .foregroundStyle(Theme.muted)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { drag in
                                let x = drag.location.x - geo[proxy.plotAreaFrame].origin.x
                                if let year = proxy.value(atX: x, as: Double.self) {
                                    selectedYear = min(max(Int(year.rounded()), 0), model.yearsInt)
                                }
                            }
                            .onEnded { _ in selectedYear = nil }
                    )
            }
        }
        .frame(height: 210)
        .accessibilityElement()
        .accessibilityLabel("Projected savings over \(model.yearsInt) years")
        .accessibilityValue("\(Money.format(points.last?.total ?? 0)) after \(model.yearsInt) years")
    }

    /// About five evenly spaced year labels, always including now and the horizon.
    private var xTicks: [Int] {
        let years = max(1, model.yearsInt)
        let step = max(1, Int((Double(years) / 4).rounded()))
        var ticks = Array(stride(from: 0, to: years, by: step))
        if let last = ticks.last, years - last < step / 2, last != 0 { ticks.removeLast() }
        return ticks + [years]
    }

    private var legend: some View {
        HStack(spacing: 14) {
            legendItem(color: Theme.contributed, label: "What you saved")
            legendItem(color: Theme.accent, label: "With growth")
            if model.whatIfEnabled {
                HStack(spacing: 6) {
                    Rectangle().fill(Theme.muted).frame(width: 12, height: 1.5)
                    Text(model.usingBetEstimate ? "What you used to bet" : "Your pace")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.muted)
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(label)
        }
    }

    @ViewBuilder
    private var controls: some View {
        if model.whatIfEnabled {
            Stepper(value: $model.whatIfWeekly, in: 5...500, step: 5) {
                HStack {
                    Text("Add each week").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(Money.format(model.whatIfWeekly)).font(.headline).monospacedDigit()
                }
            }
        } else {
            HStack(spacing: 12) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .foregroundStyle(Theme.accent)
                    .frame(width: 36, height: 36)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    if model.usingBetEstimate {
                        Text("Based on the \(Money.format(model.baselineWeekly)) a week you used to bet")
                            .font(.subheadline.weight(.semibold))
                        Text("Once you start saving, this follows what you really put in.")
                            .font(.caption).foregroundStyle(Theme.muted)
                        Button("Change amount") { model.betEstimateWeekly = nil }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    } else if model.pace.weekly > 0 {
                        Text("You're redirecting about \(Money.format(model.pace.weekly)) a week")
                            .font(.subheadline.weight(.semibold))
                        Text("Based on your last \(model.pace.weeks) week\(model.pace.weeks == 1 ? "" : "s"). Updates automatically as you save.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    } else {
                        Text("Your pace starts with your first redirect")
                            .font(.subheadline.weight(.semibold))
                        Text("Each time you save instead of betting, this projection updates on its own.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                }
            }
        }

        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Time horizon").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(model.yearsInt) yrs").font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            Slider(value: $model.years, in: 1...40, step: 1)
                .tint(Theme.accent)
                .accessibilityLabel("Time horizon in years")
        }

        VStack(alignment: .leading, spacing: 6) {
            Text("Assumed return").font(.subheadline.weight(.semibold))
            PillPicker(options: [(4.0, "4% · Savings"), (7.0, "7% · Index fund")],
                       selection: $model.ratePercent)
        }
    }
}

/// Shown before there's any saving history: asks what they used to bet, so the
/// projection starts from something real instead of an empty chart.
struct BetEstimatePrompt: View {
    @EnvironmentObject private var model: AppModel
    @State private var custom = 75.0
    @State private var showCustom = false

    private let amounts: [Double] = [10, 25, 50, 100, 250, 500]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("See what your betting money could become")
                    .font(.title3.bold())
                Text("About how much did you bet in a typical week? Just a rough guess. It stays on your phone.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(amounts, id: \.self) { amount in
                    Button {
                        model.betEstimateWeekly = amount
                    } label: {
                        Text(Money.format(amount))
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(Theme.accentDeep)
                            .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }

            if showCustom {
                Stepper(value: $custom, in: 5...5_000, step: 5) {
                    Text("\(Money.format(custom)) a week").font(.headline).monospacedDigit()
                }
                Button("Use \(Money.format(custom)) a week") { model.betEstimateWeekly = custom }
                    .buttonStyle(PrimaryButtonStyle())
            } else {
                Button("Another amount") { showCustom = true }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
            }

            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(Theme.accent).accessibilityHidden(true)
                Text("Example: $50 a week, saved instead of bet, could grow to about \(Money.format(example)) in 20 years.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    private var example: Double {
        Projection.futureValue(principal: 0, monthlyContribution: Projection.monthlyContribution(fromWeekly: 50),
                               annualRatePercent: model.ratePercent, years: 20)
    }
}

/// "What could my money be worth?" The number that should stop someone mid-urge.
/// On the first screen (with a weekly amount to pick) and at the top of Home.
struct FutureValueHero: View {
    @EnvironmentObject private var model: AppModel
    /// The first screen passes its own weekly amount; Home uses the user's real numbers.
    var welcomeWeekly: Binding<Double>?
    var onOpen: (() -> Void)?
    @State private var appeared = false

    static let years = 20
    static let savingsRate = 4.0
    static let investedRate = 7.0
    static let choices: [Double] = [25, 50, 100, 250]

    private var isWelcome: Bool { welcomeWeekly != nil }
    private var weekly: Double { welcomeWeekly?.wrappedValue ?? model.baselineWeekly }
    private var principal: Double { isWelcome ? 0 : model.balance }
    private var points: [Projection.Point] {
        Projection.yearly(principal: principal, weekly: weekly, annualRatePercent: Self.savingsRate, years: Self.years)
    }
    private var total: Double { points.last?.total ?? 0 }
    private var invested: Double {
        Projection.futureValue(principal: principal, monthlyContribution: Projection.monthlyContribution(fromWeekly: weekly),
                               annualRatePercent: Self.investedRate, years: Self.years)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !isWelcome && model.needsBetEstimate {
                Text("What could your betting money be worth?").font(.title3.bold())
                Text("About how much did you bet in a typical week? A rough guess is fine. It stays on your phone.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
                chips(selected: nil) { model.betEstimateWeekly = $0 }
            } else {
                if isWelcome {
                    Text("How much do you bet in a typical week?")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
                    chips(selected: weekly) { welcomeWeekly?.wrappedValue = $0 }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(isWelcome ? "Saved instead, in \(Self.years) years that's" : "Keep it up, and in \(Self.years) years you could have")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                    Text(Money.format(appeared ? total : 0))
                        .font(Theme.display(isWelcome ? 46 : 40))
                        .foregroundStyle(Theme.accent)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                chart
                VStack(alignment: .leading, spacing: 4) {
                    Text(caption).font(.footnote).foregroundStyle(Theme.ink)
                    Text("Invested at \(Int(Self.investedRate))% instead, it could be about \(Money.format(invested)).")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
                if let onOpen {
                    Button(action: onOpen) {
                        Label("See your full projection", systemImage: "chevron.right")
                            .labelStyle(TrailingIconLabelStyle())
                            .font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(Theme.accent)
                }
                Text("Estimates, not guaranteed. \(Int(Self.savingsRate))% is a typical high-yield savings rate.")
                    .font(.caption2).foregroundStyle(Theme.muted)
            }
        }
        .card()
        .onAppear {
            withAnimation(.easeOut(duration: 1.1).delay(0.15)) { appeared = true }
        }
        .animation(.easeInOut(duration: 0.35), value: weekly)
        .accessibilityElement(children: .contain)
    }

    private var caption: String {
        let paidIn = Money.format(points.last?.contributed ?? 0)
        let growth = Money.format(points.last?.growth ?? 0)
        if isWelcome || model.usingBetEstimate {
            return "That's \(Money.format(weekly)) a week you'd otherwise lose: \(paidIn) put in, plus \(growth) of interest."
        }
        if model.pace.weekly > 0 {
            return "At your pace of about \(Money.format(model.pace.weekly)) a week: \(paidIn) put in, plus \(growth) of interest."
        }
        return "From what you've kept so far, plus \(growth) of interest."
    }

    private func chips(selected: Double?, choose: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 8) {
            ForEach(Self.choices, id: \.self) { value in
                let on = value == selected
                Button { choose(value) } label: {
                    Text(Money.format(value))
                        .font(.headline)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(on ? .white : Theme.accentDeep)
                        .background(on ? Theme.accent : Theme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityLabel("\(Money.format(value)) a week")
            }
        }
    }

    private var chart: some View {
        Chart {
            ForEach(points) { point in
                AreaMark(x: .value("Year", point.year), y: .value("Total", appeared ? point.total : 0),
                         series: .value("Series", "total"), stacking: .unstacked)
                    .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.35), Theme.accent.opacity(0.03)],
                                                    startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                AreaMark(x: .value("Year", point.year), y: .value("Put in", appeared ? point.contributed : 0),
                         series: .value("Series", "paid"), stacking: .unstacked)
                    .foregroundStyle(Theme.contributed.opacity(0.5))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Year", point.year), y: .value("Total", appeared ? point.total : 0),
                         series: .value("Series", "line"))
                    .foregroundStyle(Theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
        }
        .chartXScale(domain: 0...Self.years)
        .chartYScale(domain: 0...max(1, total * 1.05))
        .chartXAxis {
            AxisMarks(values: [0, Self.years / 2, Self.years]) { value in
                let year = value.as(Int.self) ?? 0
                AxisValueLabel(anchor: year == 0 ? .topLeading : (year == Self.years ? .topTrailing : .top)) {
                    Text(year == 0 ? "Now" : "\(year) yrs")
                }
                .foregroundStyle(Theme.muted)
            }
        }
        .chartYAxis(.hidden)
        .frame(height: 130)
        .accessibilityHidden(true)
    }
}

/// Text first, then the icon.
struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon.font(.caption.weight(.bold))
        }
    }
}
