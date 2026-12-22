import AuthenticationServices
import SwiftUI

/// "Save your progress": create an account with Apple or an email code, or sign
/// back in to an existing one. Shown in onboarding (skippable) and from Settings.
struct SignUpView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountModel
    @EnvironmentObject private var vault: VaultModel

    /// Onboarding: shows "Continue without an account". `finish` is called when done either way.
    private let onboarding: Bool
    private let finish: () -> Void

    init(onboarding: Bool = false, finish: @escaping () -> Void) {
        self.onboarding = onboarding
        self.finish = finish
    }

    @State private var showEmail = false
    @State private var email = ""
    @State private var code = ""
    @State private var codeSentTo: String?
    @State private var welcomeBack = false
    @FocusState private var focused: Field?

    private enum Field { case email, code }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if welcomeBack {
                    welcomeBackView
                } else {
                    header
                    benefits
                    buttons
                    if let error = account.errorMessage {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if onboarding && !welcomeBack {
                Button("Continue without an account") { finish() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.bottom, 8)
                    .background(Theme.ground)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showEmail)
        .animation(.easeInOut(duration: 0.2), value: codeSentTo)
    }

    // MARK: Pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.system(size: 40))
                .foregroundStyle(Theme.accent)
                .padding(.top, onboarding ? 16 : 0)
                .accessibilityHidden(true)
            Text("Save your progress").font(Theme.display(28))
            Text("Create a free account so your streak, saves and vault are safe if you lose or change your phone. Already have one? Sign in the same way.")
                .foregroundStyle(Theme.muted)
        }
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 12) {
            point("arrow.clockwise.icloud", "Get everything back on a new phone or after reinstalling")
            point("eye.slash", "Private: use Hide My Email if you like. No ads, nothing sold")
            point("lock", "No password to remember")
        }
        .card()
    }

    @ViewBuilder
    private var buttons: some View {
        VStack(spacing: 12) {
            SignInWithAppleButton(.continue) { request in
                account.prepare(request)
            } onCompletion: { result in
                Task {
                    if let outcome = await account.completeApple(result) { await succeeded(outcome) }
                }
            }
            .signInWithAppleButtonStyle(.black)
            .frame(height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .disabled(account.isBusy)

            if account.emailAvailable {
                if showEmail { emailForm } else {
                    Button {
                        showEmail = true
                        focused = .email
                    } label: {
                        Label("Continue with email", systemImage: "envelope.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle(background: Theme.card, foreground: Theme.ink))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border))
                }
            }

            if account.isBusy { ProgressView().padding(.top, 4) }
        }
    }

    @ViewBuilder
    private var emailForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let sentTo = codeSentTo {
                Text("We sent a 6-digit code to **\(sentTo)**.").font(.subheadline)
                field(TextField("6-digit code", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .focused($focused, equals: .code)
                    .onChange(of: code) { value in
                        let digits = String(value.filter(\.isNumber).prefix(6))
                        if digits != value { code = digits }
                        if digits.count == 6 { Task { await verify() } }
                    })
                Button("Verify") { Task { await verify() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(code.count != 6 || account.isBusy)
                    .opacity(code.count == 6 ? 1 : 0.5)
                HStack {
                    Button("Use a different email") { codeSentTo = nil; code = "" }
                    Spacer()
                    Button("Send a new code") { Task { _ = await account.sendCode(to: sentTo) } }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
            } else {
                field(TextField("you@example.com", text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .focused($focused, equals: .email)
                    .onSubmit { Task { await sendCode() } })
                Button("Send me a code") { Task { await sendCode() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!email.contains("@") || account.isBusy)
                    .opacity(email.contains("@") ? 1 : 0.5)
                Text("We'll only email you sign-in codes and important account messages.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .card()
    }

    private var welcomeBackView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44)).foregroundStyle(Theme.accent)
                .padding(.top, onboarding ? 24 : 0)
            Text("Welcome back").font(Theme.display(28))
            Text("Your account is back on this phone: \(model.streakDays)-day streak, \(Money.format(cents: model.balanceCents)) kept from betting\(vault.vaultAccount == nil ? "" : ", and your vault").")
                .foregroundStyle(Theme.muted)
            if onboarding {
                Text("Next, pick the betting apps to block on this phone. Blocks don't carry over between phones.")
                    .font(.subheadline)
            }
            Button(onboarding ? "Continue" : "Done") { finish() }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 8)
        }
    }

    // MARK: Actions

    private func sendCode() async {
        let trimmed = email.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("@") else { return }
        if await account.sendCode(to: trimmed) {
            codeSentTo = trimmed.lowercased()
            focused = .code
        }
    }

    private func verify() async {
        guard let sentTo = codeSentTo, code.count == 6, !account.isBusy else { return }
        if let outcome = await account.verify(email: sentTo, code: code) {
            await succeeded(outcome)
        } else {
            code = ""
        }
    }

    /// Signed in. If an existing account came back, restore its progress and banks.
    private func succeeded(_ restoredProgress: Progress?) async {
        if account.restoredAccount {
            if let restoredProgress { model.restore(restoredProgress) }
            account.backUp(model.progress) // now includes anything saved on this phone before
            await vault.refresh()
            welcomeBack = true
        } else {
            account.backUp(model.progress)
            finish()
        }
    }

    private func field<F: View>(_ content: F) -> some View {
        content
            .font(.body)
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
    }

    private func point(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
                .frame(width: 32, height: 32)
                .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            Text(text).font(.subheadline.weight(.medium))
        }
    }
}
