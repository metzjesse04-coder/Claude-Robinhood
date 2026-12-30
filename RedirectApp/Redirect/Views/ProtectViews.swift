import SwiftUI

// MARK: - Betting Blocker

/// Sets up the Betting Blocker: Redirect saves a DNS setting, then the user
/// switches it on in iOS Settings (Apple requires that last step to be theirs).
struct BlockerSetupView: View {
    @EnvironmentObject private var protect: ProtectModel
    @Environment(\.scenePhase) private var scenePhase
    /// In onboarding: shows "Skip for now" and calls `done` to move on.
    var onboarding = false
    var done: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: protect.blockerOn ? "checkmark.shield.fill" : "shield.lefthalf.filled")
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.accent)
                    .padding(.top, onboarding ? 24 : 8)
                    .accessibilityHidden(true)
                Text(protect.blockerOn ? "The Betting Blocker is on" : "Turn on the Betting Blocker")
                    .font(Theme.display(28))
                Text("It stops betting apps and websites from loading on this phone: sportsbooks, prediction markets like Kalshi and Polymarket, and sweepstakes casinos. Nothing to pick, and it covers apps you reinstall.")
                    .foregroundStyle(Theme.muted)

                if protect.blockerOn {
                    Label("Working on this phone. If it's ever switched off, your support partner can see that.",
                          systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accentDeep)
                        .card()
                } else if protect.blockerInstalled {
                    turnOnSteps
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        point("lock.shield", "Private: we never record the sites you visit.")
                        point("bolt", "Everything else works as normal.")
                        point("arrow.uturn.backward", "You can turn it off in Settings at any time.")
                    }
                    .card()
                    Button {
                        Task { _ = await protect.installBlocker() }
                    } label: {
                        if protect.isBusy { ProgressView().tint(.white) } else { Text("Add the Betting Blocker") }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(protect.isBusy)
                }

                if let error = protect.errorMessage {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            if onboarding {
                VStack(spacing: 4) {
                    if protect.blockerOn {
                        Button("Continue", action: done).buttonStyle(PrimaryButtonStyle())
                    } else {
                        Button("Skip for now", action: done)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background(Theme.ground)
            }
        }
        .task { await protect.refreshBlocker() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await protect.refreshBlocker() } }
        }
    }

    /// iOS doesn't let apps switch DNS on, or open that settings page directly.
    private var turnOnSteps: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("One last step, in Settings").font(.headline)
            step(1, "Open the **Settings** app")
            step(2, "Tap **General**, then **VPN & Device Management**")
            step(3, "Tap **DNS**, then choose **Redirect Betting Blocker**")
            step(4, "Come back here. This screen updates by itself.")
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            } label: {
                Label("Open Settings", systemImage: "gear")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 4)
            Text("Settings opens on Redirect's page. Tap **Settings** at the top left to go back, then follow the steps.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .card()
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)")
                .font(.footnote.weight(.bold))
                .frame(width: 26, height: 26)
                .background(Theme.accentSoft, in: Circle())
                .foregroundStyle(Theme.accentDeep)
            Text(text).font(.subheadline)
        }
    }

    private func point(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 24).accessibilityHidden(true)
            Text(text).font(.subheadline)
        }
    }
}

// MARK: - Bank watch

