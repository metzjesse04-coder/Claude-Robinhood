import SwiftUI
import LocalAuthentication
import UIKit

/// The full intercept, opened from the shield's "Save it in Redirect" notification.
struct InterceptView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var vault: VaultModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @Environment(\.dismiss) private var dismiss

    @State private var amount = 50
    /// "Other": the amount typed in, in whole dollars.
    @State private var isCustom = false
    @State private var customText = ""
    @FocusState private var customFocused: Bool
    @State private var isSending = false
    @State private var savedAmount: Int?
    @State private var showRideItOut = false
    @State private var errorMessage: String?
    @State private var showVaultSetup = false
    @State private var moveResult: MoveNowResult?

    private let amounts = [10, 25, 50, 100]

    var body: some View {
        if let saved = savedAmount {
            savedScreen(saved)
        } else {
            interceptScreen
        }
    }

    // MARK: Intercept

    private var interceptScreen: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 22) {
            Image(systemName: "lock.fill")
                .font(.system(size: 26))
                .foregroundStyle(Theme.mint)
                .frame(width: 56, height: 56)
                .background(Theme.inkRaised, in: RoundedRectangle(cornerRadius: 16))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                Text("Don’t bet. Put it in Redirect instead.").font(Theme.display(32))
                Text(model.streakDays == 0
                     ? "This urge will pass. Turn it into savings instead."
                     : "You’ve gone \(model.streakDays) day\(model.streakDays == 1 ? "" : "s") without betting. Turn this urge into savings instead.")
                    .foregroundStyle(Theme.mutedOnDark)
            }

            if !model.reasons.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Remember why").font(.footnote.weight(.semibold)).foregroundStyle(Theme.mint)
                    ForEach(model.reasons, id: \.self) { reason in
                        Text("“\(reason)”").font(.headline)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.inkRaised, in: RoundedRectangle(cornerRadius: 14))
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("I was about to bet").font(.footnote.weight(.semibold)).foregroundStyle(Theme.mutedOnDark)
                HStack(spacing: 8) {
                    ForEach(amounts, id: \.self) { value in
                        let selected = !isCustom && value == amount
                        Button("$\(value)") {
                            isCustom = false
                            customFocused = false
                            amount = value
                        }
                            .font(.headline)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(selected ? Theme.mint : Theme.inkRaised,
                                        in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(selected ? Theme.ink : .white)
                            .overlay(RoundedRectangle(cornerRadius: 12)
                                .stroke(selected ? Theme.mint : Theme.inkBorder))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    Button("Other") {
                        isCustom = true
                        amount = Int(customText) ?? 0
                        customFocused = true
                    }
                    .font(.headline)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(isCustom ? Theme.mint : Theme.inkRaised, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(isCustom ? Theme.ink : .white)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(isCustom ? Theme.mint : Theme.inkBorder))
                    .accessibilityAddTraits(isCustom ? .isSelected : [])
                }
                if isCustom {
                    HStack(spacing: 4) {
                        Text("$").font(Theme.display(28)).foregroundStyle(Theme.mutedOnDark)
                        TextField("", text: $customText, prompt: Text("Amount").foregroundColor(Theme.mutedOnDark))
                            .font(Theme.display(28))
                            .keyboardType(.numberPad)
                            .focused($customFocused)
                            .onChange(of: customText) { text in
                                let digits = String(text.filter(\.isNumber).prefix(4))
                                if digits != text { customText = digits }
                                amount = min(Int(digits) ?? 0, 1_000)
                            }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Theme.inkRaised, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.mint))
                    Text("Up to $1,000 at a time.").font(.caption).foregroundStyle(Theme.mutedOnDark)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Saved instead, that $\(amount) could become")
                    .font(.footnote).foregroundStyle(Theme.mutedOnDark)
                Text(Money.format(model.futureValue(ofOneTime: Double(amount))))
                    .font(Theme.display(34)).foregroundStyle(Theme.mint)
                Text("in \(model.yearsInt) years at \(Int(model.ratePercent))% · estimate")
                    .font(.footnote).foregroundStyle(Theme.mutedOnDark)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.inkRaised, in: RoundedRectangle(cornerRadius: 16))

            if vault.vaultAccount != nil || vault.isAvailable { vaultLine }

            VStack(spacing: 10) {
                Button {
                    Task { await send() }
                } label: {
                    if isSending { ProgressView().tint(Theme.ink) } else {
                        Text(mainButtonTitle)
                    }
                }
                .buttonStyle(PrimaryButtonStyle(background: Theme.mint, foreground: Theme.ink))
                .disabled(isSending || amount < 1)

                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(Theme.warningText)
                }

                Link(destination: URL(string: "tel:18004262537")!) {
                    Text("Talk to someone: 1-800-GAMBLER")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.inkBorder))
                }
                .foregroundStyle(.white)

                Button { showRideItOut = true } label: {
                    Label("Ride it out instead (10 minutes)", systemImage: "wind")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.inkBorder))
                }
                .foregroundStyle(.white)

                Button("Close") { dismiss() }
                    .font(.footnote)
                    .frame(minHeight: 44)
                    .foregroundStyle(Theme.mutedOnDark)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.ink.ignoresSafeArea())
        .foregroundStyle(.white)
        .sheet(isPresented: $showVaultSetup) {
            VaultSetupView().environmentObject(vault).environmentObject(screenTime)
        }
        .fullScreenCover(isPresented: $showRideItOut) {
            RideItOutView { dismiss() }.environmentObject(model)
        }
    }

    // MARK: Where the money goes

    private var cents: Int { amount * 100 }

    private var mainButtonTitle: String {
        if amount < 1 { return "Enter an amount" }
        return vault.isReady ? "Save $\(amount) to my vault" : "I'm keeping this $\(amount)"
    }

    /// One quiet line about where the money goes; no choices to make here.
    @ViewBuilder
    private var vaultLine: some View {
        if vault.isReady, let to = vault.vaultAccount {
            HStack(spacing: 12) {
                Image(systemName: "building.columns.fill").foregroundStyle(Theme.mint).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Goes to \(to.mask.map { "\(to.name) ••\($0)" } ?? to.name)")
                        .font(.subheadline.weight(.semibold))
                    Text(vault.movesNow(cents: cents)
                         ? "Moves now from \(vault.autosave?.fromAccount?.label ?? "your checking"), with Plaid"
                         : "Moves \(vault.autosave?.nextSweepText ?? "this week") with your other saves, with Plaid")
                        .font(.caption).foregroundStyle(Theme.mutedOnDark)
                }
                Spacer()
            }
            .padding(14)
            .background(Theme.inkRaised, in: RoundedRectangle(cornerRadius: 14))
        } else if vault.needsFinishing || (vault.vaultAccount == nil && vault.isAvailable) {
            Button { showVaultSetup = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "building.columns").foregroundStyle(Theme.mint).accessibilityHidden(true)
                    Text(vault.needsFinishing ? "Finish your vault so this money really moves"
                                              : "Set up your vault so this becomes real savings")
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.mutedOnDark)
                }
                .padding(14)
                .background(Theme.inkRaised, in: RoundedRectangle(cornerRadius: 14))
            }
            .foregroundStyle(.white)
        }
    }

    // MARK: Saved

    private func savedScreen(_ dollars: Int) -> some View {
        ScrollView {
        VStack(spacing: 18) {
            Image(systemName: "checkmark")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 76, height: 76)
                .background(Theme.accent, in: Circle())
                .padding(.top, 36)
                .accessibilityHidden(true)
            Text("$\(dollars) saved, not bet.").font(Theme.display(30))
            Text("Left to grow, that one choice could be worth **\(Money.format(model.futureValue(ofOneTime: Double(dollars))))** in \(model.yearsInt) years.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.muted)

            let urgeIndex = model.urges.count - 1
            TriggerPicker { model.setTrigger($0, forUrgeAt: urgeIndex) }
                .card()

            if let result = moveResult {
                moveResultCard(result, dollars: dollars)
            } else if let autosave = vault.autosave, vault.isReady {
                VStack(alignment: .leading, spacing: 8) {
                    Label("On its way", systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundStyle(Theme.accent)
                    Text("Nothing else to do. On **\(autosave.nextSweepText)**, this week's saves move from \(autosave.fromAccount?.label ?? "your checking") to your vault in one transfer.")
                        .font(.subheadline)
                }
                .card()
            } else if vault.vaultAccount != nil {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Counted as kept", systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundStyle(Theme.accent)
                    if vault.needsFinishing {
                        Text("Finish your vault and next time this money moves there for you.")
                            .font(.subheadline)
                        Button { showVaultSetup = true } label: {
                            Label("Finish my vault", systemImage: "building.columns")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    } else {
                        Text("Moving money for you is coming soon. This save counts toward what you've kept from betting.")
                            .font(.subheadline)
                    }
                }
                .card()
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        stat("Kept from betting", Money.format(cents: model.balanceCents))
                        stat("Urges redirected", "\(model.redirects)")
                    }
                    if vault.isAvailable {
                        Divider()
                        Text("Want it to be real savings? Link a savings account and Redirect can move this money there for you.")
                            .font(.footnote).foregroundStyle(Theme.muted)
                        Button {
                            showVaultSetup = true
                        } label: {
                            Label("Set up my vault", systemImage: "building.columns")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .card()
            }

            // The best moment to ask: they just felt an urge and beat it.
            if !(screenTime.isAuthorized && screenTime.blockedItemCount > 0) {
                SetupChecklist(title: "Stop the next urge before it starts")
            }

            if vault.vaultAccount != nil, model.redirects > 1 {
                Text("That's \(model.redirects) urges turned into \(Money.format(cents: model.balanceCents)) kept.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accentDeep)
            }

            Button("Back to home") { dismiss() }
                .buttonStyle(PrimaryButtonStyle(background: Theme.ink))
                .padding(.top, 8)
        }
        .padding(24)
        }
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .sheet(isPresented: $showVaultSetup) {
            VaultSetupView().environmentObject(vault).environmentObject(screenTime)
        }
    }

    @ViewBuilder
    private func moveResultCard(_ result: MoveNowResult, dollars: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            switch result.status {
            case "declined":
                Label("We couldn't move it right now", systemImage: "exclamationmark.circle.fill")
                    .font(.headline).foregroundStyle(Color(red: 0.70, green: 0.33, blue: 0.04))
                Text("\(result.message.map { "Plaid says \($0) " } ?? "")Nothing moved yet. Redirect will try again with this week's transfer, and your $\(dollars) already counts as kept.")
                    .font(.subheadline)
            case "completed":
                Label("In your vault", systemImage: "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(Theme.accent)
                Text("$\(dollars) moved from \(result.fromAccount.label) to your vault. (Test system: real transfers take 1–3 business days.)")
                    .font(.subheadline)
            default:
                Label("On its way", systemImage: "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(Theme.accent)
                Text("$\(dollars) is moving from \(result.fromAccount.label) to your vault. It usually arrives in 1–3 business days. Nothing else to do.")
                    .font(.subheadline)
            }
        }
        .card()
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(Theme.muted)
            Text(value).font(.title3.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Actions

    private func send() async {
        errorMessage = nil
        guard amount >= 1 else { return }
        customFocused = false
        // Face ID only when money actually moves; recording a save needs no extra step.
        if vault.movesNow(cents: cents) {
            guard await confirmWithDeviceOwner() else { return }
        }
        isSending = true
        defer { isSending = false }
        model.redirect(cents: cents)
        // Moves now with Plaid, or joins this week's Plaid transfer.
        moveResult = await vault.save(cents: cents)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { savedAmount = amount }
    }

    /// Face ID / Touch ID / passcode before money moves.
    private func confirmWithDeviceOwner() async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return true // No passcode set on this device; nothing to check against.
        }
        return (try? await context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: "Confirm moving $\(amount) to your vault"
        )) ?? false
    }
}
