import SwiftUI

/// Setting up a Redirect Vault: open a separate high-yield savings account,
/// link your banks with Plaid, pick which account is the vault, and (optionally)
/// turn on automatic saving from a checking account.
struct VaultSetupView: View {
    @EnvironmentObject private var vault: VaultModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("vault.openedSavings") private var openedSavings = false
    /// Opened from "Do this for me every week": jump straight to step 4.
    private let scrollToAutosave: Bool

    init(scrollToAutosave: Bool = false) {
        self.scrollToAutosave = scrollToAutosave
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Your vault is a savings account in your name. Redirect shows its balance and tracks what you save. It never keeps your money.")
                        .foregroundStyle(Theme.muted)

                    step(1, "Open a high-yield savings account", done: openedSavings) {
                        Text("Use a different bank from your everyday one, so the money isn't one tap away. Look for:")
                        bullet("FDIC-insured (or NCUA for credit unions)")
                        bullet("A high interest rate, around 4% a year, and no monthly fees")
                        bullet("No debit card: money can't be spent at a casino or in a betting app")
                        Text("Most online banks let you open one in about 10 minutes. Redirect isn't paid by any bank.")
                            .font(.caption).foregroundStyle(Theme.muted)
                        Toggle("I have a savings account to use", isOn: $openedSavings)
                            .font(.subheadline.weight(.semibold))
                            .tint(Theme.accent)
                    }

                    step(2, "Link your bank accounts", done: vault.hasLinkedBank) {
                        Text("Sign in through Plaid, which banks use to connect apps safely. Link the bank with your vault account. You can also link your everyday bank to spot betting charges.")
                        Button {
                            Task { await vault.linkBank() }
                        } label: {
                            if vault.isBusy { ProgressView().tint(.white) } else {
                                Label(vault.hasLinkedBank ? "Link another bank" : "Link a bank", systemImage: "building.columns")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(vault.isBusy)
                        Text("Redirect can see balances and transactions, never your password. Unlink any time.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }

                    step(3, "Choose your vault", done: vault.vaultAccount != nil) {
                        if vault.depositAccounts.isEmpty {
                            Text("Link a bank first, then pick the savings account to use.")
                                .foregroundStyle(Theme.muted)
                        } else {
                            ForEach(vault.depositAccounts) { account in
                                accountRow(account)
                            }
                        }
                    }

                    if vault.vaultAccount != nil, vault.autosave?.available == true {
                        step(4, "Save automatically", done: vault.autosaveOn) {
                            AutosaveSection()
                        }
                        .id("autosave")
                    }

                    if let error = vault.errorMessage {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                }
                .padding(20)
            }
            .onAppear {
                if scrollToAutosave {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        withAnimation { proxy.scrollTo("autosave", anchor: .top) }
                    }
                }
            }
            }
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .navigationTitle("Set up your vault")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }

    private func accountRow(_ account: BankAccount) -> some View {
        let chosen = account.id == vault.vaultAccount?.id
        return Button {
            Task { await vault.chooseVault(account) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.label).font(.subheadline.weight(.semibold))
                    Text((account.subtype ?? account.type).capitalized + (account.currentCents.map { " · " + Money.format(cents: $0) } ?? ""))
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
        .disabled(vault.isBusy)
    }

    private func step<Content: View>(_ number: Int, _ title: String, done: Bool,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(done ? Theme.accent : Theme.accentSoft).frame(width: 28, height: 28)
                    if done {
                        Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
                    } else {
                        Text("\(number)").font(.subheadline.weight(.bold)).foregroundStyle(Theme.accentDeep)
                    }
                }
                Text(title).font(.headline)
            }
            content().font(.subheadline)
        }
        .card()
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•").foregroundStyle(Theme.accent)
            Text(text)
        }
    }
}
