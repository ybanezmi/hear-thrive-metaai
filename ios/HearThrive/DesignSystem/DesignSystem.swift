import SwiftUI
import UIKit

/// HearThrive design system: iOS system colors, type and controls, with a green accent. One set of tokens,
/// light and dark.
enum HT {
    enum Palette {
        static let background = Color(uiColor: .systemGroupedBackground)
        static let surface = Color(uiColor: .secondarySystemGroupedBackground)
        static let textPrimary = Color(uiColor: .label)
        /// Verbatim transcript text: slightly softer than primary so the paraphrase stands out.
        static let textVerbatim = Color(light: 0x2C2C2E, dark: 0xD1D1D6)
        /// Darker than the system's secondary label, which is below 4.5:1 contrast.
        static let textMuted = Color(light: 0x5C5C61, dark: 0xAEAEB2)
        static let accent = Color(light: 0x1F6B3A, dark: 0x6EE7A0)
        static let onAccent = Color(light: 0xFFFFFF, dark: 0x0E1A13)
        static let paraphraseFill = Color(light: 0xE6F4EA, dark: 0x12301F)
        static let warningFill = Color(light: 0xFFF4D6, dark: 0x3A3114)
        /// The simulated glasses view: light from the display over a camera scene. The same in light and dark mode,
        /// because the scene behind it is the real world either way.
        static let lensLight = Color(light: 0xE8FFF0, dark: 0xE8FFF0)
        /// Darkens the edges of the camera view, as if looking through a lens.
        static let lensScrim = Color(light: 0x000000, dark: 0x000000).opacity(0.5)
        static let lensScene = Color(light: 0x1B2620, dark: 0x1B2620)
        static let lensButtonFill = Color(light: 0xE8FFF0, dark: 0xE8FFF0).opacity(0.18)
        static let lensPanel = Color(light: 0x000000, dark: 0x000000).opacity(0.4)
        static let lensEdge = Color(light: 0xE8FFF0, dark: 0xE8FFF0).opacity(0.35)
        static let lensGlow = Color(light: 0xE8FFF0, dark: 0xE8FFF0).opacity(0.25)
    }

    enum Radius {
        static let control: CGFloat = 14
        /// Matches the iOS grouped list.
        static let card: CGFloat = 26
    }

    enum Spacing {
        static let screen: CGFloat = 20
        static let section: CGFloat = 20
        static let inner: CGFloat = 14
    }

    /// Minimum height for primary actions (above Apple's 44pt minimum on purpose).
    static let minTouch: CGFloat = 56

    /// Range for the in-app A / A text-size buttons, applied on top of Dynamic Type.
    static let textScaleRange: ClosedRange<Double> = 0.85...1.3
}

// MARK: - Typography

/// The system font (San Francisco), at sizes a little larger than the iOS defaults.
enum HTWeight {
    case regular, semibold, bold, extraBold

    var fontWeight: Font.Weight {
        switch self {
        case .regular: .regular
        case .semibold: .medium
        case .bold: .semibold
        case .extraBold: .bold
        }
    }
}

extension Font {
    /// System font that still scales with Dynamic Type via `relativeTo`.
    static func ht(_ size: CGFloat, _ weight: HTWeight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .system(size: UIFontMetrics(forTextStyle: style.uiKitStyle).scaledValue(for: size), weight: weight.fontWeight)
    }
}

private extension Font.TextStyle {
    var uiKitStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

// MARK: - Components

/// The system's filled capsule button, full width and taller than the default.
struct HTPrimaryButtonStyle: PrimitiveButtonStyle {
    var height: CGFloat = 60

    func makeBody(configuration: Configuration) -> some View {
        Button(action: configuration.trigger) {
            configuration.label
                .font(.ht(19, .bold, relativeTo: .title3))
                .foregroundStyle(HT.Palette.onAccent)
                .frame(maxWidth: .infinity, minHeight: height)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(HT.Palette.accent)
    }
}

/// The system's tinted capsule button, full width.
struct HTSecondaryButtonStyle: PrimitiveButtonStyle {
    var height: CGFloat = 48

    func makeBody(configuration: Configuration) -> some View {
        Button(action: configuration.trigger) {
            configuration.label
                .font(.ht(17, .bold, relativeTo: .body))
                .frame(maxWidth: .infinity, minHeight: height)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(HT.Palette.accent)
    }
}

extension View {
    /// A card with the same shape and fill as a section of an iOS grouped list. No border.
    func htCard(_ fill: Color = HT.Palette.surface) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: HT.Radius.card, style: .continuous))
    }
}

/// Label above a section, in sentence case ("Their exact words", "Simpler words"). Capitals and letter
/// spacing are harder to read, so neither is used. An icon tells sections apart without relying on color.
struct HTSectionLabel: View {
    let text: String
    var color: Color = HT.Palette.textMuted
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
            }
            Text(text)
        }
        .font(.ht(17, .bold, relativeTo: .headline))
        .foregroundStyle(color)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Helpers

extension Color {
    /// Dynamic color from hex values for light and dark appearance.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
