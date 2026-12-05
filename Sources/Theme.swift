import AppKit
import SwiftUI

extension NSColor {
    static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }

    static func adaptive(light: UInt32, dark: UInt32) -> NSColor {
        adaptive(light: BackgroundStyle.rgb(light), dark: BackgroundStyle.rgb(dark))
    }

    static func ink(light: Double, dark: Double) -> NSColor {
        adaptive(light: NSColor(white: 0, alpha: light), dark: NSColor(white: 1, alpha: dark))
    }

    func resolved(for appearance: NSAppearance) -> CGColor {
        var color = cgColor
        appearance.performAsCurrentDrawingAppearance { color = self.cgColor }
        return color
    }
}

enum Radius {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 6
    static let md: CGFloat = 8
    static let lg: CGFloat = 12
    static let xl: CGFloat = 16
}

enum Theme {
    static let nsWindow = NSColor.adaptive(light: 0xF5F5F7, dark: 0x0C0D0F)
    static let nsSilver = NSColor.adaptive(light: 0x5A606B, dark: 0x9AA1AE)
    static let nsCell = NSColor.adaptive(light: 0xF2F2F5, dark: 0x1E2023)
    static let nsCellSelected = NSColor.adaptive(light: 0xDCDFE5, dark: 0x3A3F48)
    static let nsTable = NSColor.adaptive(light: 0xF4F4F6, dark: 0x1E2023)
    static let nsPrimaryText = NSColor.adaptive(light: BackgroundStyle.rgb(0x1D1D1F), dark: NSColor(white: 1, alpha: 0.92))
    static let nsHairline = NSColor.ink(light: 0.07, dark: 0.055)
    static let nsSelection = NSColor.ink(light: 0.07, dark: 0.1)
    static let nsControl = NSColor.ink(light: 0.05, dark: 0.06)
    static let nsCheckerLight = NSColor.adaptive(light: NSColor(white: 0.94, alpha: 1), dark: NSColor(white: 0.16, alpha: 1))
    static let nsCheckerDark = NSColor.adaptive(light: NSColor(white: 0.87, alpha: 1), dark: NSColor(white: 0.2, alpha: 1))

    static let window = Color(nsColor: nsWindow)
    static let canvas = Color(nsColor: .adaptive(light: 0xE8E8EC, dark: 0x08090A))
    static let panel = Color(nsColor: .adaptive(light: 0xFFFFFF, dark: 0x22252A))
    static let silver = Color(nsColor: nsSilver)
    static let control = Color(nsColor: nsControl)
    static let controlActive = Color(nsColor: .ink(light: 0.1, dark: 0.16))
    static let segment = Color(nsColor: .adaptive(light: 0xFFFFFF, dark: 0x464B55))
    static let primaryText = Color(nsColor: nsPrimaryText)
    static let secondaryText = silver
    static let dimText = Color(nsColor: .adaptive(light: BackgroundStyle.rgb(0x6A6D75), dark: NSColor(white: 1, alpha: 0.5)))
    static let sidebar = Color(nsColor: .adaptive(light: 0xF5F5F7, dark: 0x131416))
    static let content = Color(nsColor: .adaptive(light: 0xFFFFFF, dark: 0x181A1D))
    static let hairline = Color(nsColor: nsHairline)
    static let table = Color(nsColor: nsTable)
    static let fill = Color(nsColor: .ink(light: 0.04, dark: 0.05))
    static let rowActive = Color(nsColor: .ink(light: 0.065, dark: 0.09))
    static let rowTarget = Color(nsColor: .ink(light: 0.12, dark: 0.2))
    static let hover = Color(nsColor: .ink(light: 0.04, dark: 0.055))
    static let ring = Color(nsColor: .ink(light: 0.22, dark: 0.32))
    static let emphasis = Color(nsColor: .adaptive(light: .black, dark: .white))
    static let scrim = Color(nsColor: .adaptive(light: NSColor(white: 0, alpha: 0.22), dark: NSColor(white: 0, alpha: 0.55)))
    static let shadow = Color(nsColor: .adaptive(light: NSColor(white: 0, alpha: 0.14), dark: NSColor(white: 0, alpha: 0.4)))
    static let floating = Color(nsColor: .adaptive(light: NSColor(white: 1, alpha: 0.94), dark: NSColor(white: 0, alpha: 0.72)))
    static let badgeText = Color(nsColor: .adaptive(light: 0x1F56C8, dark: 0x8FB4FF))
    static let badgeFill = Color(nsColor: .adaptive(light: BackgroundStyle.rgb(0x3B6FE0).withAlphaComponent(0.13), dark: BackgroundStyle.rgb(0x3B6FE0).withAlphaComponent(0.28)))
    static let speedText = Color(nsColor: .adaptive(light: 0xA14D00, dark: 0xFFB86B))
    static let speedFill = Color(nsColor: .adaptive(light: BackgroundStyle.rgb(0xF08A1C).withAlphaComponent(0.15), dark: BackgroundStyle.rgb(0xF08A1C).withAlphaComponent(0.28)))
    static let silverTop = Color(nsColor: .adaptive(light: 0x4D535D, dark: 0xFFFFFF))
    static let silverBottom = Color(nsColor: .adaptive(light: 0x2A2D33, dark: 0x9AA1AE))
    static let silverGradient = LinearGradient(colors: [silverTop, silverBottom], startPoint: .top, endPoint: .bottom)
    static let spring = Animation.spring(response: 0.34, dampingFraction: 0.84)
}

struct ToolButtonStyle: ButtonStyle {
    var isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isActive ? Theme.primaryText : Theme.secondaryText)
            .frame(width: 32, height: 30)
            .background(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .fill(isActive ? Theme.controlActive : (configuration.isPressed ? Theme.control : Color.clear))
            )
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isActive)
            .clickableCursor()
    }
}

struct PillButtonStyle: ButtonStyle {
    var prominent: Bool = false
    var height: CGFloat = 30
    var fontSize: CGFloat = 13
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: prominent ? .semibold : .medium))
            .foregroundStyle(prominent ? Theme.window : Theme.primaryText)
            .padding(.horizontal, 14)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .fill(prominent ? AnyShapeStyle(Theme.silverGradient) : AnyShapeStyle(Theme.control))
            )
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
            .clickableCursor()
    }
}

struct IconPillButtonStyle: ButtonStyle {
    var size: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        IconPill(configuration: configuration, size: size)
    }

    private struct IconPill: View {
        let configuration: ButtonStyleConfiguration
        let size: CGFloat
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isHovered ? Theme.primaryText : Theme.secondaryText)
                .frame(width: size + 4, height: size)
                .background(
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .fill(isHovered ? Theme.controlActive : Theme.control)
                )
                .contentShape(Rectangle())
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
                .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: isHovered)
                .onHover { isHovered = $0 && isEnabled }
                .clickableCursor()
        }
    }
}
