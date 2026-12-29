import AppKit
import SwiftUI

struct VisualChoice<Option: Hashable, Art: View>: View {
    let title: String
    var detail: String?
    let options: [Option]
    let selection: Option
    var firstRow: Int?
    let label: (Option) -> String
    let onSelect: (Option) -> Void
    @ViewBuilder let art: (Option) -> Art

    private var rows: [[Option]] {
        guard let firstRow else { return [options] }
        return [Array(options.prefix(firstRow)), Array(options.dropFirst(firstRow))]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.primaryText)
                if let detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.dimText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(spacing: 12) {
                ForEach(rows, id: \.self) { row in
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(row, id: \.self) { option in
                            VisualTile(label: label(option), isSelected: option == selection) {
                                withAnimation(Theme.spring) { onSelect(option) }
                            } art: {
                                art(option)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

private struct VisualTile<Art: View>: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let art: () -> Art
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                art()
                    .frame(maxWidth: .infinity)
                    .frame(height: 74)
                    .background(isHovered ? Theme.controlActive : Theme.control)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                            .strokeBorder(Theme.accentTop.opacity(isSelected ? 1 : 0), lineWidth: 2.5)
                    )
                    .accessibilityHidden(true)
                Text(label)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Theme.primaryText : Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ClickableButtonStyle())
        .onHover { isHovered = $0 }
        .animation(Theme.spring, value: isHovered)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct SettingsIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Theme.primaryText)
            .frame(width: 30, height: 30)
            .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
            .accessibilityHidden(true)
    }
}

struct KeyCaps: View {
    let label: String

    private var keys: [String] {
        let modifiers = label.prefix { "⌃⌥⇧⌘".contains($0) }
        let key = label.dropFirst(modifiers.count)
        return modifiers.map(String.init) + (key.isEmpty ? [] : [String(key)])
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                    .padding(.horizontal, 7)
                    .frame(minWidth: 28)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(Theme.segment)
                            .shadow(color: Theme.shadow, radius: 0, y: 1.5)
                    )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

struct MiniWindow: View {
    var isDark: Bool?
    var radius: CGFloat = 5

    private var ink: Color { isDark.map { Color(white: $0 ? 1 : 0) } ?? Theme.primaryText }
    private var paper: Color {
        isDark.map { Color(nsColor: BackgroundStyle.rgb($0 ? 0x181A1D : 0xFFFFFF)) } ?? Theme.content
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { _ in Circle().fill(ink.opacity(0.3)).frame(width: 3, height: 3) }
                }
                ForEach(0..<2, id: \.self) { _ in Capsule().fill(ink.opacity(0.16)).frame(height: 3) }
                Spacer(minLength: 0)
            }
            .padding(5)
            .frame(width: 24)
            .background(ink.opacity(0.06))
            VStack(alignment: .leading, spacing: 4) {
                Capsule().fill(Theme.accentTop).frame(width: 18, height: 4)
                Capsule().fill(ink.opacity(0.2)).frame(height: 3)
                Capsule().fill(ink.opacity(0.2)).frame(height: 3).padding(.trailing, 10)
                Spacer(minLength: 0)
            }
            .padding(6)
        }
        .background(paper)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct AppearanceArt: View {
    let mode: AppearanceMode

    var body: some View {
        ZStack {
            MiniWindow(isDark: mode == .dark)
            if mode == .system {
                MiniWindow(isDark: true).mask(alignment: .trailing) {
                    GeometryReader { proxy in
                        Rectangle().frame(width: proxy.size.width / 2).offset(x: proxy.size.width / 2)
                    }
                }
            }
        }
        .shadow(color: Theme.shadow, radius: 4, y: 2)
        .frame(width: 84, height: 48)
    }
}

struct DockArt: View {
    let showsApp: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Capsule().fill(Theme.primaryText.opacity(0.2)).frame(width: 16, height: 3)
                Spacer(minLength: 0)
                RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(Theme.accentTop).frame(width: 7, height: 7)
                Capsule().fill(Theme.primaryText.opacity(0.2)).frame(width: 10, height: 3)
            }
            .padding(.horizontal, 8)
            .frame(height: 13)
            .background(Theme.controlActive)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Theme.primaryText.opacity(0.22))
                        .frame(width: 13, height: 13)
                        .opacity(index == 3 ? 0 : 1)
                        .overlay {
                            if index == 3 {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(showsApp ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.primaryText.opacity(0.22)))
                            }
                        }
                }
            }
            .padding(4)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.controlActive))
            .padding(.bottom, 6)
        }
    }
}

struct BackgroundFill: View {
    let style: BackgroundStyle
    var maxPixel = 96

    var body: some View {
        if let spec = style.texture {
            TextureFill(spec: spec, maxPixel: maxPixel)
        } else if let file = style.imageFile {
            if let image = BackgroundImages.image(named: file, maxPixel: maxPixel) {
                Image(decorative: image, scale: 2).resizable().scaledToFill()
            } else {
                Theme.controlActive
            }
        } else {
            style.swiftUIGradient
        }
    }
}

