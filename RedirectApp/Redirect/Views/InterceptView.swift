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
    @State private var showAutosaveSetup = false
    @State private var moveResult: MoveNowResult?
    @State private var legalName = ""
    /// "Move it now" (true) or "I'll move it myself" (false). Remembered.
    @AppStorage("transfer.moveNow") private var moveNowChosen = true
    /// The checking account last used for "Move it now". Remembered.
    @AppStorage("transfer.fromAccountID") private var fromAccountID = ""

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

            if vault.canMoveNow { moveSection }

            VStack(spacing: 10) {
                Button {
                    Task { await send() }
                } label: {
                    if isSending { ProgressView().tint(Theme.ink) } else {
                        Text(mainButtonTitle)
                    }
                }
                .buttonStyle(PrimaryButtonStyle(background: Theme.mint, foreground: Theme.ink))
                .disabled(isSending || !readyToSend || amount < 1)
                .opacity(readyToSend || isSending ? 1 : 0.5)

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
        .sheet(isPresented: $showAutosaveSetup) {
            VaultSetupView(scrollToAutosave: true).environmentObject(vault)
        }
        .fullScreenCover(isPresented: $showRideItOut) {
            RideItOutView { dismiss() }.environmentObject(model)
        }
    }

    // MARK: Move it now

    /// Moving now applies: offered, chosen, and over the one-time minimum.
    private var movingNow: Bool {
        vault.canMoveNow && moveNowChosen && amount * 100 >= vault.oneTimeMinCents
    }

    private var fromAccount: BankAccount? {
        vault.checkingAccounts.first { $0.id == fromAccountID }
            ?? (vault.checkingAccounts.count == 1 ? vault.checkingAccounts.first : nil)
    }

    private var readyToSend: Bool {
        guard movingNow else { return true }
        return fromAccount != nil
            && (!vault.needsLegalName || legalName.trimmingCharacters(in: .whitespaces).count >= 2)
    }

    private var mainButtonTitle: String {
        if amount < 1 { return "Enter an amount" }
        if vault.vaultAccount == nil { return "I'm keeping this $\(amount)" }
        return movingNow ? "Move $\(amount) to my vault now" : "Save $\(amount) in my vault"
    }

    private var moveSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How it gets to your vault").font(.footnote.weight(.semibold)).foregroundStyle(Theme.mutedOnDark)
            HStack(spacing: 8) {
                choice("Move it now", selected: moveNowChosen) { moveNowChosen = true }
                choice("I'll move it myself", selected: !moveNowChosen) { moveNowChosen = false }
            }

            if moveNowChosen {
                if amount * 100 < vault.oneTimeMinCents {
                    Text("One-time transfers start at \(Money.format(cents: vault.oneTimeMinCents)), so fees don't eat into small saves.")
                        .font(.caption).foregroundStyle(Theme.mutedOnDark)
                } else {
                    fromPicker
                    if vault.needsLegalName && fromAccount != nil {
                        TextField("", text: $legalName,
                                  prompt: Text("Your full legal name").foregroundColor(Theme.mutedOnDark))
                            .textContentType(.name)
                            .textInputAutocapitalization(.words)
                            .padding(12)
                            .background(Theme.inkRaised, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.inkBorder))
                        Text("Banks need the account holder's name. We'll remember it.")
                            .font(.caption).foregroundStyle(Theme.mutedOnDark)
                    }
                    if let from = fromAccount, let to = vault.vaultAccount {
                        Text("By tapping Move, I authorize Redirect and its payments provider, Plaid, to move $\(amount) once from \(from.label) to \(to.name)\(to.mask.map { " ••\($0)" } ?? ""). It takes 1–3 business days. Redirect never keeps my money.")
                            .font(.caption2).foregroundStyle(Theme.mutedOnDark)
                    }
                }
            }

            Button {
                showAutosaveSetup = true
            } label: {
                Label("Or save automatically every week (fewer fees)", systemImage: "arrow.triangle.2.circlepath")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(Theme.mint)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.inkRaised, in: RoundedRectangle(cornerRadius: 16))
    }

    /// "From: Plaid Checking ••0000 ⌄", or a button to link one.
    @ViewBuilder
    private var fromPicker: some View {
        if vault.checkingAccounts.isEmpty {
            Button {
                Task { await vault.linkBank(forAutosave: true) }
            } label: {
                Label("Link the checking account to move it from", systemImage: "building.columns")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.inkBorder))
            }
            .foregroundStyle(.white)
            .disabled(vault.isBusy)
        } else {
            Menu {
                ForEach(vault.checkingAccounts) { account in
                    Button {
                        fromAccountID = account.id
                    } label: {
                        if account.id == fromAccount?.id {
                            Label(account.label, systemImage: "checkmark")
                        } else {
                            Text(account.label)
                        }
                    }
                }
                Divider()
                Button {
                    Task { await vault.linkBank(forAutosave: true) }
                } label: {
                    Label("Link another checking account", systemImage: "plus")
                }
            } label: {
                HStack {
                    Text("From").foregroundStyle(Theme.mutedOnDark)
                    Text(fromAccount?.label ?? "Choose a checking account")
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(Theme.mutedOnDark)
                }
                .font(.subheadline)
                .padding(12)
                .background(Theme.ink, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.inkBorder))
            }
            .accessibilityLabel("Move it from \(fromAccount?.label ?? "a checking account you choose")")
        }
    }

    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(selected ? Theme.mint : Theme.ink, in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(selected ? Theme.ink : .white)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Theme.mint : Theme.inkBorder))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
            } else if let autosave = vault.autosave, vault.autosaveOn {
                // Automatic saving: nothing else to do.
                VStack(alignment: .leading, spacing: 8) {
                    Label("On its way", systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundStyle(Theme.accent)
                    Text("Nothing else to do. On **\(autosave.nextSweepText)**, \(Money.format(cents: max(autosave.queuedCents, dollars * 100))) moves from \(autosave.fromAccount?.label ?? "your checking") to your vault in one transfer.")
                        .font(.subheadline)
                }
                .card()
            } else if let account = vault.vaultAccount {
                VStack(alignment: .leading, spacing: 10) {
                    Label("One more step", systemImage: "arrow.right.circle.fill")
                        .font(.headline).foregroundStyle(Theme.accent)
                    Text("Move $\(dollars) from checking to \(account.name)\(account.mask.map { " ••\($0)" } ?? "") in your bank's app. We'll tick it off when it arrives.")
                        .font(.subheadline)
                    if vault.autosave?.available == true {
                        Button {
                            showAutosaveSetup = true
                        } label: {
                            Label("Do this for me every week", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Text("Set it up once, and your saves move to your vault automatically.")
                            .font(.caption).foregroundStyle(Theme.muted)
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
                            showAutosaveSetup = true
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
                ProtectionChecklist(title: "Stop the next urge before it starts")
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
        .sheet(isPresented: $showAutosaveSetup) {
            VaultSetupView(scrollToAutosave: true).environmentObject(vault)
        }
    }

    @ViewBuilder
    private func moveResultCard(_ result: MoveNowResult, dollars: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            switch result.status {
            case "declined":
                Label("We couldn't move it right now", systemImage: "exclamationmark.circle.fill")
                    .font(.headline).foregroundStyle(Color(red: 0.70, green: 0.33, blue: 0.04))
                Text("\(result.message.map { "Plaid says \($0) " } ?? "")Your $\(dollars) still counts as saved. Move it from checking to your vault in your bank's app when you can, and we'll tick it off when it arrives.")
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
            Button {
                showAutosaveSetup = true
            } label: {
                Label("Do this automatically every week", systemImage: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(SecondaryButtonStyle())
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
        if movingNow {
            guard await confirmWithDeviceOwner() else { return }
        }
        isSending = true
        defer { isSending = false }
        model.redirect(cents: amount * 100)
        if movingNow, let from = fromAccount {
            fromAccountID = from.id
            let name = legalName.trimmingCharacters(in: .whitespaces)
            moveResult = await vault.moveNow(cents: amount * 100, from: from, legalName: name.isEmpty ? nil : name)
        } else {
            await vault.recordRedirect(cents: amount * 100)
        }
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
