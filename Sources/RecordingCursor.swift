import AppKit
import CoreImage
import SwiftUI

enum CursorShape: String, Codable, CaseIterable, Identifiable {
    case arrow, wedge, touch

    var id: String { rawValue }
    var title: String { L10n.tr("video.cursor.shape.\(rawValue)") }

    var symbol: String {
        switch self {
        case .arrow: return "cursorarrow"
        case .wedge: return "location.north.fill"
        case .touch: return "circle.fill"
        }
    }
}

enum CursorFill: String, Codable, CaseIterable, Identifiable {
    case ink, light, amber, blue, teal, pink

    var id: String { rawValue }
    var title: String { L10n.tr("video.cursor.fill.\(rawValue)") }

    var hex: UInt32 {
        switch self {
        case .ink: return Theme.cursorInk
        case .light: return Theme.cursorLight
        case .amber: return Theme.cursorAmber
        case .blue: return Theme.cursorBlue
        case .teal: return Theme.cursorTeal
        case .pink: return Theme.cursorPink
        }
    }

    var color: CGColor {
        CGColor(
            srgbRed: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    var outline: CGColor {
        self == .light ? CGColor(gray: 0, alpha: 1) : CGColor(gray: 1, alpha: 1)
    }
}

struct CursorStyle: Codable, Equatable, Hashable, Identifiable {
    var shape: CursorShape
    var fill: CursorFill

    static let standard = CursorStyle(shape: .arrow, fill: .ink)
    static let all: [CursorStyle] = CursorShape.allCases.flatMap { shape in
        CursorFill.allCases.map { CursorStyle(shape: shape, fill: $0) }
    }

    var id: String { "\(shape.rawValue)-\(fill.rawValue)" }
    var name: String { "\(shape.title) · \(fill.title)" }
}

extension CursorGlyphs {
    static let styled: [CursorStyle: CursorGlyph] = {
        var glyphs: [CursorStyle: CursorGlyph] = [:]
        for style in CursorStyle.all where style != .standard {
            glyphs[style] = make(style)
        }
        return glyphs
    }()

    static func glyph(for kind: CursorKind, style: CursorStyle?) -> CursorGlyph? {
        guard let style, style != .standard else { return glyph(for: kind) }
        if style.shape == .touch || kind == .arrow || kind == .other {
            return styled[style] ?? glyph(for: kind)
        }
        return glyph(for: kind)
    }

    private static func make(_ style: CursorStyle) -> CursorGlyph? {
        let fill = style.fill
        switch style.shape {
        case .arrow:
            return make(width: 19, height: 26, hotspot: CGPoint(x: 3.5, y: 3)) { context in
                let points: [(Double, Double)] = [(0, 0), (0, 15.6), (3.7, 12.2), (6.1, 17.7), (8.4, 16.7), (6.05, 11.3), (11.1, 11.3)]
                outlined(context, polygon(points, dx: 3.5, dy: 3), outline: fill.outline, width: 2.4, fill: fill.color)
            }
        case .wedge:
            return make(width: 20, height: 24, hotspot: CGPoint(x: 3.5, y: 3)) { context in
                let points: [(Double, Double)] = [(0, 0), (1.9, 16.4), (5.9, 10.7), (12.8, 9.4)]
                outlined(context, polygon(points, dx: 3.5, dy: 3), outline: fill.outline, width: 3, fill: fill.color)
            }
        case .touch:
            return make(width: 24, height: 24, hotspot: CGPoint(x: 12, y: 12)) { context in
                let disc = CGRect(x: 4, y: 4, width: 16, height: 16)
                context.setFillColor(fill.color.copy(alpha: 0.82) ?? fill.color)
                context.fillEllipse(in: disc)
                context.setStrokeColor(fill.outline.copy(alpha: 0.95) ?? fill.outline)
                context.setLineWidth(1.6)
                context.strokeEllipse(in: disc.insetBy(dx: 0.8, dy: 0.8))
            }
        }
    }

    private static let previewContext = CIContext()

    static func preview(_ style: CursorStyle?) -> CGImage? {
        let glyph = self.glyph(for: .arrow, style: style)
        return glyph.flatMap { previewContext.createCGImage($0.image, from: $0.image.extent) }
    }
}

enum CursorPreviews {
    private static var cache: [String: CGImage] = [:]

    @MainActor
    static func image(_ style: CursorStyle?) -> CGImage? {
        let key = (style ?? .standard).id
        if let hit = cache[key] { return hit }
        let made = CursorGlyphs.preview(style)
        cache[key] = made
        return made
    }
}

struct CursorThumb: View {
    let style: CursorStyle?
    var side: CGFloat = 26

    var body: some View {
        if let image = CursorPreviews.image(style) {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: side, height: side)
        }
    }
}

struct CursorGallery: View {
    @Binding var style: CursorStyle?
    @State private var shape: CursorShape

    init(style: Binding<CursorStyle?>) {
        _style = style
        _shape = State(initialValue: style.wrappedValue?.shape ?? .arrow)
    }

    private var current: CursorStyle { style ?? .standard }

    private func pick(_ next: CursorStyle) {
        style = next == .standard ? nil : next
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(L10n.tr("video.cursor.style"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                Spacer(minLength: 8)
                Button {
                    if let next = CursorStyle.all.filter({ $0 != current }).randomElement() {
                        shape = next.shape
                        pick(next)
                    }
                } label: {
                    Label(L10n.tr("video.wallpaper.random"), systemImage: "shuffle")
                }
                .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
            }
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(CursorShape.allCases) { item in
                        Button {
                            shape = item
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 11, weight: .medium))
                                    .frame(width: 16)
                                Text(item.title)
                                    .font(.system(size: 12, weight: .medium))
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(Theme.primaryText)
                            .padding(.horizontal, 6)
                            .frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(shape == item ? Theme.controlActive : Color.clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(ClickableButtonStyle())
                        .accessibilityAddTraits(shape == item ? .isSelected : [])
                    }
                }
                .frame(width: 104)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(CursorFill.allCases) { fill in
                        let item = CursorStyle(shape: shape, fill: fill)
                        let isSelected = item == current
                        Button {
                            pick(item)
                        } label: {
                            CursorThumb(style: item, side: 30)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.lane))
                                .overlay(
                                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                        .strokeBorder(Color.accentColor, lineWidth: 2)
                                        .opacity(isSelected ? 1 : 0)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ClickableButtonStyle())
                        .help(item.name)
                        .accessibilityLabel(item.name)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 340)
    }
}

struct CursorStyleRow: View {
    @Binding var style: CursorStyle?
    @State private var showsGallery = false

    var body: some View {
        Button {
            showsGallery = true
        } label: {
            HStack(spacing: 10) {
                CursorThumb(style: style, side: 22)
                    .frame(width: 34, height: 30)
                    .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Theme.lane))
                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.tr("video.cursor.style"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.primaryText)
                    Text((style ?? .standard).name)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.dimText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.dimText)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
            .contentShape(Rectangle())
        }
        .buttonStyle(ClickableButtonStyle())
        .popover(isPresented: $showsGallery, arrowEdge: .leading) {
            CursorGallery(style: $style)
                .localizedRoot()
        }
    }
}
