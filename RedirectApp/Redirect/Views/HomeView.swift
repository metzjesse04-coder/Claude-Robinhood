import SwiftUI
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
                ProjectionCard()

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
}
