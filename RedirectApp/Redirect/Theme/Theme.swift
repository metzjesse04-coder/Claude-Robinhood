import SwiftUI
import UIKit

/// Colors and type from the design prototype.
enum Theme {
    static let ground = Color(hex: 0xF6F7F4)
    static let ink = Color(hex: 0x14201A)
    static let inkRaised = Color(hex: 0x24352C)
    static let inkBorder = Color(hex: 0x3C5146)
    static let accent = Color(hex: 0x0F6E5A)
    static let accentSoft = Color(hex: 0xE3EEE9)
    static let accentDeep = Color(hex: 0x0A4F40)
    static let mint = Color(hex: 0x7FD3B6)
    static let contributed = Color(hex: 0xA9C4B9)
    static let muted = Color(hex: 0x5B6660)
    static let mutedOnDark = Color(hex: 0xB9C7C0)
    static let card = Color.white
    static let border = Color(hex: 0xE1E6E2)
    static let warningText = Color(hex: 0xF2C894)

    /// Big numbers and headlines. Grows with the user's text size setting
    /// (capped so a 40-point balance can't overflow the card).
    static func display(_ size: CGFloat) -> Font {
        let scaled = min(UIFontMetrics(forTextStyle: .largeTitle).scaledValue(for: size), size * 1.5)
        return .system(size: scaled, weight: .bold, design: .rounded)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.border))
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }
}

struct PrimaryButtonStyle: ButtonStyle {
    var background: Color = Theme.accent
    var foreground: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(background.opacity(configuration.isPressed ? 0.85 : 1))
            .foregroundStyle(foreground)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// A lighter button: green text on soft green.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(Theme.accentSoft.opacity(configuration.isPressed ? 0.7 : 1))
            .foregroundStyle(Theme.accentDeep)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A two-or-more option switch in the app's colors: the chosen option is filled
/// green with white text, the others are dark text on soft green, readable in any mode.
struct PillPicker<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let isSelected = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    Text(option.label)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(isSelected ? Color.white : Theme.accentDeep)
                        .background(isSelected ? Theme.accent : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(4)
        .background(Theme.accentSoft, in: Capsule())
        .animation(.easeInOut(duration: 0.2), value: selection)
    }
}
