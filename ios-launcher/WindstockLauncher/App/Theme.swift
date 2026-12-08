import SwiftUI

/// A small shared vocabulary so the four screens look like one app.
enum Theme {
    static let accent = Color(red: 0.36, green: 0.78, blue: 0.62)
    static let warn = Color(red: 0.95, green: 0.68, blue: 0.29)
    static let bad = Color(red: 0.92, green: 0.42, blue: 0.42)

    static let cardBackground = Color(UIColor.secondarySystemBackground)

    // Play screen hero: the splash colours, the same in light and dark mode.
    static let heroTop = Color(red: 1.0 / 255, green: 48.0 / 255, blue: 130.0 / 255)       // #013082
    static let heroBottom = Color(red: 16.0 / 255, green: 92.0 / 255, blue: 200.0 / 255)   // #105CC8
    /// Dark text on the mint accent.
    static let onAccent = Color(red: 0.0, green: 0.14, blue: 0.10)
}

/// Mint filled button for the blue hero (accent, dark text). Stays readable when disabled.
struct HeroFilledButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    /// Soft shadow under the button (Play only).
    var shadow = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(isEnabled ? Theme.onAccent : Color.white.opacity(0.9))
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 14)
                .fill(isEnabled ? Theme.accent : Color.white.opacity(0.22)))
            .shadow(color: .black.opacity(shadow && isEnabled ? 0.28 : 0), radius: 10, y: 5)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}

/// White-outlined button for the blue hero. Stays readable when disabled.
struct HeroOutlinedButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(Color.white.opacity(isEnabled ? 1 : 0.8))
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 14)
                .fill(Color.white.opacity(configuration.isPressed ? 0.18 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.white.opacity(isEnabled ? 0.9 : 0.5), lineWidth: 1.5))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}

/// Status dot + label, used for the server and the game in several places.
struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.footnote.weight(.medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(color.opacity(0.15)))
        .foregroundColor(color)
    }
}

struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.cardBackground))
    }
}

/// Faint windsock-style diagonal stripes for the hero, about 6% white.
struct WindsockStripes: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let band: CGFloat = 26, gap: CGFloat = 26
        var x = -rect.height
        while x < rect.width {
            p.move(to: CGPoint(x: x, y: rect.maxY))
            p.addLine(to: CGPoint(x: x + band, y: rect.maxY))
            p.addLine(to: CGPoint(x: x + band + rect.height * 0.6, y: rect.minY))
            p.addLine(to: CGPoint(x: x + rect.height * 0.6, y: rect.minY))
            p.closeSubpath()
            x += band + gap
        }
        return p
    }
}
