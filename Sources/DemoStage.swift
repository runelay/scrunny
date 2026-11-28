#if DEMO
import AppKit
import SwiftUI

@MainActor
final class DemoStage {
    static let size = CGSize(width: 960, height: 600)

    struct Frame {
        let time: Double
        let image: CGImage
    }

    var views: [(view: NSView, frame: () -> CGRect, alpha: () -> CGFloat)] = []
    var backdrop: ((CGContext, Double) -> Void)?
    var overlay: ((CGContext, Double) -> Void)?
    var usesCrosshair = false
    private var frames: [Frame] = []
    private var origin = Date()
    private var isRecording = false
    private var from = CGPoint(x: 700, y: 420)
    private var to = CGPoint(x: 700, y: 420)
    private var moveStart = 0.0
    private var moveDuration = 0.0
    private var pressedAt: Double?
    private var releasedAt: Double?

    var now: Double { Date().timeIntervalSince(origin) / Demo.slowdown }

    var cursor: CGPoint {
        guard moveDuration > 0 else { return to }
        let t = min(1, max(0, (now - moveStart) / moveDuration))
        let eased = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        return CGPoint(x: from.x + (to.x - from.x) * eased, y: from.y + (to.y - from.y) * eased)
    }

    func place(_ point: CGPoint) {
        from = point
        to = point
        moveDuration = 0
    }

