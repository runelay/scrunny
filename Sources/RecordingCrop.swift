import AppKit
import SwiftUI

struct CropRect: Codable, Equatable, Hashable {
    static let minimum = 0.1

    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(x: Double, y: Double, width: Double, height: Double) {
        let width = min(1, max(Self.minimum, width.isFinite ? width : 1))
        let height = min(1, max(Self.minimum, height.isFinite ? height : 1))
        self.width = width
        self.height = height
        self.x = min(1 - width, max(0, x.isFinite ? x : 0))
        self.y = min(1 - height, max(0, y.isFinite ? y : 0))
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            x: try container.decode(Double.self, forKey: .x),
            y: try container.decode(Double.self, forKey: .y),
            width: try container.decode(Double.self, forKey: .width),
            height: try container.decode(Double.self, forKey: .height)
        )
    }

    static let full = CropRect(x: 0, y: 0, width: 1, height: 1)

    var isFull: Bool { width > 0.999 && height > 0.999 }

    var mirrored: CropRect { CropRect(x: 1 - x - width, y: y, width: width, height: height) }

    func rect(in extent: CGRect) -> CGRect {
        CGRect(
            x: extent.minX + x * extent.width,
            y: extent.minY + (1 - y - height) * extent.height,
            width: width * extent.width,
            height: height * extent.height
        )
    }

    func map(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - x) / width, y: (point.y - y) / height)
    }
}

extension CursorTrack {
    func cropped(to crop: CropRect, duration: Double) -> CursorTrack? {
        CursorTrack(
            moves: moves.map { move in
                let point = crop.map(CGPoint(x: move.x, y: move.y))
                return MotionMove(t: move.t, x: Double(point.x), y: Double(point.y), kind: move.kind)
            },
            clicks: clicks.map { click in
                let point = crop.map(CGPoint(x: click.x, y: click.y))
                return MotionPoint(t: click.t, x: Double(point.x), y: Double(point.y), onTarget: click.onTarget)
            },
            duration: duration
        )
    }
}

final class CroppedCursorCache: @unchecked Sendable {
    private let lock = NSLock()
    private var entry: (crop: CropRect, track: CursorTrack?)?

    func track(_ base: CursorTrack?, crop: CropRect?, duration: Double) -> CursorTrack? {
        guard let crop, !crop.isFull, let base else { return base }
        lock.lock()
        defer { lock.unlock() }
        if let entry, entry.crop == crop {
            return entry.track
        }
        let made = base.cropped(to: crop, duration: duration)
        entry = (crop, made)
        return made
    }
}

enum CropAspect: String, CaseIterable, Identifiable {
    case free, original, wide, classic, square, tall

    var id: String { rawValue }

    var title: String {
        switch self {
        case .free: return L10n.tr("video.crop.free")
        case .original: return L10n.tr("video.crop.original")
        case .wide: return "16:9"
        case .classic: return "4:3"
        case .square: return "1:1"
        case .tall: return "9:16"
        }
    }

    func ratio(original: Double) -> Double? {
        switch self {
        case .free: return nil
        case .original: return original
        case .wide: return 16.0 / 9
        case .classic: return 4.0 / 3
        case .square: return 1
        case .tall: return 9.0 / 16
        }
    }
}

