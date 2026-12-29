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
    static let accentHex: UInt32 = 0x80B5FF
    static let accentTop = Color(nsColor: BackgroundStyle.rgb(accentHex))
    static let accentBottom = Color(nsColor: BackgroundStyle.rgb(0x65A3FA))
    static let accentEdge = Color(nsColor: BackgroundStyle.rgb(0x397ACB))
    static let accentGradient = LinearGradient(colors: [accentTop, accentBottom], startPoint: .top, endPoint: .bottom)
    static let accentForeground = Color(nsColor: BackgroundStyle.rgb(0x0A203D))
    static let accentInk = Color(nsColor: .adaptive(light: 0x1353A2, dark: accentHex))

    static func primaryButtonLabel(_ contrast: ColorSchemeContrast) -> Color {
        contrast == .increased ? accentForeground : .white
    }

    static let badgeText = accentInk
    static let badgeFill = accentTop.opacity(0.18)
    static let nsStudio = NSColor.adaptive(light: 0xEEEEF1, dark: 0x151618)
    static let studio = Color(nsColor: nsStudio)
    static let card = Color(nsColor: .adaptive(light: 0xFFFFFF, dark: 0x222326))
    static let lane = Color(nsColor: .ink(light: 0.045, dark: 0.045))
    static let clip = Color(nsColor: .adaptive(light: 0xE8AC3C, dark: 0xD79B2B))
    static let clipText = Color(nsColor: .adaptive(light: BackgroundStyle.rgb(0x2E2000).withAlphaComponent(0.86), dark: BackgroundStyle.rgb(0x2B1C00).withAlphaComponent(0.88)))
    @available(*, deprecated, renamed: "accentTop")
    static let violet = accentTop
    static let zoomBlock = accentTop
    static let layoutBlock = Color(nsColor: .adaptive(light: 0x3B6FE0, dark: 0x4477E8))
    static let maskBlock = Color(nsColor: .adaptive(light: 0x5F6673, dark: 0x6F7785))
    static let recordingBlock = Color(nsColor: .adaptive(light: 0xD23A34, dark: 0xE5484D))
    static let waveform = Color(nsColor: NSColor(white: 1, alpha: 0.34))
    static let speedBlock = Color(nsColor: .adaptive(light: 0x16998A, dark: 0x1FA595))
    static let voiceBlock = Color(nsColor: .adaptive(light: 0xC2447A, dark: 0xCB4F85))
    static let glassLight = Color(nsColor: NSColor(white: 1, alpha: 1))
    static let glassDark = Color(nsColor: NSColor(white: 0, alpha: 1))
    static let blockShadow = Color(nsColor: NSColor(white: 0, alpha: 0.5))
    static let cursorInk: UInt32 = 0x000000
    static let cursorLight: UInt32 = 0xFFFFFF
    static let cursorAmber: UInt32 = 0xE8AC3C
    static let cursorBlue: UInt32 = 0x4477E8
    static let cursorTeal: UInt32 = 0x1FA595
    static let cursorPink: UInt32 = 0xCB4F85
    static let danger = Color(nsColor: .adaptive(light: 0xC6302B, dark: 0xFF6961))
    static let blockText = Color(nsColor: NSColor(white: 1, alpha: 0.96))
    static let blockHighlight = Color(nsColor: NSColor(white: 1, alpha: 0.2))
    static let silverTop = Color(nsColor: .adaptive(light: 0x4D535D, dark: 0xFFFFFF))
    static let silverBottom = Color(nsColor: .adaptive(light: 0x2A2D33, dark: 0x9AA1AE))
    static let silverGradient = LinearGradient(colors: [silverTop, silverBottom], startPoint: .top, endPoint: .bottom)
    static let spring = Animation.spring(response: 0.34, dampingFraction: 0.84)
    static let elastic = Animation.spring(response: 0.42, dampingFraction: 0.6)
    static let settle = Animation.spring(response: 0.3, dampingFraction: 0.74)
}

struct GhostIconButtonStyle: ButtonStyle {
    var isActive = false
    var size: CGFloat = 28
    var iconSize: CGFloat = 13

    func makeBody(configuration: Configuration) -> some View {
        GhostIcon(configuration: configuration, isActive: isActive, size: size, iconSize: iconSize)
    }

    private struct GhostIcon: View {
        let configuration: ButtonStyleConfiguration
        let isActive: Bool
        let size: CGFloat
        let iconSize: CGFloat
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(isActive || isHovered ? Theme.primaryText : Theme.secondaryText)
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .fill(isActive ? Theme.controlActive : (isHovered ? Theme.control : Color.clear))
                )
                .contentShape(Rectangle())
                .scaleEffect(configuration.isPressed ? 0.9 : 1)
                .opacity(isEnabled ? 1 : 0.35)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: isHovered)
                .animation(Theme.spring, value: isActive)
                .onHover { isHovered = $0 && isEnabled }
                .clickableCursor()
        }
    }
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

