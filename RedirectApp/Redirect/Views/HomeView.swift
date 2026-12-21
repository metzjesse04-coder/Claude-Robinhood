import SwiftUI
import Charts
import FamilyControls

/// Dashboard: emergency fund, streak, and the "in 40 years" projection.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @State private var showPicker = false
    @State private var showGuide = false
    @AppStorage(ProtectionChecklist.stateKey) private var stateDone = false
    @AppStorage(ProtectionChecklist.appsKey) private var appsDone = false
    @AppStorage(ProtectionChecklist.bankKey) private var bankDone = false

    private var guideStepsDone: Int { [stateDone, appsDone, bankDone].filter { $0 }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                balanceCard
                if guideStepsDone < ProtectionChecklist.stepCount {
                    guideCard
                }
                projectionCard

                Button {
                    showPicker = true
                } label: {
                    Label("Blocked apps and sites (\(screenTime.blockedItemCount))", systemImage: "lock.app.dashed")
                }
                .buttonStyle(PrimaryButtonStyle(background: Theme.card, foreground: Theme.ink))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border))

                if !screenTime.isAuthorized {
                    Text("Screen Time access is off, so apps aren't being blocked. Turn it back on in Settings › Screen Time.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                #if DEBUG
                Button("Simulate opening a betting app") { model.showIntercept = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(Color(hex: 0x8A3F06))
                #endif
            }
            .padding(20)
        }
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .familyActivityPicker(isPresented: $showPicker, selection: $screenTime.selection)
        .onChange(of: showPicker) { isShowing in
            if !isShowing { screenTime.saveAndApply() }
        }
        .sheet(isPresented: $showGuide) {
            ProtectionGuideView()
        }
    }

    /// Prompts the user through self-exclusion until all steps are checked off.
    private var guideCard: some View {
        Button {
            showGuide = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "hand.raised.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Stop bets before they happen").font(.subheadline.weight(.semibold))
                    Text("Self-exclusion guide · \(guideStepsDone) of \(ProtectionChecklist.stepCount) done")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        HStack {
            Text("Redirect").font(.title2.bold())
            Spacer()
            Label("\(model.streakDays) days gambling-free", systemImage: "checkmark.circle")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Theme.accentSoft, in: Capsule())
                .foregroundStyle(Theme.accentDeep)
        }
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Emergency fund").font(.footnote).foregroundStyle(Theme.mutedOnDark)
            Text(Money.format(cents: model.balanceCents)).font(Theme.display(40))
            Text("From \(model.redirects) urges redirected · 72-hr hold on withdrawals")
                .font(.caption).foregroundStyle(Theme.mutedOnDark)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(Theme.ink, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var projectionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("If you keep this up, in \(model.yearsInt) years")
                    .font(.footnote.weight(.medium)).foregroundStyle(Theme.muted)
                Text(Money.format(model.projectedTotal))
                    .font(Theme.display(36)).foregroundStyle(Theme.accent)
                Text("You put in \(Money.format(model.projectedContributed)) · growth adds \(Money.format(model.projectedTotal - model.projectedContributed))")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }

            Chart(model.chartPoints) { point in
                BarMark(x: .value("Year", "Yr \(point.year)"),
                        y: .value("Amount", point.contributed))
                    .foregroundStyle(by: .value("Part", "What you saved"))
                BarMark(x: .value("Year", "Yr \(point.year)"),
                        y: .value("Amount", point.growth))
                    .foregroundStyle(by: .value("Part", "Interest & growth"))
            }
            .chartForegroundStyleScale([
                "What you saved": Theme.contributed,
                "Interest & growth": Theme.accent,
            ])
            .chartYAxis(.hidden)
            .chartLegend(position: .bottom, alignment: .leading)
            .frame(height: 180)
            .accessibilityLabel("Projected savings growth over \(model.yearsInt) years")

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Time horizon").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(model.yearsInt) yrs").font(.subheadline.weight(.semibold))
                }
                Slider(value: $model.years, in: 1...40, step: 1)
                    .accessibilityLabel("Time horizon in years")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Assumed return").font(.subheadline.weight(.semibold))
                Picker("Assumed return", selection: $model.ratePercent) {
                    Text("4% · Savings").tag(4.0)
                    Text("7% · Index fund").tag(7.0)
                }
                .pickerStyle(.segmented)
            }

            Stepper(value: $model.weeklyDollars, in: 5...500, step: 5) {
                HStack {
                    Text("Avg. redirected per week").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(Money.format(model.weeklyDollars)).font(.headline)
                }
            }

            Text("Estimates only, not guaranteed. 4% reflects a high-yield savings rate; 7% reflects long-run stock index averages, which can lose value.")
                .font(.caption2).foregroundStyle(Theme.muted)
        }
        .card()
    }
}
