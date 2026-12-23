import SwiftUI

// MARK: - Your why

/// Up to three reasons for quitting, in the user's own words.
struct ReasonsEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var drafts: [String] = ["", "", ""]

    private let examples = ["For my kids", "To stop lying about money", "To build real savings",
                            "To get out of debt", "For my peace of mind", "For my relationship"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("When an urge hits, Redirect shows you this, in your words, right on the blocked app.")
                        .foregroundStyle(Theme.muted)
                    ForEach(0..<3, id: \.self) { i in
                        TextField(i == 0 ? "My biggest reason" : "Another reason (optional)", text: $drafts[i], axis: .vertical)
                            .lineLimit(1...3)
                            .padding(14)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
                    }
                    Text("Need a start? Tap one:").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                    FlowChips(items: examples) { example in
                        if let empty = drafts.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                            drafts[empty] = example
                        }
                    }
                }
                .padding(20)
            }
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .navigationTitle("Your why")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { model.setReasons(drafts); dismiss() }.fontWeight(.semibold)
                }
            }
            .onAppear { drafts = (model.reasons + ["", "", ""]).prefix(3).map { $0 } }
        }
        .tint(Theme.accent)
    }
}

// MARK: - Savings goal

struct GoalEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Emergency fund"
    @State private var dollars = 1_000.0

    private let names = ["Emergency fund", "Pay off a card", "A trip", "Something for my family", "A car"]
    private let amounts: [Double] = [500, 1_000, 2_500, 5_000]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Give your saving a purpose. Money with a job is easier to protect.")
                        .foregroundStyle(Theme.muted)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Saving for").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                        TextField("What are you saving for?", text: $name)
                            .padding(14)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
                        FlowChips(items: names) { name = $0 }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Goal").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                        HStack(spacing: 8) {
                            ForEach(amounts, id: \.self) { amount in
                                Button(Money.compact(amount)) { dollars = amount }
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(dollars == amount ? Theme.accent : Theme.accentSoft,
                                                in: RoundedRectangle(cornerRadius: 12))
                                    .foregroundStyle(dollars == amount ? .white : Theme.accentDeep)
                            }
                        }
                        Stepper(value: $dollars, in: 50...100_000, step: 50) {
                            Text(Money.format(dollars)).font(.title3.bold()).monospacedDigit()
                        }
                        Text("Starting out? Many experts suggest a first emergency fund of $1,000.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }

                    if model.goal != nil {
                        Button("Remove goal", role: .destructive) { model.setGoal(nil); dismiss() }
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .padding(20)
            }
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .navigationTitle("Savings goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        model.setGoal(SavingsGoal(name: trimmed.isEmpty ? "My goal" : String(trimmed.prefix(60)),
                                                  cents: Int(dollars * 100)))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let goal = model.goal {
                    name = goal.name
                    dollars = Double(goal.cents) / 100
                }
            }
        }
        .tint(Theme.accent)
    }
}

/// A ring showing progress toward the savings goal.
struct GoalRing: View {
    let fraction: Double
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(Theme.accentSoft, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(fraction, 1)))
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.6), value: fraction)
            Text("\(Int((min(fraction, 1) * 100).rounded()))%")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.accentDeep)
                .monospacedDigit()
        }
        .accessibilityElement()
        .accessibilityLabel("\(Int((min(fraction, 1) * 100).rounded())) percent of your goal")
    }
}

// MARK: - Home cards

