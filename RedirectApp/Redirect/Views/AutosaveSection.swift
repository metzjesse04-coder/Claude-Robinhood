import SwiftUI

/// Step 4 of vault setup: pick the checking account to save from and agree,
/// once, to a weekly transfer. After that, "Save it instead" needs no trip to
/// one transfer per save: every save that week moves to the vault together.
struct AutosaveSection: View {
    @EnvironmentObject private var vault: VaultModel
    @State private var selectedID: String?
    @State private var legalName = ""
    @State private var agreed = false
    @State private var confirmOff = false

    var body: some View {
        if let autosave = vault.autosave, autosave.enabled {
            onView(autosave)
        } else {
            setupView
        }
    }

    // MARK: On

    private func onView(_ autosave: Autosave) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("On", systemImage: "checkmark.seal.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
            Text("Every \(weekday(autosave)), what you saved that week moves from **\(autosave.fromAccount?.label ?? "checking")** to your vault in one transfer.")
            if autosave.queuedCents > 0 {
                Text("\(Money.format(cents: autosave.queuedCents)) moves on \(autosave.nextSweepText).")
                    .foregroundStyle(Theme.muted)
            }
            if autosave.canRunNow == true {
                Button {
                    Task { await vault.runSweepNow() }
                } label: {
                    Label("Test: run this week's transfer now", systemImage: "hammer")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(vault.isBusy || autosave.queuedCents == 0)
                Text("Only on the test system, with Plaid's fake bank.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            Button("Turn off automatic saving", role: .destructive) { confirmOff = true }
                .font(.footnote.weight(.semibold))
                .confirmationDialog("Turn off automatic saving?", isPresented: $confirmOff, titleVisibility: .visible) {
                    Button("Turn off", role: .destructive) { Task { await vault.disableAutosave() } }
                } message: {
                    Text("New saves will move one at a time with "Move it now" instead. Anything already on its way still arrives.")
                }
        }
    }

    private func weekday(_ autosave: Autosave) -> String {
        autosave.nextSweepDate?.formatted(.dateTime.weekday(.wide)) ?? "Friday"
    }

    // MARK: Set up

    private var selected: BankAccount? {
        vault.checkingAccounts.first { $0.id == selectedID } ?? (vault.checkingAccounts.count == 1 ? vault.checkingAccounts.first : nil)
    }

    private var canTurnOn: Bool {
        selected != nil && agreed && legalName.trimmingCharacters(in: .whitespaces).count >= 2 && !vault.isBusy
    }

    @ViewBuilder
    private var setupView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Once a week, everything you saved moves from your checking to your vault in one Plaid transfer, with lower fees than one at a time.")

            Text("Save from").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
            if vault.checkingAccounts.isEmpty {
                Text("Link the checking account you'd like to save from.")
                    .foregroundStyle(Theme.muted)
            } else {
                ForEach(vault.checkingAccounts) { account in
                    checkingRow(account)
                }
            }
            Button {
                Task { await vault.linkBank(forAutosave: true) }
            } label: {
                Label(vault.checkingAccounts.isEmpty ? "Link your checking account" : "Link a different checking account",
                      systemImage: "building.columns")
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(vault.isBusy)

            if let from = selected, let to = vault.vaultAccount {
                TextField("Your full legal name", text: $legalName)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
                Text("Banks need the account holder's name for transfers.")
                    .font(.caption).foregroundStyle(Theme.muted)

                Toggle(isOn: $agreed) {
                    Text(consent(from: from, to: to))
                        .font(.caption)
                        .foregroundStyle(Theme.ink)
                }
                .toggleStyle(CheckboxToggleStyle())

                Button {
                    Task {
                        if await vault.enableAutosave(from: from, legalName: legalName.trimmingCharacters(in: .whitespaces)) {
                            agreed = false
                        }
                    }
                } label: {
                    if vault.isBusy { ProgressView().tint(.white) } else { Text("Turn on automatic saving") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canTurnOn)
                .opacity(canTurnOn || vault.isBusy ? 1 : 0.45)
            }
        }
    }

    private func consent(from: BankAccount, to: VaultSummary.Account) -> String {
        let vaultLabel = to.mask.map { "\(to.name) ••\($0)" } ?? to.name
        return "I authorize Redirect and its payments provider, Plaid, to debit my account \(from.label) once a week "
            + "for the total I chose to save that week (no more than $1,000), and to deposit the same amount into my "
            + "account \(vaultLabel). Transfers take 1–3 business days. I can turn this off any time in the app, "
            + "which stops future transfers. Redirect never keeps my money."
    }

    private func checkingRow(_ account: BankAccount) -> some View {
        let chosen = account.id == selected?.id
        return Button {
            selectedID = account.id
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.label).font(.subheadline.weight(.semibold))
                    Text("Checking" + (account.availableCents.map { " · " + Money.format(cents: $0) + " available" } ?? ""))
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(chosen ? Theme.accent : Theme.border)
            }
            .padding(14)
            .background(chosen ? Theme.accentSoft : Theme.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(chosen ? Theme.accent : Theme.border))
        }
        .buttonStyle(.plain)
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
