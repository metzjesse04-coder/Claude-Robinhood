import SwiftUI

/// Settings: progress, notifications, vault and banks, privacy, and deleting your data.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @EnvironmentObject private var vault: VaultModel
    @EnvironmentObject private var account: AccountModel
    @EnvironmentObject private var protect: ProtectModel
    @Environment(\.dismiss) private var dismiss
    @State private var showSignUp = false
    @State private var showReasons = false
    @State private var showGoal = false
    @State private var confirmSignOut = false
    @State private var showVaultSetup = false
    @State private var showStreak = false
    @State private var confirmDelete = false
    @State private var deleteError: String?
    @State private var checkInsOn = PrimeTimeCheckIns.isOn

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    var body: some View {
        NavigationStack {
            List {
                if account.isAvailable {
                    Section {
                        if account.isSignedIn {
                            row("Signed in", value: account.displayName, icon: "person.crop.circle.fill")
                            Button("Sign out") { confirmSignOut = true }
                                .foregroundStyle(Theme.accent)
                        } else {
                            Button { showSignUp = true } label: {
                                row("Create an account or sign in", value: "", icon: "person.crop.circle.badge.plus",
                                    chevron: true)
                            }
                        }
                    } header: {
                        Text("Account")
                    } footer: {
                        Text(account.isSignedIn
                             ? "Your streak, saves and vault are backed up to your account."
                             : "Free. Keeps your streak, saves and vault safe if you change phones.")
                    }
                }

                Section("Your progress") {
                    Button { showStreak = true } label: {
                        row("Bet-free streak", value: "\(model.streakDays) day\(model.streakDays == 1 ? "" : "s")",
                            icon: "flame.fill", chevron: true)
                    }
                    row("Best streak", value: "\(model.bestStreakDays) day\(model.bestStreakDays == 1 ? "" : "s")",
                        icon: "trophy.fill")
                    row("Kept from betting", value: Money.format(cents: model.balanceCents), icon: "banknote.fill")
                    row("Urges redirected", value: "\(model.redirects)", icon: "arrow.uturn.right")
                    Button { showReasons = true } label: {
                        row("Your why", value: model.reasons.isEmpty ? "Add" : "\(model.reasons.count)",
                            icon: "heart.text.square.fill", chevron: true)
                    }
                    Button { showGoal = true } label: {
                        row("Savings goal", value: model.goal.map { Money.format(cents: $0.cents) } ?? "Add",
                            icon: "target", chevron: true)
                    }
                }

                Section {
                    row("Notifications", value: screenTime.alertsAllowed ? "On" : "Off", icon: "bell.fill")
                    if !screenTime.alertsAllowed {
                        Button("Turn on notifications") { Task { await screenTime.fixAlerts() } }
                    }
                    Toggle(isOn: $checkInsOn) {
                        Label("Evening and weekend check-ins", systemImage: "moon.stars.fill")
                    }
                    .tint(Theme.accent)
                    .onChange(of: checkInsOn) { on in
                        PrimeTimeCheckIns.isOn = on
                        Task { await PrimeTimeCheckIns.schedule(streakDays: model.streakDays, reasons: model.reasons) }
                    }
                } footer: {
                    Text("Notifications are needed for the \"Save it in Redirect\" button on blocked apps. Check-ins arrive just before the times urges tend to hit: 7:45 pm each evening, and 11:45 am Saturday and 12:45 pm Sunday.")
                }

                if vault.isAvailable {
                    Section {
                        Button { showVaultSetup = true } label: {
                            row("Your vault",
                                value: vault.isReady ? "On" : (vault.vaultAccount == nil ? "Not set up" : "Finish setup"),
                                icon: "building.columns.fill", chevron: true)
                        }
                    } footer: {
                        Text("Redirect sees balances and transactions through Plaid, never your bank password, and never keeps your money.")
                    }
                }

                Section("About") {
                    if let url = RedirectAPI.privacyURL {
                        Link(destination: url) {
                            row("Privacy policy", value: "", icon: "hand.raised.fill", chevron: true)
                        }
                    }
                    Link(destination: URL(string: "tel:18005224700")!) {
                        row("National Problem Gambling Helpline", value: "", icon: "phone.fill", chevron: true)
                    }
                    row("Version", value: version, icon: "info.circle.fill")
                }

                Section {
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        if vault.isBusy { ProgressView() } else { Text("Delete my data") }
                    }
                    if let deleteError {
                        Text(deleteError).font(.footnote).foregroundStyle(.red)
                    }
                } footer: {
                    Text("Removes everything Redirect stores on this phone and on our server, unlinks your banks, and turns off your blocks. Your money stays in your own bank accounts.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showVaultSetup) { VaultSetupView().environmentObject(vault).environmentObject(screenTime) }
            .sheet(isPresented: $showStreak) { StreakView().environmentObject(model) }
            .sheet(isPresented: $showReasons) { ReasonsEditor().environmentObject(model) }
            .sheet(isPresented: $showGoal) { GoalEditor().environmentObject(model) }
            .sheet(isPresented: $showSignUp) {
                NavigationStack {
                    SignUpView { showSignUp = false }
                        .background(Theme.ground.ignoresSafeArea())
                        .foregroundStyle(Theme.ink)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { showSignUp = false }
                            }
                        }
                }
                .environmentObject(model)
                .environmentObject(account)
                .environmentObject(vault)
            }
            .confirmationDialog("Sign out of this phone?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out") {
                    Task {
                        await account.signOut()
                        await vault.refresh()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your account, vault and banks stay saved. Sign in again any time to get them back. Your blocks stay on.")
            }
            .confirmationDialog("Delete all your Redirect data?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete my data", role: .destructive) { Task { await deleteEverything() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This can't be undone. Your blocks turn off too. If this is an urge, give it 15 minutes first.")
            }
        }
        .tint(Theme.accent)
    }

    private func deleteEverything() async {
        deleteError = nil
        guard await vault.deleteAccount() else {
            deleteError = "We couldn't reach the server, so nothing was deleted. Check your connection and try again."
            return
        }
        screenTime.removeAllShields()
        Task { await protect.forget() }
        account.forget()
        model.resetAll()
        dismiss()
    }

    private func row(_ title: String, value: String, icon: String, chevron: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.footnote)
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 7))
                .accessibilityHidden(true)
            Text(title).foregroundStyle(Theme.ink)
            Spacer()
            Text(value).foregroundStyle(Theme.muted).monospacedDigit()
            if chevron {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.border)
            }
        }
    }
}