/// Goal and "your why" side by side in one card, with prompts when either is missing.
struct MotivationCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var editGoal = false
    @State private var editReasons = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { editGoal = true } label: { goalRow }.buttonStyle(.plain)
            Divider()
            Button { editReasons = true } label: { reasonRow }.buttonStyle(.plain)
        }
        .card()
        .sheet(isPresented: $editGoal) { GoalEditor().environmentObject(model) }
        .sheet(isPresented: $editReasons) { ReasonsEditor().environmentObject(model) }
    }

    @ViewBuilder
    private var goalRow: some View {
        HStack(spacing: 14) {
            if let goal = model.goal {
                GoalRing(fraction: Double(model.goalProgressCents) / Double(max(goal.cents, 1)))
                    .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text(goal.name).font(.subheadline.weight(.semibold))
                    Text("\(Money.format(cents: model.goalProgressCents)) of \(Money.format(cents: goal.cents))")
                        .font(.footnote).foregroundStyle(Theme.muted).monospacedDigit()
                    if model.goalProgressCents >= goal.cents {
                        Text("Goal reached. Set a new one?").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                }
            } else {
                icon("target")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set a savings goal").font(.subheadline.weight(.semibold))
                    Text("Give the money you keep a purpose.").font(.footnote).foregroundStyle(Theme.muted)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var reasonRow: some View {
        HStack(spacing: 14) {
            icon("heart.text.square")
            VStack(alignment: .leading, spacing: 2) {
                if let reason = model.reasons.first {
                    Text("Your why").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                    Text("“\(reason)”").font(.subheadline.weight(.semibold)).lineLimit(2)
                } else {
                    Text("Write down your why").font(.subheadline.weight(.semibold))
                    Text("We'll show it to you when an urge hits.").font(.footnote).foregroundStyle(Theme.muted)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.title3)
            .foregroundStyle(Theme.accent)
            .frame(width: 54, height: 54)
            .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 14))
            .accessibilityHidden(true)
    }
}

/// What the user's urges have in common, once there are a few.
struct InsightsCard: View {
    let insights: UrgeInsights

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Your urge patterns").font(.headline)
                Spacer()
                Text("\(insights.total) handled").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            if let trigger = insights.topTrigger {
                row(trigger.icon, "Most often: \(trigger.label.lowercased())",
                    "\(insights.topTriggerCount) of \(insights.total) urges")
            }
            if let day = insights.busiestDay {
                row("calendar", "Watch out on \(day)\(insights.busiestTime.map { ", especially \($0)" } ?? "")", nil)
            } else if let time = insights.busiestTime {
                row("clock", "Urges come most \(time)", nil)
            }
            if insights.rodeOut > 0 {
                row("wind", "You rode out \(insights.rodeOut) urge\(insights.rodeOut == 1 ? "" : "s") without spending a cent", nil)
            }
            if let trigger = insights.topTrigger {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lightbulb.fill").foregroundStyle(.orange).accessibilityHidden(true)
                    Text(trigger.tip).font(.footnote)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .card()
    }

    private func row(_ icon: String, _ title: String, _ detail: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
                .frame(width: 32, height: 32)
                .background(Theme.accentSoft, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold))
                if let detail { Text(detail).font(.caption).foregroundStyle(Theme.muted) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Triggers

/// "What set it off?" One tap, optional.
struct TriggerPicker: View {
    let onPick: (Trigger) -> Void
    var dark = false
    @State private var picked: Trigger?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(picked == nil ? "What set this urge off?" : "Noted. That helps spot patterns.")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(dark ? .white : Theme.ink)
            FlowLayout(spacing: 8) {
                ForEach(Trigger.allCases) { trigger in
                    let selected = picked == trigger
                    Button {
                        picked = trigger
                        onPick(trigger)
                    } label: {
                        Label(trigger.label, systemImage: trigger.icon)
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(selected ? Theme.accent : (dark ? Theme.inkRaised : Theme.accentSoft), in: Capsule())
                            .foregroundStyle(selected ? .white : (dark ? .white : Theme.accentDeep))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            if let picked {
                Text(picked.tip).font(.caption).foregroundStyle(dark ? Theme.mutedOnDark : Theme.muted)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: picked)
    }
}

/// Simple tappable chips that wrap onto new lines.
struct FlowChips: View {
    let items: [String]
    let onTap: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items, id: \.self) { item in
                Button(item) { onTap(item) }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Theme.accentSoft, in: Capsule())
                    .foregroundStyle(Theme.accentDeep)
                    .buttonStyle(.plain)
            }
        }
    }
}

/// Lays children out left to right, wrapping to new rows.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Milestones

struct MilestoneView: View {
    let milestone: Milestone
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    Image(systemName: "sparkle")
                        .font(.title2)
                        .foregroundStyle(Theme.mint)
                        .offset(y: appeared ? -110 : -40)
                        .rotationEffect(.degrees(Double(i) * 45))
                        .opacity(appeared ? 0 : 1)
                }
                Image(systemName: milestone.icon)
                    .font(.system(size: 54, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 120, height: 120)
                    .background(Theme.mint, in: Circle())
                    .scaleEffect(appeared ? 1 : 0.4)
            }
            .accessibilityHidden(true)
            Text(milestone.title).font(Theme.display(34)).multilineTextAlignment(.center)
            Text(milestone.message)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.mutedOnDark)
                .padding(.horizontal, 12)
            if let reason = model.reasons.first {
                Text("“\(reason)”").font(.headline).foregroundStyle(Theme.mint).multilineTextAlignment(.center)
            }
            Spacer()
            ShareLink(item: "\(milestone.title) with Redirect. One day at a time.") {
                Label("Share with someone who's rooting for you", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(PrimaryButtonStyle(background: Theme.inkRaised, foreground: .white))
            Button("Keep going") { dismiss() }
                .buttonStyle(PrimaryButtonStyle(background: Theme.mint, foreground: Theme.ink))
        }
        .padding(24)
        .foregroundStyle(.white)
        .background(Theme.ink.ignoresSafeArea())
        .onAppear {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { appeared = true }
        }
    }
}
