import SwiftUI
import FamilyControls

/// Protection tab: picked apps, strict mode (betting websites), and the
/// self-exclusion guide that stops bets everywhere else.
struct ProtectionView: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @State private var showPicker = false
    @State private var showGuide = false
    @AppStorage(ProtectionChecklist.stateKey) private var stateDone = false
    @AppStorage(ProtectionChecklist.appsKey) private var appsDone = false
    @AppStorage(ProtectionChecklist.bankKey) private var bankDone = false

    private var guideStepsDone: Int { [stateDone, appsDone, bankDone].filter { $0 }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Protection").font(.title2.bold())

                if !screenTime.isAuthorized {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Screen Time access is off, so nothing is being blocked.")
                            .font(.subheadline.weight(.semibold))
                        PermissionHint()
                        Button("Turn protection back on") {
                            Task {
                                await screenTime.requestAuthorization()
                                screenTime.applyShields()
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                    .card()
                }

                if screenTime.isAuthorized && !screenTime.alertsAllowed {
                    AlertsOffCard()
                }

                section("On this phone")
                VStack(alignment: .leading, spacing: 12) {
                    Button {
                        showPicker = true
                    } label: {
                        HStack {
                            Label("Blocked apps", systemImage: "lock.app.dashed")
                            Spacer()
                            Text(screenTime.blockedItemCount == 0 ? "Choose" : "\(screenTime.blockedItemCount) · Edit")
                                .foregroundStyle(Theme.muted)
                            Image(systemName: "chevron.right").foregroundStyle(Theme.muted)
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .disabled(!screenTime.isAuthorized)
                    Divider()
                    HStack {
                        Label("Betting websites", systemImage: "globe")
                        Spacer()
                        Text(screenTime.strictMode ? "\(GamblingDomains.all.count) blocked" : "Off · use strict mode")
                            .foregroundStyle(Theme.muted)
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                }
                .card()

                if screenTime.isAuthorized && screenTime.selection.applicationTokens.isEmpty
                    && screenTime.selection.categoryTokens.isEmpty {
                    PickAppsReminder()
                }

                if screenTime.isAuthorized && !showPicker {
                    FoundAppsCard { showPicker = true }
                }

                section("Extra protection")
                StrictModeToggle()
                BlockDownloadsToggle()

                section("Everywhere else")
                Button {
                    showGuide = true
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "hand.raised.fill")
                            .font(.title3)
                            .foregroundStyle(Theme.accent)
                            .frame(width: 44, height: 44)
                            .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Stop bets before they happen").font(.subheadline.weight(.semibold))
                            Text("Self-exclusion and bank blocks · \(guideStepsDone) of \(ProtectionChecklist.stepCount) done")
                                .font(.footnote).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Theme.muted).accessibilityHidden(true)
                    }
                    .card()
                }
                .buttonStyle(.plain)
            }
            .padding(20)
        }
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .sheet(isPresented: $showPicker) { BettingAppPicker().environmentObject(screenTime) }
        .onChange(of: showPicker) { isShowing in
            if !isShowing { screenTime.saveAndApply() }
        }
        .sheet(isPresented: $showGuide) { ProtectionGuideView() }
    }

    private func section(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.muted)
            .padding(.top, 8)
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
