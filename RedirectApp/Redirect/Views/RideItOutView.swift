import SwiftUI

/// "Ride it out": a 10-minute guided wait. Urges usually peak and fade within
/// 15–20 minutes; breathing and a timer help get through the worst of it.
struct RideItOutView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    /// Closes the intercept behind this screen too.
    let onDone: () -> Void

    static let duration: TimeInterval = 10 * 60
    @State private var startedAt = Date()
    @State private var finished = false
    @State private var urgeIndex: Int?
    @State private var breatheIn = false

    private let ideas = [
        "Drink a glass of water.",
        "Step outside for a few minutes.",
        "Text someone you trust.",
        "Put your phone in another room.",
        "Do ten slow squats or push-ups.",
        "Remind yourself: you don't have to act on this.",
    ]

    var body: some View {
        VStack(spacing: 22) {
            if finished { finishedView } else { timerView }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .background(Theme.ink.ignoresSafeArea())
        .onAppear { startedAt = Date() }
    }

    private var timerView: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = context.date.timeIntervalSince(startedAt)
            let remaining = max(0, Self.duration - elapsed)
            VStack(spacing: 22) {
                HStack {
                    Spacer()
                    Button("Close") { dismiss() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.mutedOnDark)
                        .frame(minHeight: 44)
                }
                Text("Ride it out").font(Theme.display(30))
                Text("Urges rise, peak and fade, like a wave. Breathe with the circle.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.mutedOnDark)

                ZStack {
                    Circle().fill(Theme.mint.opacity(0.15))
                        .frame(width: 240, height: 240)
                    Circle().fill(Theme.mint.opacity(0.35))
                        .frame(width: breatheIn ? 220 : 120, height: breatheIn ? 220 : 120)
                    VStack(spacing: 4) {
                        Text(breatheIn ? "Breathe in" : "Breathe out").font(.headline)
                        Text(Self.clock(remaining)).font(.title2.bold()).monospacedDigit()
                    }
                    .foregroundStyle(.white)
                }
                .accessibilityElement()
                .accessibilityLabel("\(Int(remaining / 60) + 1) minutes left. Breathe slowly.")
                .onAppear {
                    withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) { breatheIn = true }
                }

                Text(ideas[Int(elapsed / 60) % ideas.count])
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.mint)
                    .id(Int(elapsed / 60))
                    .transition(.opacity)

                if let reason = model.reasons.first {
                    Text("“\(reason)”").font(.subheadline).foregroundStyle(Theme.mutedOnDark)
                        .multilineTextAlignment(.center)
                }

                Spacer()
                Link(destination: URL(string: "tel:18004262537")!) {
                    Text("Talk to someone: 1-800-GAMBLER")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.inkBorder))
                }
                .foregroundStyle(.white)
                Button("The urge has passed") { finish() }
                    .buttonStyle(PrimaryButtonStyle(background: Theme.mint, foreground: Theme.ink))
            }
            .onChange(of: remaining == 0) { done in if done { finish() } }
        }
    }

    private var finishedView: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "checkmark")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 76, height: 76)
                    .background(Theme.mint, in: Circle())
                    .padding(.top, 40)
                    .accessibilityHidden(true)
                Text("You rode it out.").font(Theme.display(30))
                Text("That urge didn't cost you a cent. Every one you get through makes the next one easier.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.mutedOnDark)
                if let urgeIndex {
                    TriggerPicker(onPick: { model.setTrigger($0, forUrgeAt: urgeIndex) }, dark: true)
                        .padding(16)
                        .background(Theme.inkRaised, in: RoundedRectangle(cornerRadius: 16))
                }
                Button("Back to home") {
                    dismiss()
                    onDone()
                }
                .buttonStyle(PrimaryButtonStyle(background: Theme.mint, foreground: Theme.ink))
                .padding(.top, 8)
            }
        }
    }

    private func finish() {
        guard !finished else { return }
        urgeIndex = model.logUrge(.rodeOut)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation { finished = true }
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