struct CropSheet: View {
    let title: String
    let source: URL
    let isMirrored: Bool
    let initial: CropRect?
    var time = 0.0
    let apply: (CropRect?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var image: CGImage?
    @State private var crop = CropRect.full
    @State private var aspect = CropAspect.free
    @State private var anchor: CropRect?

    private var original: Double {
        image.map { Double($0.width) / Double(max(1, $0.height)) } ?? 16.0 / 9
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            ZStack {
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.canvas)
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaleEffect(x: isMirrored ? -1 : 1, y: 1)
                        .aspectRatio(CGFloat(original), contentMode: .fit)
                        .overlay(GeometryReader { proxy in editor(proxy.size) })
                        .padding(10)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(width: 560, height: 340)
            SegmentedPicker(values: CropAspect.allCases, selected: aspect, title: \.title, fontSize: 11) { pick($0) }
            HStack(spacing: 8) {
                Button(L10n.tr("video.crop.reset")) {
                    aspect = .free
                    crop = .full
                }
                .buttonStyle(PillButtonStyle())
                Spacer()
                Button(L10n.tr("common.cancel")) { dismiss() }
                    .buttonStyle(PillButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(L10n.tr("video.crop.apply")) {
                    let result = isMirrored ? crop.mirrored : crop
                    apply(result.isFull ? nil : result)
                    dismiss()
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .background(Theme.panel)
        .task {
            let source = source
            let time = time
            image = await Task.detached(priority: .userInitiated) { VideoFiles.firstFrame(source, maxPixel: 1400, at: time) }.value
            let start = initial ?? .full
            crop = isMirrored ? start.mirrored : start
        }
    }

    private func pick(_ next: CropAspect) {
        aspect = next
        guard let ratio = next.ratio(original: original) else { return }
        let relative = ratio / original
        var width = crop.width
        var height = width / relative
        if height > 1 {
            height = 1
            width = relative
        }
        if width > 1 {
            width = 1
            height = 1 / relative
        }
        crop = CropRect(x: crop.x + (crop.width - width) / 2, y: crop.y + (crop.height - height) / 2, width: width, height: height)
    }

    private func editor(_ size: CGSize) -> some View {
        let rect = CGRect(x: crop.x * size.width, y: crop.y * size.height, width: crop.width * size.width, height: crop.height * size.height)
        return ZStack(alignment: .topLeading) {
            Path { path in
                path.addRect(CGRect(origin: .zero, size: size))
                path.addRect(rect)
            }
            .fill(Theme.scrim, style: FillStyle(eoFill: true))
            .allowsHitTesting(false)
            Rectangle()
                .strokeBorder(Theme.glassLight, lineWidth: 1.5)
                .contentShape(Rectangle())
                .pointer(anchor == nil ? .grab : .grabbing)
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
                .gesture(drag(size) { start, dx, dy in
                    CropRect(x: start.x + dx, y: start.y + dy, width: start.width, height: start.height)
                })
            ForEach(0..<4, id: \.self) { corner in
                let right = corner % 2 == 1
                let bottom = corner >= 2
                Circle()
                    .fill(Theme.glassLight)
                    .frame(width: 12, height: 12)
                    .shadow(color: Theme.shadow, radius: 2, y: 1)
                    .contentShape(Rectangle().inset(by: -6))
                    .pointer(.crosshair)
                    .offset(x: (right ? rect.maxX : rect.minX) - 6, y: (bottom ? rect.maxY : rect.minY) - 6)
                    .gesture(drag(size) { start, dx, dy in
                        resized(start, dx: dx, dy: dy, right: right, bottom: bottom)
                    })
            }
        }
    }

    private func resized(_ start: CropRect, dx: Double, dy: Double, right: Bool, bottom: Bool) -> CropRect {
        var left = start.x
        var top = start.y
        var far = start.x + start.width
        var low = start.y + start.height
        if right {
            far = min(1, max(left + CropRect.minimum, far + dx))
        } else {
            left = max(0, min(far - CropRect.minimum, left + dx))
        }
        if bottom {
            low = min(1, max(top + CropRect.minimum, low + dy))
        } else {
            top = max(0, min(low - CropRect.minimum, top + dy))
        }
        var width = far - left
        var height = low - top
        if let ratio = aspect.ratio(original: original) {
            let relative = ratio / original
            if width / height > relative {
                width = height * relative
            } else {
                height = width / relative
            }
            if !right { left = far - width }
            if !bottom { top = low - height }
        }
        return CropRect(x: left, y: top, width: width, height: height)
    }

    private func drag(_ size: CGSize, _ change: @escaping (CropRect, Double, Double) -> CropRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = anchor ?? crop
                anchor = start
                crop = change(start, Double(value.translation.width / max(1, size.width)), Double(value.translation.height / max(1, size.height)))
            }
            .onEnded { _ in anchor = nil }
    }
}

struct CropRow: View {
    let title: String
    let source: URL
    var isMirrored = false
    @Binding var crop: CropRect?
    @State private var showsSheet = false

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.primaryText)
                if let crop {
                    Text("\(Int((crop.width * 100).rounded()))% × \(Int((crop.height * 100).rounded()))%")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Theme.dimText)
                }
            }
            Spacer(minLength: 8)
            if crop != nil {
                Button(L10n.tr("video.crop.reset")) { crop = nil }
                    .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
            }
            Button {
                showsSheet = true
            } label: {
                Label(L10n.tr("video.crop.edit"), systemImage: "crop")
            }
            .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
        }
        .sheet(isPresented: $showsSheet) {
            CropSheet(title: title, source: source, isMirrored: isMirrored, initial: crop) { crop = $0 }
                .localizedRoot()
        }
    }
}