struct GlassSurface: View {
    var radius: CGFloat

    var body: some View {
        if #available(macOS 26, *) {
            Color.clear.glassEffect(.regular, in: .rect(cornerRadius: radius))
        } else {
            BlurView(material: .popover, radius: radius)
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center), lineWidth: 0.5)
                )
        }
    }
}

struct WindowGlass: View {
    var body: some View {
        BlurView(material: .sidebar, radius: 0).overlay(Theme.window.opacity(0.55))
    }
}

struct BlurView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        if radius > 0 {
            let edge = radius * 2 + 1
            let mask = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
                NSColor.black.setFill()
                NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
                return true
            }
            mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
            mask.resizingMode = .stretch
            view.maskImage = mask
        }
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct PillButtonStyle: ButtonStyle {
    var prominent: Bool = false
    var height: CGFloat = 30
    var fontSize: CGFloat = 13
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .medium))
            .foregroundStyle(prominent ? Theme.primaryButtonLabel(contrast) : Theme.primaryText)
            .padding(.horizontal, 14)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .fill(prominent ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.control))
            )
            .overlay {
                if prominent {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .strokeBorder(Theme.accentEdge, lineWidth: 1)
                    RoundedRectangle(cornerRadius: Radius.md - 1, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.28), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
                        .padding(1)
                } else {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .fill(Theme.primaryText.opacity(0.05))
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .strokeBorder(Theme.primaryText.opacity(0.10), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
            .clickableCursor()
    }
}

struct SwitchToggleStyle: ToggleStyle {
    var showsLabel = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            if showsLabel {
                configuration.label
            }
            Capsule()
                .fill(configuration.isOn ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.primaryText.opacity(0.16)))
                .frame(width: 34, height: 20)
                .overlay(
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                        .frame(width: 16, height: 16)
                        .offset(x: configuration.isOn ? 7 : -7)
                )
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isOn)
        }
        .contentShape(Rectangle())
        .onTapGesture { configuration.isOn.toggle() }
        .opacity(isEnabled ? 1 : 0.4)
        .clickableCursor()
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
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

struct GlassMaterial: View {
    var color: Color
    var radius: CGFloat = Radius.md
    var intensity: Double = 1
    var tint: Double = 0.95
    var isSelected = false
    var isLifted = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if reduceTransparency {
            shape.fill(color)
                .overlay(shape.strokeBorder(Theme.glassLight.opacity(isSelected ? 0.7 : 0), lineWidth: 1))
        } else {
            let glow = intensity * (isLifted ? 1.3 : isHovered ? 1.18 : 1)
            GeometryReader { proxy in
                let height = proxy.size.height
                ZStack {
                    shape.fill(color.opacity(tint))
                    shape.fill(LinearGradient(
                        stops: [
                            .init(color: Theme.glassLight.opacity(0.3 * glow), location: 0),
                            .init(color: Theme.glassLight.opacity(0), location: 0.48),
                            .init(color: Theme.glassDark.opacity(0.06 * intensity), location: 0.52),
                            .init(color: Theme.glassDark.opacity(0.34 * intensity), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                    shape.fill(RadialGradient(
                        colors: [Theme.glassLight.opacity(0.42 * glow), Theme.glassLight.opacity(0)],
                        center: UnitPoint(x: 0.36, y: 0.02),
                        startRadius: 2,
                        endRadius: max(24, height * 1.9)
                    ))
                    shape.fill(RadialGradient(
                        colors: [Theme.glassLight.opacity(0.26 * glow), Theme.glassLight.opacity(0)],
                        center: UnitPoint(x: 0.74, y: 0),
                        startRadius: 2,
                        endRadius: max(18, height * 1.5)
                    ))
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Theme.glassLight.opacity(min(1, (isSelected ? 0.95 : 0.55) * glow)), Theme.glassLight.opacity(isSelected ? 0.3 : 0)],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: isSelected ? 1 : 0.5)
                        ),
                        lineWidth: 1.2
                    )
                    shape.inset(by: 1.2)
                        .strokeBorder(color, lineWidth: 1)
                        .opacity(isSelected ? 0.7 : 0)
                }
            }
            .onHover { isHovered = $0 }
        }
    }
}

struct GlassWell: View {
    var radius: CGFloat = Radius.md

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(Theme.lane)
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [Theme.glassDark.opacity(0.35), Theme.glassDark.opacity(0)], startPoint: .top, endPoint: .center),
                lineWidth: 1
            ))
    }
}
