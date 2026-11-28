import AppKit
import SwiftUI

enum Theme {
    static let nsWindow = BackgroundStyle.rgb(0x0C0D0F)
    static let nsSilver = BackgroundStyle.rgb(0x9AA1AE)
    static let nsCell = BackgroundStyle.rgb(0x1E2023)
    static let nsCellSelected = BackgroundStyle.rgb(0x3A3F48)

    static let window = Color(nsColor: nsWindow)
    static let canvas = Color(nsColor: BackgroundStyle.rgb(0x08090A))
    static let panel = Color(nsColor: BackgroundStyle.rgb(0x22252A))
    static let silver = Color(nsColor: nsSilver)
    static let control = Color.white.opacity(0.06)
    static let controlActive = Color.white.opacity(0.16)
    static let primaryText = Color.white.opacity(0.92)
    static let secondaryText = silver
    static let dimText = Color.white.opacity(0.38)
    static let sidebar = Color(nsColor: BackgroundStyle.rgb(0x131416))
    static let content = Color(nsColor: BackgroundStyle.rgb(0x181A1D))
    static let hairline = Color.white.opacity(0.055)
    static let nsTable = BackgroundStyle.rgb(0x1E2023)
    static let silverGradient = LinearGradient(colors: [.white, silver], startPoint: .top, endPoint: .bottom)
    static let spring = Animation.spring(response: 0.34, dampingFraction: 0.84)
}

struct ToolButtonStyle: ButtonStyle {
    var isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isActive ? Theme.primaryText : Theme.secondaryText)
            .frame(width: 32, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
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
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(prominent ? AnyShapeStyle(Theme.silverGradient) : AnyShapeStyle(Theme.control))
            )
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
            .clickableCursor()
    }
}
