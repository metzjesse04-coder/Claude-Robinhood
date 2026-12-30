import SwiftUI

/// The Redirect Vault, set up once in three short steps:
///  1. link the savings account that becomes the vault,
///  2. choose the checking account saves come from,
///  3. approve Plaid transfers, once.
/// After that, saving is a single tap. When it's set up, this is where the
/// vault is managed.
struct VaultSetupView: View {
    @EnvironmentObject private var vault: VaultModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @Environment(\.dismiss) private var dismiss

    @State private var checkingID: String?
    @State private var legalName = ""
    @State private var agreed = false
    @State private var justFinished = false
    /// Changing the vault or the checking account from the manage screen.
    @State private var changingVault = false
    @State private var changingChecking = false
    @State private var confirmTurnOff = false
    @State private var showSavingsTips = false

    private enum Stage { case linkSavings, pickVault, pickChecking, approve, done, manage }

    private var stage: Stage {
        if justFinished { return .done }
        if vault.vaultAccount == nil || changingVault {
            return vault.depositAccounts.isEmpty ? .linkSavings : .pickVault
        }
        if !vault.transfersAvailable { return .manage }
        if vault.isReady && !changingChecking { return .manage }
        return chosenChecking == nil ? .pickChecking : .approve
    }

    private var chosenChecking: BankAccount? {
        vault.checkingAccounts.first { $0.id == checkingID }
    }

