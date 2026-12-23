import SwiftUI

/// "Contact the Redirect team": a message, and an optional email to reply to.
struct ContactView: View {
    @EnvironmentObject private var account: AccountModel
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""
    @State private var replyEmail = ""
    @State private var isSending = false
    @State private var sent = false
    @State private var errorMessage: String?
    @FocusState private var messageFocused: Bool

    static var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    private var canSend: Bool { !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending }

    var body: some View {
        NavigationStack {
            ScrollView {
                if sent { sentView } else { form }
            }
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .navigationTitle("Contact us")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(sent ? "Done" : "Cancel") { dismiss() } }
                if !sent {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Send") { Task { await send() } }.fontWeight(.semibold).disabled(!canSend)
                    }
                }
            }
            .onAppear {
                if replyEmail.isEmpty, let email = account.account?.email, !email.hasSuffix("privaterelay.appleid.com") {
                    replyEmail = email
                }
                messageFocused = true
            }
        }
        .tint(Theme.accent)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tell us what happened or what would make Redirect better. A real person reads every message.")
                .foregroundStyle(Theme.muted)
            TextField("Your message", text: $message, axis: .vertical)
                .lineLimit(6...12)
                .focused($messageFocused)
                .padding(14)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
            VStack(alignment: .leading, spacing: 6) {
                Text("Email for our reply (optional)").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                TextField("you@example.com", text: $replyEmail)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(14)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
            }
            if let errorMessage { Text(errorMessage).font(.footnote).foregroundStyle(.red) }
            Button { Task { await send() } } label: {
                if isSending { ProgressView().tint(.white) } else { Text("Send message") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!canSend)
            .opacity(canSend ? 1 : 0.5)
            Text("Please don't include bank details. If you need help right now, call 1-800-522-4700 any time.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .padding(20)
    }

    private var sentView: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(Theme.accent)
                .padding(.top, 40)
            Text("Thanks, it's sent").font(Theme.display(26))
            Text(replyEmail.isEmpty
                 ? "We read every message, and use them to make Redirect better."
                 : "We'll reply to \(replyEmail) as soon as we can.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.muted)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }

    private func send() async {
        guard canSend else { return }
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        let email = replyEmail.trimmingCharacters(in: .whitespaces)
        do {
            try await RedirectAPI.shared.sendSupportMessage(
                message.trimmingCharacters(in: .whitespacesAndNewlines),
                replyEmail: email.contains("@") ? email : nil,
                appVersion: Self.appVersion
            )
            withAnimation { sent = true }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
