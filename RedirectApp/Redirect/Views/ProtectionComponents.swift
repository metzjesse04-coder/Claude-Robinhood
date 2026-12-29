import SwiftUI

/// iOS's own permission box can't be restyled, so show people which button to tap.
struct PermissionHint: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Next, iOS asks for permission. Tap **Continue**.")
                .font(.subheadline)
            HStack(spacing: 0) {
                Text("Continue")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Theme.accentSoft)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.accent, lineWidth: 2).padding(3))
                Divider()
                Text("Don't Allow")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
            Text("Redirect only uses this to pause the apps you choose. It can't see your messages, photos or what you do in other apps.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Blocks App Store installs so a deleted betting app can't come straight back.
struct BlockDownloadsToggle: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @State private var confirmTurnOff = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { screenTime.blockDownloads },
                set: { on in
                    if on { screenTime.blockDownloads = true } else { confirmTurnOff = true }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Block app downloads").font(.subheadline.weight(.semibold))
                    Text("Stops betting apps from being downloaded again after you delete them, or new ones from being installed.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .tint(Theme.accent)
            Text("While it's on, you can't install any new app. Turning it off takes 24 hours; apps you already have still update.")
                .font(.caption).foregroundStyle(Theme.muted)
            CoolingOffNote(thing: .downloads)
        }
        .card()
        .coolingOffDialog(.downloads, isPresented: $confirmTurnOff,
                          title: "Allow app downloads again?",
                          detail: "Any app, including betting apps, could be downloaded again.")
    }
}

/// Explains why picking apps still matters: only picked apps get the
/// "Don't bet. Put it in Redirect instead." screen.
struct PickAppsReminder: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Pick your betting apps in the list. Only apps you pick show Redirect's \"Don't bet\" screen when you open them.")
                .font(.footnote)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// The strict-mode switch: blocks the common betting websites.
struct StrictModeToggle: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @State private var confirmTurnOff = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { screenTime.strictMode },
                set: { on in
                    if on { screenTime.strictMode = true } else { confirmTurnOff = true }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Strict mode").font(.subheadline.weight(.semibold))
                    Text("Blocks \(GamblingDomains.all.count) common betting websites, like draftkings.com, fanduel.com and stake.com, in Safari and other browsers.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .tint(Theme.accent)
            Text("Pair it with Block app downloads so deleted betting apps can't be downloaded again.")
                .font(.caption).foregroundStyle(Theme.muted)
            CoolingOffNote(thing: .strict)
        }
        .card()
        .coolingOffDialog(.strict, isPresented: $confirmTurnOff,
                          title: "Turn off strict mode?",
                          detail: "Betting websites will open again in your browser.")
    }
}

/// Shown when notifications are off: the shield's "Save it in Redirect" button
/// opens the app through a notification, so without them it can't reach you.
struct AlertsOffCard: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Notifications are off", systemImage: "bell.slash.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(red: 0.70, green: 0.33, blue: 0.04))
            Text("When you tap \"Save it in Redirect\" on a blocked app, Redirect opens through a notification. Without them, that button can't reach you.")
                .font(.footnote)
            Button("Turn on notifications") {
                Task { await screenTime.fixAlerts() }
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
    }
}

/// "Protection: 2 of 4", with a one-tap button for the next missing step.
/// Shown on Home until everything is on, and after a save if nothing is blocked.
struct SetupChecklist: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @EnvironmentObject private var protect: ProtectModel
    @State private var showPicker = false
    @State private var showBlocker = false
    var title = "Finish protecting this phone"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Text("\(screenTime.stepsDone) of \(ScreenTimeManager.Step.allCases.count)")
                    .font(.footnote.weight(.bold)).monospacedDigit()
                    .foregroundStyle(Theme.accentDeep)
            }
            ProgressBar(fraction: Double(screenTime.stepsDone) / Double(ScreenTimeManager.Step.allCases.count))

            ForEach(ScreenTimeManager.Step.allCases) { step in
                let done = screenTime.isDone(step)
                let isNext = screenTime.nextStep == step
                HStack(spacing: 12) {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(done ? Theme.accent : Theme.border)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(step.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(done ? Theme.muted : Theme.ink)
                            .strikethrough(done, color: Theme.muted)
                        if isNext { Text(step.why).font(.caption).foregroundStyle(Theme.muted) }
                    }
                    Spacer()
                    if isNext {
                        Button(step.action) { Task { await run(step) } }
                            .font(.footnote.weight(.bold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Theme.accent, in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(done ? "Done" : "Not done")
            }
        }
        .card()
        .sheet(isPresented: $showPicker) { BettingAppPicker().environmentObject(screenTime) }
        .onChange(of: showPicker) { isShowing in
            if !isShowing { screenTime.saveAndApply() }
        }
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

    private func run(_ step: ScreenTimeManager.Step) async {
        if step == .blocker {
            showBlocker = true
        } else if await !screenTime.complete(step) {
            showPicker = true
        }
    }
}

/// A thin rounded progress bar.
struct ProgressBar: View {
    let fraction: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.accentSoft)
                Capsule().fill(Theme.accent)
                    .frame(width: max(8, geo.size.width * min(max(fraction, 0), 1)))
                    .animation(.easeInOut(duration: 0.4), value: fraction)
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

// MARK: Cooling-off

/// "Turns off in 23 hours · Keep it on", under a protection that's waiting.
struct CoolingOffNote: View {
    @EnvironmentObject private var screenTime: ScreenTimeManager
    let thing: CoolingOffThing
    var onDark = false

    var body: some View {
        if let pending = screenTime.pendingTurnOff(thing) {
            HStack(spacing: 10) {
                Image(systemName: "hourglass").foregroundStyle(.orange).accessibilityHidden(true)
                Text(thing == .apps ? "Removed apps unblock \(Self.when(pending.dueAt))"
                                    : "Turns off \(Self.when(pending.dueAt))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(onDark ? .white : Theme.ink)
                Spacer()
                Button("Keep it on") { screenTime.cancelTurnOff(thing) }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(onDark ? Theme.mint : Theme.accent)
            }
            .padding(10)
            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    static func when(_ date: Date) -> String {
        let hours = max(1, Int((date.timeIntervalSinceNow / 3600).rounded(.up)))
        return hours <= 1 ? "within the hour" : "in \(hours) hours"
    }
}

extension View {
    /// Asks before starting a 24-hour wait to switch a protection off.
    func coolingOffDialog(_ thing: CoolingOffThing, isPresented: Binding<Bool>, title: String, detail: String) -> some View {
        modifier(CoolingOffDialog(thing: thing, isPresented: isPresented, title: title, detail: detail))
    }
}

private struct CoolingOffDialog: ViewModifier {
    @EnvironmentObject private var screenTime: ScreenTimeManager
    let thing: CoolingOffThing
    @Binding var isPresented: Bool
    let title: String
    let detail: String

    func body(content: Content) -> some View {
        content.confirmationDialog(title, isPresented: $isPresented, titleVisibility: .visible) {
            Button("Turn off in 24 hours", role: .destructive) { screenTime.startTurnOff(thing) }
            Button("Keep it on", role: .cancel) {}
        } message: {
            Text("\(detail) To give an urge time to pass, it stays on for 24 hours first. If you have a support partner, they'll be told.")
        }
    }
}