    private var stepNumber: Int? {
        switch stage {
        case .linkSavings, .pickVault: return 1
        case .pickChecking: return 2
        case .approve: return 3
        case .done, .manage: return nil
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let stepNumber, vault.transfersAvailable { progress(stepNumber) }
                    switch stage {
                    case .linkSavings: linkSavings
                    case .pickVault: pickVault
                    case .pickChecking: pickChecking
                    case .approve: approve
                    case .done: done
                    case .manage: manage
                    }
                    if let error = vault.errorMessage {
                        Text(error).font(.footnote).foregroundStyle(Color(red: 0.70, green: 0.33, blue: 0.04))
                    }
                }
                .padding(20)
                .animation(.easeInOut(duration: 0.2), value: stepNumber)
            }
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .navigationTitle(stage == .manage ? "Your vault" : "Set up your vault")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .onAppear(perform: preselect)
            .onChange(of: vault.accounts) { _ in preselect() }
        }
    }

    /// Picks the obvious choice so most people just tap Continue.
    private func preselect() {
        if checkingID == nil || chosenChecking == nil {
            let movable = vault.checkingAccounts.filter { $0.canMoveMoney != false }
            checkingID = vault.fromAccount?.id ?? (movable.count == 1 ? movable.first?.id : nil)
        }
        let savings = vault.depositAccounts.filter(\.isSavings)
        if vault.vaultAccount == nil, !vault.isBusy, savings.count == 1, let only = savings.first {
            Task { await vault.chooseVault(only) }
        }
    }

    // MARK: Step 1: the savings account

    private var linkSavings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "building.columns.fill")
                .font(.system(size: 30))
                .foregroundStyle(Theme.accent)
                .frame(width: 60, height: 60)
                .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 16))
            Text("Your vault is your own savings account").font(Theme.display(26))
            Text("When you save instead of betting, Redirect moves that money there for you. It's in your name, it earns interest, and Redirect never holds it.")
                .foregroundStyle(Theme.muted)

            Button {
                Task { await vault.linkBank() }
            } label: {
                if vault.isBusy { ProgressView().tint(.white) } else {
                    Label("Link my savings account", systemImage: "link")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(vault.isBusy)
            Text("You sign in to your bank through Plaid. Redirect never sees your password.")
                .font(.caption).foregroundStyle(Theme.muted)

            DisclosureGroup(isExpanded: $showSavingsTips) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Use a different bank from your everyday one, so the money isn't one tap away. Look for:")
                    bullet("FDIC-insured (or NCUA for credit unions)")
                    bullet("Around 4% interest a year and no monthly fees")
                    bullet("No debit card, so it can't be spent at a casino or in a betting app")
                    Text("Most online banks take about 10 minutes to open. Redirect isn't paid by any bank.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                .font(.subheadline)
                .padding(.top, 8)
            } label: {
                Text("Don't have a savings account yet?").font(.subheadline.weight(.semibold))
            }
            .tint(Theme.accent)
            .card()
        }
    }

    private var pickVault: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Which account is your vault?").font(Theme.display(26))
            Text("Pick the savings account your saves should go to.").foregroundStyle(Theme.muted)
            if !vault.depositAccounts.contains(where: \.isSavings) {
                Text("No savings account showed up from this bank. Link the bank that holds your savings account below. Using a checking account as your vault makes the money easy to spend.")
                    .font(.footnote)
                    .padding(12)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
            ForEach(vault.depositAccounts) { account in
                accountRow(account, selected: account.id == vault.vaultAccount?.id) {
                    Task {
                        await vault.chooseVault(account)
                        changingVault = false
                    }
                }
            }
            linkAnother("Link a different bank") { await vault.linkBank() }
        }
    }

    // MARK: Step 2: where saves come from

    private var pickChecking: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Where should saves come from?").font(Theme.display(26))
            Text("Usually your everyday checking account, the one you'd bet from.")
                .foregroundStyle(Theme.muted)
            if vault.checkingAccounts.isEmpty {
                Button {
                    Task { await vault.linkBank(forAutosave: true) }
                } label: {
                    if vault.isBusy { ProgressView().tint(.white) } else {
                        Label("Link my checking account", systemImage: "link")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(vault.isBusy)
            } else {
                ForEach(vault.checkingAccounts) { account in
                    if account.canMoveMoney == false {
                        reconnectRow(account)
                    } else {
                        accountRow(account, selected: account.id == checkingID) { checkingID = account.id }
                    }
                }
                linkAnother("Link a different checking account") { await vault.linkBank(forAutosave: true) }
            }
            if changingChecking {
                Button("Cancel") { changingChecking = false; checkingID = vault.fromAccount?.id }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
            }
        }
    }

    // MARK: Step 3: approve, once

    private var approve: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Approve transfers, once").font(Theme.display(26))
            Text("Then saving is one tap. Nothing moves unless you tap Save.")
                .foregroundStyle(Theme.muted)

            if let from = chosenChecking, let to = vault.vaultAccount {
                VStack(spacing: 0) {
                    route("From", from.label, icon: "creditcard")
                    Image(systemName: "arrow.down").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                        .padding(.vertical, 4)
                    route("To your vault", to.mask.map { "\(to.name) ••\($0)" } ?? to.name, icon: "building.columns")
                }
                .card()
                Button("Use a different checking account") { checkingID = nil }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)

                TextField("Your full legal name", text: $legalName)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
                Text("Banks need the account holder's name for transfers.")
                    .font(.caption).foregroundStyle(Theme.muted)

                Toggle(isOn: $agreed) {
                    Text(consent(from: from, to: to)).font(.caption).foregroundStyle(Theme.ink)
                }
                .toggleStyle(CheckboxToggleStyle())

                Button {
                    Task {
                        if await vault.enableAutosave(from: from, legalName: legalName.trimmingCharacters(in: .whitespaces)) {
                            agreed = false
                            changingChecking = false
                            justFinished = true
                        }
                    }
                } label: {
                    if vault.isBusy { ProgressView().tint(.white) } else { Text("Turn on my vault") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canApprove)
                .opacity(canApprove || vault.isBusy ? 1 : 0.45)
            }
        }
    }

    private var canApprove: Bool {
        agreed && legalName.trimmingCharacters(in: .whitespaces).count >= 2 && !vault.isBusy
    }

    private func consent(from: BankAccount, to: VaultSummary.Account) -> String {
        let vaultLabel = to.mask.map { "\(to.name) ••\($0)" } ?? to.name
        return "I authorize Redirect and its payments provider, Plaid, to debit my account \(from.label) for each "
            + "amount I choose to save in the app (no more than $1,000 at a time), right away when I tap Save, and to "
            + "deposit the same amount into my account \(vaultLabel). If a transfer can't go through, Redirect may try "
            + "again once a day. Most arrive the same business day. I can turn this off in the app, which stops future "
            + "transfers. Redirect never keeps my money."
    }

    private var done: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 76, height: 76)
                .background(Theme.accent, in: Circle())
                .padding(.top, 24)
            Text("Your vault is ready").font(Theme.display(28))
            Text("Next time you feel an urge, choose an amount and tap Save. Redirect moves it to your vault, and you watch it grow.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.muted)
            Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle()).padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Manage

    private var manage: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Balance").font(.footnote).foregroundStyle(Theme.muted)
                Text(vault.balanceCents.map { Money.format(cents: $0) } ?? "—").font(Theme.display(36))
                if let autosave = vault.autosave, vault.isReady {
                    if autosave.inTransitCents > 0 {
                        Label("\(Money.format(cents: autosave.inTransitCents)) on its way", systemImage: "arrow.right.circle")
                    }
                    if autosave.queuedCents > 0 {
                        Label("\(Money.format(cents: autosave.queuedCents)) moves \(autosave.nextSweepText)", systemImage: "calendar")
                    }
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.accentDeep)
            .card()

            VStack(alignment: .leading, spacing: 0) {
                manageRow("Vault", vault.vaultAccount.map { a in a.mask.map { "\(a.name) ••\($0)" } ?? a.name } ?? "—",
                          action: "Change") { changingVault = true }
                if vault.isReady {
                    Divider().padding(.vertical, 10)
                    manageRow("Saves come from", vault.autosave?.fromAccount?.label ?? "—", action: "Change") {
                        changingChecking = true
                        checkingID = nil
                    }
                }
            }
            .card()

            if vault.isReady {
                Label("Every save moves the moment you tap Save, on the fastest transfer your banks support.",
                      systemImage: "bolt.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accentDeep)
                    .card()

                if vault.autosave?.canRunNow == true {
                    Button {
                        Task { await vault.runSweepNow() }
                    } label: {
                        Label("Test: run this week's transfer now", systemImage: "hammer")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(vault.isBusy || (vault.autosave?.queuedCents ?? 0) == 0)
                }

                CoolingOffNote(thing: .transfers)
                if screenTime.pendingTurnOff(.transfers) == nil {
                    Button("Stop moving money", role: .destructive) { confirmTurnOff = true }
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .coolingOffDialog(.transfers, isPresented: $confirmTurnOff,
                                          title: "Stop moving money to your vault?",
                                          detail: "Saves would only be counted, not moved. Anything already on its way still arrives.")
                }
            } else if !vault.transfersAvailable {
                Text("Moving money for you is coming soon. For now, Redirect shows your vault's balance and counts every save.")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
        }
    }

    // MARK: Pieces

    private func progress(_ step: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(1...3, id: \.self) { i in
                Capsule().fill(i <= step ? Theme.accent : Theme.border).frame(height: 4)
            }
            Text("Step \(step) of 3").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                .fixedSize()
                .padding(.leading, 6)
        }
    }

    private func route(_ label: String, _ value: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.caption).foregroundStyle(Theme.muted)
                Text(value).font(.subheadline.weight(.semibold))
            }
            Spacer()
        }
    }

    private func manageRow(_ label: String, _ value: String, action: String, perform: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(Theme.muted)
                Text(value).font(.subheadline.weight(.semibold))
            }
            Spacer()
            Button(action, action: perform).font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
        }
    }

    private func accountRow(_ account: BankAccount, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.label).font(.subheadline.weight(.semibold))
                    Text((account.subtype ?? account.type).capitalized
                         + (account.currentCents.map { " · " + Money.format(cents: $0) } ?? ""))
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : Theme.border)
            }
            .padding(14)
            .background(selected ? Theme.accentSoft : Theme.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? Theme.accent : Theme.border))
        }
        .buttonStyle(.plain)
        .disabled(vault.isBusy)
    }

    /// Linked only to read (for bank watch): one more sign-in lets Redirect move money from it.
    private func reconnectRow(_ account: BankAccount) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(account.label).font(.subheadline.weight(.semibold))
                Text("Sign in once more so Redirect can move money from it")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            Spacer()
            Button("Reconnect") { Task { await vault.linkBank(forAutosave: true) } }
                .font(.footnote.weight(.bold))
                .foregroundStyle(Theme.accent)
                .disabled(vault.isBusy)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border))
    }

    private func linkAnother(_ title: String, _ link: @escaping () async -> Void) -> some View {
        Button {
            Task { await link() }
        } label: {
            Label(title, systemImage: "plus")
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.accent)
        .frame(minHeight: 44)
        .disabled(vault.isBusy)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•").foregroundStyle(Theme.accent)
            Text(text)
        }
    }
}

/// A square checkbox with the label beside it (iOS has no built-in one).
struct CheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(configuration.isOn ? Theme.accent : Theme.muted)
                configuration.label
                    .multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "Checked" : "Unchecked")
    }
}