/// The streak, the best run, and a kind way to start again after a slip.
struct StreakView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmSlip = false
    @State private var restarted = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 6) {
                        Text("\(model.streakDays)")
                            .font(Theme.display(72))
                            .foregroundStyle(Theme.accent)
                            .contentTransition(.numericText())
                        Text(model.streakDays == 1 ? "day bet-free" : "days bet-free")
                            .font(.headline).foregroundStyle(Theme.muted)
                    }
                    .padding(.top, 24)

                    HStack {
                        stat("Best streak", "\(model.bestStreakDays) day\(model.bestStreakDays == 1 ? "" : "s")")
                        stat("Kept from betting", Money.format(cents: model.balanceCents))
                    }
                    .card()

                    if restarted {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Day one, again", systemImage: "sunrise.fill")
                                .font(.headline).foregroundStyle(Theme.accent)
                            Text("Telling the truth about a slip is a strong move. Your savings and your best streak are still here.")
                                .font(.subheadline)
                        }
                        .card()
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Had a slip?").font(.headline)
                            Text("It happens, and it doesn't erase your progress. Start a new streak today; your savings and best streak stay.")
                                .font(.subheadline).foregroundStyle(Theme.muted)
                            Button("I placed a bet. Start again today") { confirmSlip = true }
                                .buttonStyle(SecondaryButtonStyle())
                        }
                        .card()
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Want to talk to someone?").font(.headline)
                        Text("Free, confidential, 24/7.").font(.subheadline).foregroundStyle(Theme.muted)
                        Link(destination: URL(string: "tel:18005224700")!) {
                            Label("Call 1-800-522-4700", systemImage: "phone.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                    .card()
                }
                .padding(20)
            }
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .navigationTitle("Your streak")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .confirmationDialog("Start a new streak today?", isPresented: $confirmSlip, titleVisibility: .visible) {
                Button("Start again today") {
                    withAnimation { model.restartStreak(); restarted = true }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your savings and best streak are kept.")
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(Theme.muted)
            Text(value).font(.title3.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