    func wait(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * Demo.slowdown * 1_000_000_000))
    }

    func move(to point: CGPoint, _ duration: Double = 0.55, whileMoving: ((CGPoint) -> Void)? = nil) async {
        from = cursor
        to = point
        moveStart = now
        moveDuration = duration
        while now < moveStart + duration {
            whileMoving?(cursor)
            try? await Task.sleep(nanoseconds: 12_000_000)
        }
        whileMoving?(point)
    }

    private func target(at point: CGPoint) -> (view: NSView, event: (NSEvent.EventType) -> NSEvent?)? {
        for entry in views.reversed() where entry.frame().contains(point) {
            guard let window = entry.view.window else { continue }
            let frame = entry.frame()
            let scale = entry.view.bounds.width / frame.width
            let local = CGPoint(x: (point.x - frame.minX) * scale, y: window.frame.height - (point.y - frame.minY) * scale)
            guard let hit = (window.contentView?.superview ?? entry.view).hitTest(local) else { continue }
            return (hit, { type in
                NSEvent.mouseEvent(
                    with: type, location: local, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                )
            })
        }
        return nil
    }

    func click(at point: CGPoint, _ duration: Double = 0.55, action: (() -> Void)? = nil) async {
        await move(to: point, duration)
        await wait(0.08)
        pressedAt = now
        releasedAt = nil
        let hit = action == nil ? target(at: point) : nil
        if let hit, let event = hit.event(.leftMouseDown) { hit.view.mouseDown(with: event) }
        await wait(0.11)
        if let hit, let event = hit.event(.leftMouseUp) { hit.view.mouseUp(with: event) }
        releasedAt = now
        action?()
    }

    func drag(from start: CGPoint, to end: CGPoint, _ duration: Double, sends: Bool = true, whileMoving: ((CGPoint) -> Void)? = nil) async {
        await move(to: start, 0.45)
        let hit = sends ? target(at: start) : nil
        pressedAt = now
        releasedAt = nil
        if let hit, let event = hit.event(.leftMouseDown) { hit.view.mouseDown(with: event) }
        await move(to: end, duration) { [weak self] point in
            if let hit, let event = self?.target(at: point)?.event(.leftMouseDragged) { hit.view.mouseDragged(with: event) }
            whileMoving?(point)
        }
        if let hit, let event = target(at: end)?.event(.leftMouseUp) { hit.view.mouseUp(with: event) }
        releasedAt = now
    }

    func record(_ script: @escaping @MainActor () async -> Void) async {
        origin = Date()
        isRecording = true
        let task = Task { @MainActor in
            await script()
            self.isRecording = false
        }
        var next = 0.0
        while isRecording {
            if now >= next {
                frames.append(Frame(time: now, image: snapshot()))
                next = max(next + 1 / Demo.rate, now)
            }
            try? await Task.sleep(nanoseconds: 4_000_000)
        }
        await task.value
    }

    private func snapshot() -> CGImage {
        let time = now
        Library.shared.objectWillChange.send()
        let width = Int(Self.size.width) * 2
        let height = Int(Self.size.height) * 2
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)!
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 2, y: -2)
        ctx.interpolationQuality = .high
        ctx.setFillColor(Theme.nsWindow.cgColor)
        ctx.fill(CGRect(origin: .zero, size: Self.size))
        backdrop?(ctx, time)
        for entry in views {
            let alpha = entry.alpha()
            guard alpha > 0 else { continue }
            let frame = entry.frame()
            let bounds = entry.view.bounds
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2), bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ) else { continue }
            rep.size = bounds.size
            refresh(entry.view)
            entry.view.cacheDisplay(in: bounds, to: rep)
            guard let image = rep.retagging(with: .sRGB)?.cgImage else { continue }
            ctx.saveGState()
            ctx.setAlpha(alpha)
            Demo.draw(image, in: frame, ctx: ctx)
            ctx.restoreGState()
        }
        overlay?(ctx, time)
        drawCursor(ctx)
        let big = ctx.makeImage()!
        let opaque = CGImageAlphaInfo.noneSkipLast.rawValue
        let small = CGContext(data: nil, width: width / 2, height: height / 2, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: opaque)!
        small.interpolationQuality = .high
        small.draw(big, in: CGRect(origin: .zero, size: Self.size))
        return small.makeImage()!
    }

    private func refresh(_ view: NSView) {
        func mark(_ view: NSView) {
            if String(describing: type(of: view)).contains("NSHostingView") {
                view.needsLayout = true
            }
            view.subviews.forEach(mark)
        }
        mark(view)
        view.layoutSubtreeIfNeeded()
    }

    private func drawCursor(_ ctx: CGContext) {
        let point = cursor
        if let pressedAt {
            let t = (now - pressedAt) / 0.45
            if t < 1 {
                ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.5 * (1 - t)).cgColor)
                ctx.setLineWidth(2)
                let radius = 6 + 14 * t
                ctx.strokeEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            }
        }
        ctx.saveGState()
        ctx.translateBy(x: point.x, y: point.y)
        if usesCrosshair {
            for (color, width) in [(NSColor.white, 3.4), (NSColor.black, 1.4)] {
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(width)
                ctx.strokeLineSegments(between: [CGPoint(x: -10, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 0, y: -10), CGPoint(x: 0, y: 10)])
            }
        } else {
            let scale: CGFloat = pressedAt != nil && releasedAt == nil ? 1.2 : 1.35
            ctx.scaleBy(x: scale, y: scale)
            let points: [(CGFloat, CGFloat)] = [(0, 0), (0, 16.5), (3.9, 12.9), (6.5, 18.8), (9.1, 17.6), (6.6, 11.9), (11.8, 11.6)]
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
            ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 4, color: NSColor.black.withAlphaComponent(0.45).cgColor)
            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.addPath(path)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1.3)
            ctx.setLineJoin(.round)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    func write(to directory: String) {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        var lines: [String] = []
        for (index, frame) in frames.enumerated() {
            let name = String(format: "%03d.png", index)
            let data = NSBitmapImageRep(cgImage: frame.image).representation(using: .png, properties: [:])
            try? data?.write(to: URL(fileURLWithPath: "\(directory)/\(name)"))
            let end = index + 1 < frames.count ? frames[index + 1].time : frame.time + 1 / Demo.rate
            lines.append("\(name) \(Int(((end - frame.time) * 1000).rounded()))")
        }
        try? lines.joined(separator: "\n").write(toFile: "\(directory)/frames.txt", atomically: true, encoding: .utf8)
        print("frames", frames.count, "seconds", frames.last?.time ?? 0)
    }
}
#endif
