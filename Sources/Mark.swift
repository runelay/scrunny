import AppKit
import SwiftUI

enum ScrunnyMark {
    static let armRatio: CGFloat = 264 / 400
    static let strokeRatio: CGFloat = 92 / 400
    static let radiusRatio: CGFloat = 56 / 400

    static func path(in rect: CGRect, stroke: CGFloat, arm: CGFloat, radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        func bracket(corner: CGPoint, sx: CGFloat, sy: CGFloat) {
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: corner.x + x * sx, y: corner.y + y * sy) }
            path.move(to: p(arm, 0))
            path.addLine(to: p(arm, stroke))
            path.addLine(to: p(stroke, stroke))
            path.addLine(to: p(stroke, arm))
            path.addLine(to: p(0, arm))
            path.addArc(tangent1End: p(0, 0), tangent2End: p(arm, 0), radius: radius)
            path.closeSubpath()
        }
        bracket(corner: CGPoint(x: rect.minX, y: rect.maxY), sx: 1, sy: -1)
        bracket(corner: CGPoint(x: rect.maxX, y: rect.minY), sx: -1, sy: 1)
        return path
    }

    static func iconPath(in rect: CGRect) -> CGPath {
        let side = min(rect.width, rect.height)
        let square = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
        return path(in: square, stroke: side * strokeRatio, arm: side * armRatio, radius: side * radiusRatio)
    }

    static let menuBarImage: NSImage = {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { bounds in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let scale = max(1, abs(ctx.userSpaceToDeviceSpaceTransform.a))
            func snap(_ value: CGFloat) -> CGFloat { max(1, (value * scale).rounded()) / scale }
            let outer = snap(14)
            let origin = CGPoint(x: snap((bounds.width - outer) / 2), y: snap((bounds.height - outer) / 2))
            let stroke = snap(1.5)
            let arm = snap(outer * armRatio)
            let rect = CGRect(origin: origin, size: CGSize(width: outer, height: outer))
            ctx.addPath(path(in: rect, stroke: stroke, arm: arm, radius: min(outer * radiusRatio, stroke * 1.3)))
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Scrunny"
        return image
    }()
}

struct MarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var transform = CGAffineTransform(translationX: 0, y: rect.minY + rect.maxY).scaledBy(x: 1, y: -1)
        return Path(ScrunnyMark.iconPath(in: rect).copy(using: &transform) ?? ScrunnyMark.iconPath(in: rect))
    }
}

struct MarkView: View {
    var size: CGFloat

    var body: some View {
        MarkShape()
            .fill(Theme.silverGradient)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
