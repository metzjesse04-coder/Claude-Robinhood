import SwiftUI
import FamilyControls

/// Protect tab: four layers, strongest and most automatic first.
/// 1. Betting Blocker (nothing to pick), 2. betting apps (Screen Time, shows the
/// "Don't bet" screen), 3. bank watch, 4. a support partner. Then extras and
/// self-exclusion.
struct ProtectionView: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @EnvironmentObject private var protect: ProtectModel
    @EnvironmentObject private var vault: VaultModel
    @State private var showPicker = false
    @State private var showGuide = false
    @State private var showBlocker = false
    @AppStorage(ProtectionChecklist.stateKey) private var stateDone = false
    @AppStorage(ProtectionChecklist.appsKey) private var appsDone = false
    @AppStorage(ProtectionChecklist.bankKey) private var bankDone = false

    private var guideStepsDone: Int { [stateDone, appsDone, bankDone].filter { $0 }.count }

    /// How many of the four layers are on.
    private var layersOn: Int {
        [protect.blockerOn, screenTime.isAuthorized && screenTime.blockedItemCount > 0,
         protect.watchingBank, protect.partners.contains(where: \.accepted)].filter { $0 }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summary

                    if screenTime.isAuthorized && !screenTime.alertsAllowed {
                        AlertsOffCard()
                    }

                    layer(1, "Betting Blocker")
                    blockerCard

                    layer(2, "Betting apps")
                    appsCard

                    if protect.isAvailable {
                        layer(3, "Bank watch")
                        BankWatchCard()

                        layer(4, "Someone in your corner")
                        PartnersCard()
                    }

                    section("Extra protection")
                    StrictModeToggle()
                    BlockDownloadsToggle()

                    section("Everywhere else")
                    guideButton
                }
                .padding(20)
            }
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .navigationTitle("Protect")
            .refreshable { await protect.refresh() }
            .sheet(isPresented: $showPicker) { BettingAppPicker().environmentObject(screenTime) }
            .onChange(of: showPicker) { isShowing in
                if !isShowing { screenTime.saveAndApply() }
            }
            .alert("Those apps stay blocked for 24 hours", isPresented: $screenTime.appsCoolingOffStarted) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Removing a block takes a day, so an urge has time to pass. You can keep them blocked any time before then.")
            }
            .sheet(isPresented: $showGuide) { ProtectionGuideView() }
            .sheet(isPresented: $showBlocker) {
                NavigationStack {
                    BlockerSetupView()
                        .background(Theme.ground.ignoresSafeArea())
                        .foregroundStyle(Theme.ink)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) { Button("Done") { showBlocker = false } }
                        }
                }
                .environmentObject(protect)
            }
        }
    }

    private var summary: some View {
        let total = protect.isAvailable ? 4 : 2
        let on = protect.isAvailable ? layersOn : [protect.blockerOn, screenTime.blockedItemCount > 0].filter { $0 }.count
        return HStack(spacing: 16) {
            GoalRing(fraction: Double(on) / Double(total), lineWidth: 7)
                .frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 3) {
                Text(on == total ? "Fully protected" : "\(on) of \(total) layers on")
                    .font(.headline)
                Text(on == total
                     ? "Betting is blocked, watched and shared. Nice work."
                     : "Each layer catches what the others miss. Turn them all on for the best chance.")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
        }
        .card()
    }

    private var blockerCard: some View {
        Button { showBlocker = true } label: {
            HStack(spacing: 14) {
                statusIcon("shield.lefthalf.filled", on: protect.blockerOn)
                VStack(alignment: .leading, spacing: 2) {
                    Text(protect.blockerOn ? "On" : (protect.blockerInstalled ? "Almost there: switch it on in Settings" : "Off"))
                        .font(.subheadline.weight(.semibold))
                    Text("Stops betting apps, sites, prediction markets and sweepstakes casinos from loading. Nothing to pick.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private var appsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !screenTime.isAuthorized {
                Text("Screen Time access is off, so apps can't show the \"Don't bet\" screen.")
                    .font(.subheadline.weight(.semibold))
                PermissionHint()
                Button("Allow Screen Time access") {
                    Task {
                        await screenTime.requestAuthorization()
                        screenTime.applyShields()
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
            } else {
                Button { showPicker = true } label: {
                    HStack(spacing: 14) {
                        statusIcon("lock.app.dashed", on: screenTime.blockedItemCount > 0)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(screenTime.blockedItemCount == 0 ? "None picked" : "\(screenTime.blockedItemCount) blocked")
                                .font(.subheadline.weight(.semibold))
                            Text("Opening one shows \"Don't bet. Put it in Redirect instead.\"")
                                .font(.footnote).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Text(screenTime.blockedItemCount == 0 ? "Choose" : "Edit")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                CoolingOffNote(thing: .apps)
                if !showPicker { FoundAppsCard { showPicker = true } }
            }
        }
        .card()
    }

    private var guideButton: some View {
        Button { showGuide = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "hand.raised.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Exclude yourself everywhere").font(.subheadline.weight(.semibold))
                    Text("State and national self-exclusion, and bank blocks · \(guideStepsDone) of \(ProtectionChecklist.stepCount) done")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private func statusIcon(_ name: String, on: Bool) -> some View {
        Image(systemName: on ? "checkmark.shield.fill" : name)
            .font(.title3)
            .foregroundStyle(on ? Theme.accent : .orange)
            .frame(width: 44, height: 44)
            .background(on ? Theme.accentSoft : Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }

    private func layer(_ n: Int, _ title: String) -> some View {
        HStack(spacing: 8) {
            Text("\(n)")
                .font(.caption.weight(.bold))
                .frame(width: 22, height: 22)
                .background(Theme.ink, in: Circle())
                .foregroundStyle(.white)
            Text(title).font(.title3.bold())
        }
        .padding(.top, 8)
    }

    private func section(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.muted)
            .padding(.top, 12)
    }
}

/// Help tab: people to talk to right now, and what to do with an urge.
struct HelpView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountModel
    @State private var showContact = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Help").font(.largeTitle.bold()).padding(.top, 4)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Talk to someone now").font(.headline)
                    Text("Free, confidential and open 24/7. You don't have to be in crisis to call.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                    helpLink("Call the National Helpline: 1-800-522-4700", icon: "phone.fill",
                             url: "tel:18005224700", primary: true)
                    helpLink("Chat online", icon: "bubble.left.and.bubble.right.fill",
                             url: "https://www.ncpgambling.org/chat")
                    helpLink("Call 1-800-GAMBLER", icon: "phone.fill", url: "tel:18004262537")
                }
                .card()

                VStack(alignment: .leading, spacing: 12) {
                    Text("When an urge hits").font(.headline)
                    tip("timer", "Wait it out. Urges usually peak and fade within 15–20 minutes.")
                    tip("figure.walk", "Change where you are. A short walk or a glass of water breaks the loop.")
                    tip("person.2.fill", "Tell someone you trust what you're feeling.")
                    tip("arrow.uturn.right", "Redirect the money. Put what you would have bet into your fund.")
                    Button("Save it instead") { model.showIntercept = true }
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.top, 4)
                }
                .card()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Meet others who get it").font(.headline)
                    helpLink("Find a Gamblers Anonymous meeting", icon: "person.3.fill",
                             url: "https://www.gamblersanonymous.org/ga/locations")
                    helpLink("Support for family and friends (Gam-Anon)", icon: "house.fill",
                             url: "https://www.gam-anon.org")
                }
                .card()

                Text("If you're thinking about harming yourself, call or text 988 (Suicide & Crisis Lifeline).")
                    .font(.footnote).foregroundStyle(Theme.muted)
                helpLink("Call or text 988", icon: "phone.fill", url: "tel:988")

                if RedirectAPI.isConfigured {
                    Button { showContact = true } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "envelope.fill")
                                .foregroundStyle(Theme.accent)
                                .frame(width: 44, height: 44)
                                .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Contact the Redirect team").font(.subheadline.weight(.semibold))
                                Text("Something not working, or an idea? We read every message.")
                                    .font(.footnote).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.muted).accessibilityHidden(true)
                        }
                        .card()
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                }
            }
            .padding(20)
        }
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .sheet(isPresented: $showContact) { ContactView().environmentObject(account) }
    }

    private func helpLink(_ title: String, icon: String, url: String, primary: Bool = false) -> some View {
        Link(destination: URL(string: url)!) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(primary ? .white : Theme.ink)
                .background(primary ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(primary ? .clear : Theme.border))
        }
    }

    private func tip(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(text).font(.subheadline)
        }
    }
}