struct FramePreview: View {
    let frame: FrameSettings
    var scale: CGFloat = 0.24

    var body: some View {
        MiniWindow(radius: frame.background.isNone ? 0 : max(2, frame.cornerRadius * scale))
            .shadow(color: Theme.shadow, radius: 5, y: 2)
            .padding(frame.background.isNone ? 0 : frame.padding * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if !frame.background.isNone {
                    Color.clear.overlay { BackgroundFill(style: frame.background, maxPixel: 640) }.clipped()
                }
            }
            .accessibilityHidden(true)
    }
}

struct AfterCaptureArt: View {
    let option: AfterCapture

    var body: some View {
        switch option {
        case .preview: CornerPreviewArt(alignment: .bottomTrailing)
        case .editor: EditorArt(hasTimeline: false)
        }
    }
}

struct CornerPreviewArt: View {
    let alignment: Alignment

    var body: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(Theme.content)
            .shadow(color: Theme.shadow, radius: 4, y: 2)
            .overlay(alignment: .top) {
                Capsule().fill(Theme.primaryText.opacity(0.14)).frame(height: 3).padding(6)
            }
            .overlay(alignment: alignment) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Theme.accentGradient)
                    .frame(width: 36, height: 23)
                    .padding(6)
            }
            .frame(width: 92, height: 52)
    }
}

struct EditorArt: View {
    let hasTimeline: Bool

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Theme.accentGradient)
                VStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { _ in Capsule().fill(Theme.primaryText.opacity(0.2)).frame(height: 3) }
                    Spacer(minLength: 0)
                }
                .frame(width: 20)
            }
            if hasTimeline {
                HStack(spacing: 2) {
                    Capsule().fill(Theme.clip).frame(width: 42)
                    Capsule().fill(Theme.clip)
                }
                .frame(height: 6)
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.content))
        .shadow(color: Theme.shadow, radius: 4, y: 2)
        .frame(width: 92, height: 52)
    }
}

struct AfterRecordingArt: View {
    let option: AfterRecording

    var body: some View {
        switch option {
        case .preview: CornerPreviewArt(alignment: .bottomLeading)
        case .editor: EditorArt(hasTimeline: true)
        case .copy: ClipArt(symbol: "doc.on.clipboard.fill")
        case .link: ClipArt(symbol: "link")
        case .save: ClipArt(symbol: "folder.fill")
        }
    }
}

private struct ClipArt: View {
    let symbol: String

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Theme.accentGradient)
                .frame(width: 38, height: 26)
                .overlay { Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(Theme.accentForeground) }
            Image(systemName: "arrow.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Theme.dimText)
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Theme.primaryText)
                .frame(width: 28)
        }
    }
}

struct FormatArt: View {
    let loops: Bool

    var body: some View {
        ZStack {
            if loops {
                ForEach(0..<2, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Theme.accentTop.opacity(index == 0 ? 0.3 : 0.55))
                        .frame(width: 60, height: 38)
                        .offset(x: CGFloat(2 - index) * 6, y: CGFloat(index - 2) * 4)
                }
            }
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Theme.accentGradient)
                .frame(width: 60, height: 38)
                .overlay {
                    Image(systemName: loops ? "repeat" : "play.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.accentForeground)
                }
        }
    }
}

struct SizeArt: View {
    let fraction: Double

    var body: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(Theme.controlActive)
            .frame(width: 80, height: 48)
            .overlay(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Theme.accentGradient)
                    .frame(width: 80 * fraction, height: 48 * fraction)
            }
    }
}

struct FrameRateArt: View {
    let fps: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<max(2, fps / 3), id: \.self) { index in
                if index > 0 { Spacer(minLength: 0) }
                Capsule().fill(Theme.accentTop).frame(width: 2, height: 24)
            }
        }
        .frame(width: 82)
    }
}

struct OrganizeArt: View {
    let byApp: Bool

    var body: some View {
        if byApp {
            HStack(spacing: 12) {
                ForEach(Array([Theme.accentTop, Theme.speedBlock, Theme.clip].enumerated()), id: \.offset) { _, color in
                    Image(systemName: "folder.fill").font(.system(size: 24)).foregroundStyle(color)
                }
            }
        } else {
            HStack(spacing: 5) {
                ForEach(Array([Theme.accentTop, Theme.speedBlock, Theme.clip, Theme.accentTop].enumerated()), id: \.offset) { _, color in
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color).frame(width: 24, height: 18)
                }
            }
        }
    }
}

struct ExpiryArt: View {
    let days: Int?

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.accentGradient).frame(height: 11)
            Group {
                if let days {
                    Text("\(days)").font(.system(size: 18, weight: .bold).monospacedDigit())
                } else {
                    Image(systemName: "infinity").font(.system(size: 17, weight: .bold))
                }
            }
            .foregroundStyle(Theme.primaryText)
            .frame(maxHeight: .infinity)
        }
        .frame(width: 44, height: 46)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .shadow(color: Theme.shadow, radius: 3, y: 1)
    }
}