/// Bet-free days checked against the bank, and any betting payments found.
struct BankWatchCard: View {
    @EnvironmentObject private var protect: ProtectModel
    @EnvironmentObject private var vault: VaultModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "building.columns.fill")
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bank watch").font(.headline)
                    Text(protect.watchingBank ? "Checking your linked accounts for betting payments"
                                              : "Catches betting payments, even from apps you didn't block")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
            }

            if let watch = protect.bankWatch, watch.watching, watch.historyReady == false {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Reading your bank history. This can take a few minutes; you can leave this screen.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
            } else if let watch = protect.bankWatch, watch.watching {
                HStack(spacing: 0) {
                    stat("\(watch.betFreeDays ?? 0)", "days with no betting payment")
                    Divider().frame(height: 40)
                    stat(Money.format(cents: watch.spend30dCents ?? 0), "spent on betting, last 30 days")
                }
                if let year = watch.spend365dCents, year > 0 {
                    Text("In the last year, your bank shows \(Money.format(cents: year)) to betting sites. Every bet-free week keeps more of it yours.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
                if let charges = watch.charges, !charges.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Recent betting payments").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                        ForEach(charges.prefix(4)) { charge in
                            HStack {
                                Text(charge.merchant).font(.subheadline.weight(.semibold))
                                if charge.isNew {
                                    Text("NEW").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.18), in: Capsule()).foregroundStyle(.orange)
                                }
                                Spacer()
                                Text(ProtectModel.dayText(charge.date)).font(.caption).foregroundStyle(Theme.muted)
                                Text(Money.format(cents: charge.amountCents)).font(.subheadline).monospacedDigit()
                            }
                        }
                    }
                }
            } else if vault.isAvailable {
                Text(protect.bankWatch?.needsSpendingAccount == true
                     ? "Your savings account is linked, but betting is paid from checking. Link the checking account you used for betting so Redirect can check it."
                     : "Link the checking account you used for betting. Redirect counts your bet-free days from your real bank history, and your support partner can see them too. Nothing moves unless you tap Save.")
                    .font(.footnote).foregroundStyle(Theme.muted)
                Button {
                    Task { await vault.linkBank() }
                } label: {
                    if vault.isBusy { ProgressView() } else {
                        Label(protect.bankWatch?.needsSpendingAccount == true ? "Link my checking account" : "Link my bank",
                              systemImage: "link")
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(vault.isBusy)
                if let error = vault.errorMessage {
                    Text(error).font(.footnote).foregroundStyle(Color(red: 0.70, green: 0.33, blue: 0.04))
                }
            }
        }
        .card()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Home: a betting payment just showed up. Kind, not shaming.
struct NewChargeCard: View {
    @EnvironmentObject private var protect: ProtectModel
    @EnvironmentObject private var model: AppModel
    let charge: BankWatch.Charge

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("We noticed a payment to \(charge.merchant)", systemImage: "exclamationmark.bubble.fill")
                .font(.headline)
                .foregroundStyle(Color(red: 0.70, green: 0.33, blue: 0.04))
            Text("\(Money.format(cents: charge.amountCents)) on \(ProtectModel.dayText(charge.date)). A slip doesn't undo your progress. What matters is the next choice.")
                .font(.subheadline)
            HStack(spacing: 10) {
                Button("Start fresh today") {
                    model.restartStreak()
                    Task { await protect.markChargesSeen() }
                }
                .buttonStyle(SecondaryButtonStyle())
                Link(destination: URL(string: "tel:18005224700")!) {
                    Text("Talk to someone")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border))
                }
            }
            Button("That wasn't a bet") { Task { await protect.markChargesSeen() } }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 20))
    }
}

// MARK: - Support partners

