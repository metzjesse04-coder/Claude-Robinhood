import SwiftUI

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

    /// Big numbers. Swap for a bundled display font (e.g. Space Grotesk) if wanted.
    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold, design: .rounded)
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
