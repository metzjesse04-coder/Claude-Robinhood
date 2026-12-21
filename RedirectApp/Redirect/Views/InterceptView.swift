import SwiftUI
import LocalAuthentication

/// The full intercept, opened from the shield's "Save it in Redirect" notification.
struct InterceptView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var vault: VaultModel
    @Environment(\.dismiss) private var dismiss

    @State private var amount = 50
    @State private var isSending = false
    @State private var savedAmount: Int?
    @State private var showCooldown = false
    @State private var errorMessage: String?
    @State private var showAutosaveSetup = false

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
        VStack(alignment: .leading, spacing: 22) {
            Image(systemName: "lock.fill")
                .font(.system(size: 26))
                .foregroundStyle(Theme.mint)
                .frame(width: 56, height: 56)
                .background(Theme.inkRaised, in: RoundedRectangle(cornerRadius: 16))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                Text("Don’t bet. Put it in Redirect instead.").font(Theme.display(32))
                Text("You’ve gone \(model.streakDays) days without betting. Turn this urge into savings instead.")
                    .foregroundStyle(Theme.mutedOnDark)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("I was about to bet").font(.footnote.weight(.semibold)).foregroundStyle(Theme.mutedOnDark)
                HStack(spacing: 8) {
                    ForEach(amounts, id: \.self) { value in
                        let selected = value == amount
                        Button("$\(value)") { amount = value }
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(selected ? Theme.mint : Theme.inkRaised,
                                        in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(selected ? Theme.ink : .white)
                            .overlay(RoundedRectangle(cornerRadius: 12)
                                .stroke(selected ? Theme.mint : Theme.inkBorder))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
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

            Spacer(minLength: 0)

            VStack(spacing: 10) {
                Button {
                    Task { await send() }
                } label: {
                    if isSending { ProgressView().tint(Theme.ink) } else {
                        Text(vault.vaultAccount == nil ? "Send $\(amount) to my emergency fund" : "Save $\(amount) in my vault")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(background: Theme.mint, foreground: Theme.ink))
                .disabled(isSending)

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

                if showCooldown {
                    Text("It stays blocked for now. Urges usually peak and pass within 15–20 minutes. Try a walk, a glass of water, or a call to someone you trust.")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.warningText)
                } else {
                    Button("I still want to open it") { showCooldown = true }
                        .font(.footnote)
                        .underline()
                        .frame(minHeight: 44)
                        .foregroundStyle(Theme.mutedOnDark)
                }

                Button("Close") { dismiss() }
                    .font(.footnote)
                    .frame(minHeight: 44)
                    .foregroundStyle(Theme.mutedOnDark)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.ink.ignoresSafeArea())
        .foregroundStyle(.white)
    }

    // MARK: Saved

    private func savedScreen(_ dollars: Int) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 76, height: 76)
                .background(Theme.accent, in: Circle())
                .padding(.top, 60)
                .accessibilityHidden(true)
            Text("$\(dollars) saved, not bet.").font(Theme.display(30))
            Text("Left to grow, that one choice could be worth **\(Money.format(model.futureValue(ofOneTime: Double(dollars))))** in \(model.yearsInt) years.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.muted)

            if let autosave = vault.autosave, vault.autosaveOn {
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
                .sheet(isPresented: $showAutosaveSetup) {
                    VaultSetupView(scrollToAutosave: true).environmentObject(vault)
                }
            } else {
                HStack {
                    stat("Emergency fund", Money.format(cents: model.balanceCents))
                    stat("Urges redirected", "\(model.redirects)")
                }
                .card()
            }

            Spacer()
            Button("Back to home") { dismiss() }
                .buttonStyle(PrimaryButtonStyle(background: Theme.ink))
        }
        .padding(24)
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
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
        guard await confirmWithDeviceOwner() else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await model.redirect(cents: amount * 100)
            await vault.recordRedirect(cents: amount * 100)
            savedAmount = amount
        } catch {
            errorMessage = error.localizedDescription
        }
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
            localizedReason: "Confirm the transfer to your emergency fund"
        )) ?? false
    }
}