struct PartnersCard: View {
    @EnvironmentObject private var protect: ProtectModel
    @State private var showInvite = false
    @State private var confirmRemove: Partner?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "person.2.fill")
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Support partner").font(.headline)
                    Text("Someone you trust, told if your protection is turned off")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
            }
            if protect.partners.isEmpty {
                Text("People who have someone in their corner are far more likely to stay bet-free. Your partner gets a private page and alerts. They never see amounts, balances or your bank.")
                    .font(.footnote).foregroundStyle(Theme.muted)
            } else {
                ForEach(protect.partners) { partner in
                    HStack {
                        Image(systemName: partner.accepted ? "checkmark.circle.fill" : "clock")
                            .foregroundStyle(partner.accepted ? Theme.accent : Theme.muted)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(partner.partnerName).font(.subheadline.weight(.semibold))
                            Text(partner.accepted ? (partner.emailAlerts ? "Gets alerts by email" : "Sees your page") : "Invite sent, not accepted yet")
                                .font(.caption).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Button("Remove") { confirmRemove = partner }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            if protect.partners.count < protect.maxPartners {
                Button { showInvite = true } label: {
                    Label(protect.partners.isEmpty ? "Invite a partner" : "Invite someone else", systemImage: "person.badge.plus")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .card()
        .sheet(isPresented: $showInvite) { InvitePartnerView().environmentObject(protect) }
        .confirmationDialog("Remove \(confirmRemove?.partnerName ?? "")?",
                            isPresented: Binding(get: { confirmRemove != nil }, set: { if !$0 { confirmRemove = nil } }),
                            titleVisibility: .visible) {
            Button("Remove partner", role: .destructive) {
                if let partner = confirmRemove { Task { await protect.remove(partner) } }
            }
        } message: {
            Text("Their private link stops working. They aren't told.")
        }
    }
}

/// Names, then a private link to send by text or any app.
struct InvitePartnerView: View {
    @EnvironmentObject private var protect: ProtectModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("partner.yourName") private var yourName = ""
    @State private var partnerName = ""
    @State private var invite: PartnerInvite?

    private var ready: Bool {
        !yourName.trimmingCharacters(in: .whitespaces).isEmpty && !partnerName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let invite, let url = URL(string: invite.url) {
                        Image(systemName: "paperplane.circle.fill").font(.system(size: 48)).foregroundStyle(Theme.accent)
                        Text("Send \(invite.partnerName) your invite").font(Theme.display(26))
                        Text("It's a private link. When \(invite.partnerName) opens it, they can accept and choose email alerts.")
                            .foregroundStyle(Theme.muted)
                        ShareLink(item: url, message: Text(shareMessage)) {
                            Label("Send invite", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        passcodeTip
                    } else {
                        Text("Who's in your corner?").font(Theme.display(26))
                        Text("A partner, friend, parent or sponsor. Pick someone who'll check in kindly, not angrily.")
                            .foregroundStyle(Theme.muted)
                        field("Your first name (what they call you)", text: $yourName)
                        field("Their name", text: $partnerName)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("They'll see").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                            Label("Whether your protection is on", systemImage: "checkmark")
                            Label("Your bet-free streak", systemImage: "checkmark")
                            Label("If a betting payment shows up, or Redirect goes quiet", systemImage: "checkmark")
                            Label("Never amounts, balances or your bank", systemImage: "xmark")
                        }
                        .font(.subheadline)
                        .card()
                        if let error = protect.errorMessage { Text(error).font(.footnote).foregroundStyle(.red) }
                        Button {
                            Task {
                                invite = await protect.invite(yourName: yourName.trimmingCharacters(in: .whitespaces),
                                                              partnerName: partnerName.trimmingCharacters(in: .whitespaces))
                            }
                        } label: {
                            if protect.isBusy { ProgressView().tint(.white) } else { Text("Make my invite link") }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(!ready || protect.isBusy)
                        .opacity(ready ? 1 : 0.5)
                    }
                }
                .padding(20)
            }
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .navigationTitle("Support partner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(invite == nil ? "Cancel" : "Done") { dismiss() } }
            }
        }
        .tint(Theme.accent)
    }

    private var shareMessage: String {
        "I'm using Redirect to quit gambling. Would you be my support partner? You'd see if my blocks get turned off. This link is private:"
    }

    /// The strongest step: they can't remove the blocks alone on a bad night.
    private var passcodeTip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Make it stronger", systemImage: "lock.fill").font(.headline)
            Text("Ask \(invite?.partnerName ?? "your partner") to set your Screen Time passcode: Settings › Screen Time › Lock Screen Time Settings, and let them type a code you don't know. Then blocks can't be removed without them.")
                .font(.footnote)
        }
        .card()
    }

    private func field(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textInputAutocapitalization(.words)
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
    }
}
