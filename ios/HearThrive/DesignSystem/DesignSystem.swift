import SwiftUI
import UIKit

/// HearThrive "Forest" design system: one set of tokens, light and dark.
enum HT {
    enum Palette {
        static let background = Color(light: 0xF4F8F5, dark: 0x0E1A13)
        static let surface = Color(light: 0xFFFFFF, dark: 0x16261C)
        static let surfaceBorder = Color(light: 0xC9D8CE, dark: 0x2F4A3A)
        static let textPrimary = Color(light: 0x0E1A13, dark: 0xE8F3EC)
        /// Verbatim transcript text: slightly softer than primary so the paraphrase stands out.
        static let textVerbatim = Color(light: 0x2B3A31, dark: 0xD3E2D8)
        static let textMuted = Color(light: 0x4A5E52, dark: 0x9DB5A6)
        static let accent = Color(light: 0x1F6B3A, dark: 0x6EE7A0)
        static let onAccent = Color(light: 0xFFFFFF, dark: 0x0E1A13)
        /// Tinted fill for the main action card, so it reads as tappable.
        static let actionFill = Color(light: 0xDDEFE3, dark: 0x173A26)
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
        static let control: CGFloat = 16
        static let card: CGFloat = 24
        static let panel: CGFloat = 28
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

/// Atkinson Hyperlegible Next, bundled as static instances (SIL OFL, see Resources/Fonts/OFL.txt).
enum HTWeight: String {
    case regular = "Regular", semibold = "SemiBold", bold = "Bold", extraBold = "ExtraBold"

    var postScriptName: String { "AtkinsonHyperlegibleNext-\(rawValue)" }
}

extension Font {
    /// Custom font that still scales with Dynamic Type via `relativeTo`.
    static func ht(_ size: CGFloat, _ weight: HTWeight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.postScriptName, size: size, relativeTo: style)
    }
}

// MARK: - Components

struct HTPrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = 64

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ht(21, .extraBold, relativeTo: .title3))
            .foregroundStyle(HT.Palette.onAccent)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(HT.Palette.accent, in: RoundedRectangle(cornerRadius: 20))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct HTSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ht(17, .semibold, relativeTo: .body))
            .foregroundStyle(HT.Palette.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(HT.Palette.surfaceBorder))
            .opacity(configuration.isPressed ? 0.8 : 1)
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

/// A row of large choice buttons. Used for help level and reading speed.
struct HTSegmentedPicker<Option: Identifiable & Hashable>: View {
    let label: String
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options) { option in
                let selected = option == selection
                Button(title(option)) { selection = option }
                    .font(.ht(17, .bold, relativeTo: .body))
                    .foregroundStyle(selected ? HT.Palette.onAccent : HT.Palette.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(selected ? HT.Palette.accent : .clear, in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(6)
        .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.control))
        .overlay(RoundedRectangle(cornerRadius: HT.Radius.control).stroke(HT.Palette.surfaceBorder))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
