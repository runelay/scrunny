import AppKit
import SwiftUI

final class CanvasView: NSView, NSTextFieldDelegate {
    let model: EditorModel
    var onKeyCommand: ((NSEvent) -> Bool)?

    private var dragOrigin: CGPoint?
    private var movingID: UUID?
    private var didCheckpointMove = false
    private var textField: NSTextField?
    private var textOrigin: CGPoint = .zero
    private var editingAnnotation: Annotation?

    private let margin: CGFloat = 28
    private var base: CGImage?
    private var baseKey: String?
    private var sprite: CGImage?
    private var spriteKey: String?
    private var hoversAnnotation = false
    private var positionDrag: CGPoint?
    private var lastGesture = Date.distantPast
    private var settleWork: DispatchWorkItem?

    enum PositionTarget: Equatable {
        case image
        case sticker(UUID)
    }

    init(model: EditorModel) {
        self.model = model
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError()
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var viewScale: CGFloat {
        let size = model.scene.canvasSize
        guard size.width > 0, size.height > 0 else { return 1 }
        let available = CGSize(width: max(1, bounds.width - margin * 2), height: max(1, bounds.height - margin * 2))
        return min(available.width / size.width, available.height / size.height, 1 / model.pixelScale)
    }

    private var canvasOrigin: CGPoint {
        let size = model.scene.canvasSize
        let scale = viewScale
        return CGPoint(
            x: round((bounds.width - size.width * scale) / 2),
            y: round((bounds.height - size.height * scale) / 2)
        )
    }

    private func imagePoint(from event: NSEvent) -> CGPoint {
        imagePoint(fromView: convert(event.locationInWindow, from: nil))
    }

    private func canvasPoint(fromView point: CGPoint) -> CGPoint {
        let scale = viewScale
        let origin = canvasOrigin
        return CGPoint(x: (point.x - origin.x) / scale, y: (point.y - origin.y) / scale)
    }

    private func canvasPoint(from event: NSEvent) -> CGPoint {
        canvasPoint(fromView: convert(event.locationInWindow, from: nil))
    }

    private func imagePoint(fromView point: CGPoint) -> CGPoint {
        let scene = model.scene
        let rect = scene.imageRect
        let factor = scene.imageScale
        let canvas = canvasPoint(fromView: point)
        return CGPoint(x: (canvas.x - rect.minX) / factor, y: (canvas.y - rect.minY) / factor)
    }

    private func viewPoint(fromImage point: CGPoint) -> CGPoint {
        let scale = viewScale
        let origin = canvasOrigin
        let scene = model.scene
        let rect = scene.imageRect
        let factor = scene.imageScale
        return CGPoint(
            x: (point.x * factor + rect.minX) * scale + origin.x,
            y: (point.y * factor + rect.minY) * scale + origin.y
        )
    }

    private var annotationTolerance: CGFloat {
        6 / max(viewScale * model.scene.imageScale, 0.0001)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let scale = viewScale
        let origin = canvasOrigin
        let scene = model.scene
        let canvasRect = CGRect(origin: origin, size: CGSize(width: scene.canvasSize.width * scale, height: scene.canvasSize.height * scale))
        if scene.background.isNone {
            drawCheckerboard(in: canvasRect, ctx: ctx)
        }
        if let base = backdropImage(scene: scene, scale: scale) {
            Renderer.drawImage(base, in: canvasRect, ctx: ctx)
        }
        ctx.saveGState()
        ctx.clip(to: canvasRect)
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: scale, y: scale)
        ctx.interpolationQuality = .medium
        Renderer.drawStickers(scene, front: false, in: ctx, maxPixel: scene.stickerMaxPixel)
        drawScreenshot(scene: scene, scale: scale, ctx: ctx)
        Renderer.drawStickers(scene, front: true, in: ctx, maxPixel: scene.stickerMaxPixel)
        Renderer.drawAnnotations(
            scene,
            in: ctx,
            shadowScale: scale,
            overlay: SelectionOverlay(selectedID: textField == nil ? model.selectedID : nil, viewScale: scale)
        )
        ctx.restoreGState()
        if model.tool == .position {
            drawPositionSelection(scene: scene, scale: scale, origin: origin, ctx: ctx)
        }
    }

    private func backdropImage(scene: Scene, scale: CGFloat) -> CGImage? {
        guard !scene.background.isNone else { return nil }
        let backing = window?.backingScaleFactor ?? 2
        let key = "\(scale)|\(backing)|\(scene.background.id)|\(scene.canvasSize)"
        if key != baseKey {
            base = Renderer.renderBackdrop(scene, scale: scale * backing)
            baseKey = key
        }
        return base
    }

    private func drawScreenshot(scene: Scene, scale: CGFloat, ctx: CGContext) {
        let backing = window?.backingScaleFactor ?? 2
        let rect = scene.imageRect
        let margin = Renderer.shadowMargin(scene)
        let target = rect.insetBy(dx: -margin, dy: -margin)
        let key = "\(Int(rect.width.rounded()))x\(Int(rect.height.rounded()))|\(scene.cornerRadius)|\(scene.background.isNone)|\(scale * backing)"
        if key != spriteKey {
            let gesturing = Date().timeIntervalSince(lastGesture) < 0.18
            if sprite == nil || !gesturing {
                sprite = Renderer.screenshotSprite(scene, scale: scale * backing)
                spriteKey = sprite == nil ? nil : key
            }
        }
        guard let sprite else {
            Renderer.drawScreenshot(scene, in: ctx, shadowScale: scale)
            return
        }
        Renderer.drawImage(sprite, in: target, ctx: ctx)
    }

    private func drawPositionSelection(scene: Scene, scale: CGFloat, origin: CGPoint, ctx: CGContext) {
        var corners: [CGPoint] = []
        if let sticker = model.selectedSticker, let frame = stickerFrame(sticker, scene: scene) {
            let angle = CGFloat(sticker.rotation) * .pi / 180
            let half = CGSize(width: frame.size.width / 2, height: frame.size.height / 2)
            corners = [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { sx, sy in
                let x = CGFloat(sx) * half.width, y = CGFloat(sy) * half.height
                return CGPoint(
                    x: frame.center.x + x * cos(angle) - y * sin(angle),
                    y: frame.center.y + x * sin(angle) + y * cos(angle)
                )
            }
        } else if model.positionTargetsImage {
            let rect = scene.imageRect
            corners = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
        }
        guard corners.count == 4 else { return }
        let path = CGMutablePath()
        path.addLines(between: corners.map { CGPoint(x: origin.x + $0.x * scale, y: origin.y + $0.y * scale) })
        path.closeSubpath()
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.5).cgColor)
        ctx.setLineWidth(3)
        ctx.strokePath()
        ctx.addPath(path)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineDash(phase: 0, lengths: [5, 4])
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func stickerFrame(_ sticker: Sticker, scene: Scene) -> (center: CGPoint, size: CGSize)? {
        guard let image = StickerImages.image(sticker.file, maxPixel: scene.stickerMaxPixel) else { return nil }
        return scene.stickerFrame(sticker, aspect: CGFloat(image.width) / CGFloat(max(image.height, 1)))
    }

    private func stickerContains(_ sticker: Sticker, point: CGPoint, scene: Scene) -> Bool {
        guard let frame = stickerFrame(sticker, scene: scene) else { return false }
        let angle = -CGFloat(sticker.rotation) * .pi / 180
        let dx = point.x - frame.center.x, dy = point.y - frame.center.y
        let x = dx * cos(angle) - dy * sin(angle)
        let y = dx * sin(angle) + dy * cos(angle)
        return abs(x) <= frame.size.width / 2 && abs(y) <= frame.size.height / 2
    }

    private func positionTarget(at point: CGPoint) -> PositionTarget? {
        let scene = model.scene
        let stickers = scene.composition.stickers.filter { !$0.hidden }
        if let hit = stickers.filter(\.front).reversed().first(where: { stickerContains($0, point: point, scene: scene) }) {
            return .sticker(hit.id)
        }
        if scene.imageRect.contains(point) {
            return .image
        }
        if let hit = stickers.filter({ !$0.front }).reversed().first(where: { stickerContains($0, point: point, scene: scene) }) {
            return .sticker(hit.id)
        }
        return nil
    }

    private var currentPositionTarget: PositionTarget {
        if let id = model.selectedStickerID {
            return .sticker(id)
        }
        return .image
    }

    private func select(_ target: PositionTarget?) {
        switch target {
        case .image:
            model.selectedStickerID = nil
            model.positionTargetsImage = true
        case let .sticker(id):
            model.selectedStickerID = id
            model.positionTargetsImage = false
        case nil:
            model.selectedStickerID = nil
            model.positionTargetsImage = false
        }
    }

    private func beginGestureStep() {
        if Date().timeIntervalSince(lastGesture) > 0.45 {
            model.checkpoint()
        }
        lastGesture = Date()
        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.needsDisplay = true
            self?.model.objectWillChange.send()
        }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    private func scaleTarget(by factor: CGFloat) {
        guard factor.isFinite, factor > 0 else { return }
        beginGestureStep()
        switch currentPositionTarget {
        case .image:
            model.positionTargetsImage = true
            model.updatePlacement { $0.scale *= Double(factor) }
        case let .sticker(id):
            model.updateSticker(id) { $0.size *= Double(factor) }
        }
        needsDisplay = true
    }

    private func rotateTarget(by degrees: CGFloat) {
        guard case let .sticker(id) = currentPositionTarget else { return }
        beginGestureStep()
        model.updateSticker(id) { $0.rotation += Double(degrees) }
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        guard model.tool == .position else {
            super.scrollWheel(with: event)
            return
        }
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 6
        guard delta != 0 else { return }
        if event.modifierFlags.contains(.option) {
            rotateTarget(by: delta * 0.5)
        } else {
            scaleTarget(by: exp(delta * 0.006))
        }
    }

    override func magnify(with event: NSEvent) {
        guard model.tool == .position else {
            super.magnify(with: event)
            return
        }
        scaleTarget(by: 1 + event.magnification)
    }

    override func rotate(with event: NSEvent) {
        guard model.tool == .position else {
            super.rotate(with: event)
            return
        }
        rotateTarget(by: -CGFloat(event.rotation))
    }

    private func drawCheckerboard(in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.setFillColor(Theme.nsCheckerLight.resolved(for: effectiveAppearance))
        ctx.fill(rect)
        ctx.setFillColor(Theme.nsCheckerDark.resolved(for: effectiveAppearance))
        let size: CGFloat = 10
        var y = rect.minY
        var row = 0
        while y < rect.maxY {
            var x = rect.minX + (row % 2 == 0 ? 0 : size)
            while x < rect.maxX {
                ctx.fill(CGRect(x: x, y: y, width: size, height: size))
                x += size * 2
            }
            y += size
            row += 1
        }
        ctx.restoreGState()
    }

    private var currentCursor: NSCursor {
        switch model.tool {
        case .select: return movingID != nil ? .closedHand : (hoversAnnotation ? .openHand : .arrow)
        case .position: return positionDrag != nil ? .closedHand : (hoversAnnotation ? .openHand : .arrow)
        case .text: return .iBeam
        default: return .crosshair
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: currentCursor)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        guard model.tool == .select || model.tool == .position, textField == nil else { return }
        updateHover(with: event)
    }

    private func updateHover(with event: NSEvent) {
        let hovers = model.tool == .position
            ? positionTarget(at: canvasPoint(from: event)) != nil
            : model.topAnnotation(at: imagePoint(from: event), tolerance: annotationTolerance) != nil
        guard hovers != hoversAnnotation else { return }
        hoversAnnotation = hovers
        refreshCursor()
    }

    private func refreshCursor() {
        window?.invalidateCursorRects(for: self)
        currentCursor.set()
    }

    override func mouseDown(with event: NSEvent) {
        if textField != nil {
            commitText()
            return
        }
        window?.makeFirstResponder(self)
        let point = imagePoint(from: event)
        let tolerance = annotationTolerance

        switch model.tool {
        case .position:
            let location = canvasPoint(from: event)
            let target = positionTarget(at: location)
            select(target)
            if event.clickCount == 2 {
                switch target {
                case .image: model.resetPlacement()
                case .sticker: model.editSticker { $0.rotation = 0 }
                case nil: break
                }
                needsDisplay = true
                return
            }
            if target != nil {
                positionDrag = location
                didCheckpointMove = false
                hoversAnnotation = true
                refreshCursor()
            }
        case .select:
            if let hit = model.topAnnotation(at: point, tolerance: tolerance) {
                model.selectedID = hit.id
                if event.clickCount == 2, hit.kind == .text {
                    beginEditing(hit)
                    return
                }
                movingID = hit.id
                dragOrigin = point
                didCheckpointMove = false
                hoversAnnotation = true
                refreshCursor()
            } else {
                model.selectedID = nil
            }
        case .text:
            if let hit = model.topAnnotation(at: point, tolerance: tolerance), hit.kind == .text {
                beginEditing(hit)
            } else {
                beginText(at: point)
            }
        case .step:
            if let hit = model.topAnnotation(at: point, tolerance: tolerance), hit.kind == .step {
                model.selectedID = hit.id
                movingID = hit.id
                dragOrigin = point
                didCheckpointMove = false
                break
            }
            let next = model.annotations.filter { $0.kind == .step }.compactMap { Int($0.text) }.max() ?? 0
            var step = Annotation(kind: .step, start: point, end: point, color: model.currentColor, lineWidth: model.currentLineWidth)
            step.text = String(next + 1)
            step.fontSize = model.currentFontSize
            model.add(step)
            model.selectedID = step.id
            model.noteFocusRequests += 1
        default:
            guard let kind = model.tool.annotationKind else { return }
            model.selectedID = nil
            model.draft = Annotation(
                kind: kind,
                start: point,
                end: point,
                points: [point],
                color: model.currentColor,
                lineWidth: model.currentLineWidth
            )
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        if let start = positionDrag {
            let location = canvasPoint(from: event)
            let canvas = model.scene.canvasSize
            let dx = Double((location.x - start.x) / max(canvas.width, 1))
            let dy = Double((location.y - start.y) / max(canvas.height, 1))
            guard dx != 0 || dy != 0 else { return }
            if !didCheckpointMove {
                model.checkpoint()
                didCheckpointMove = true
            }
            if let id = model.selectedStickerID {
                model.updateSticker(id) { $0.x += dx; $0.y += dy }
            } else {
                model.updatePlacement { $0.x += dx; $0.y += dy }
            }
            positionDrag = location
            needsDisplay = true
            return
        }
        let point = imagePoint(from: event)
        if let movingID, let origin = dragOrigin, let current = model.annotations.first(where: { $0.id == movingID }) {
            let dx = point.x - origin.x
            let dy = point.y - origin.y
            guard dx != 0 || dy != 0 else { return }
            if !didCheckpointMove {
                model.checkpoint()
                didCheckpointMove = true
            }
            model.replace(current.translated(dx: dx, dy: dy))
            dragOrigin = point
            needsDisplay = true
            return
        }
        guard var draft = model.draft else { return }
        switch draft.kind {
        case .pen, .highlighter:
            if let last = draft.points.last, hypot(point.x - last.x, point.y - last.y) < 1.5 * model.pixelScale {
                return
            }
            draft.points.append(point)
            draft.end = point
        default:
            draft.end = event.modifierFlags.contains(.shift) ? constrained(from: draft.start, to: point, kind: draft.kind) : point
        }
        model.draft = draft
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let wasMoving = movingID != nil || positionDrag != nil
        if positionDrag != nil, didCheckpointMove {
            model.objectWillChange.send()
        }
        positionDrag = nil
        movingID = nil
        dragOrigin = nil
        if wasMoving {
            refreshCursor()
        }
        if let draft = model.draft {
            model.draft = nil
            if draft.isMeaningful {
                model.add(draft)
            }
        }
        needsDisplay = true
    }

    private func constrained(from start: CGPoint, to point: CGPoint, kind: AnnotationKind) -> CGPoint {
        let dx = point.x - start.x
        let dy = point.y - start.y
        switch kind {
        case .arrow:
            let angle = atan2(dy, dx)
            let step = CGFloat.pi / 4
            let snapped = (angle / step).rounded() * step
            let length = hypot(dx, dy)
            return CGPoint(x: start.x + cos(snapped) * length, y: start.y + sin(snapped) * length)
        default:
            let side = max(abs(dx), abs(dy))
            return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
        }
    }

    override func keyDown(with event: NSEvent) {
        if onKeyCommand?(event) == true {
            return
        }
        super.keyDown(with: event)
    }

    private func beginText(at point: CGPoint) {
        editingAnnotation = nil
        presentTextField(origin: point, text: "", color: model.currentColor, fontSize: model.currentFontSize)
    }

    private func beginEditing(_ annotation: Annotation) {
        editingAnnotation = annotation
        model.checkpoint()
        model.annotations.removeAll { $0.id == annotation.id }
        presentTextField(origin: annotation.start, text: annotation.text, color: annotation.color, fontSize: annotation.fontSize)
    }

    private func presentTextField(origin: CGPoint, text: String, color: NSColor, fontSize: CGFloat) {
        textOrigin = origin
        let scale = viewScale
        let field = NSTextField(string: text)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = color
        field.font = NSFont.systemFont(ofSize: fontSize * scale * model.scene.imageScale, weight: .bold)
        field.placeholderString = L10n.tr("annotation.text.placeholder")
        field.delegate = self
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        let location = viewPoint(fromImage: origin)
        let height = ceil(fontSize * scale * model.scene.imageScale * 1.3)
        field.frame = NSRect(x: location.x - 2, y: location.y, width: max(160, field.intrinsicContentSize.width + 20), height: height)
        addSubview(field)
        textField = field
        window?.makeFirstResponder(field)
        needsDisplay = true
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = textField else { return }
        let width = max(160, field.intrinsicContentSize.width + 20)
        field.setFrameSize(NSSize(width: width, height: field.frame.height))
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        commitText()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelText()
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitText()
            return true
        }
        return false
    }

    var isEditingText: Bool { textField != nil }

    func commitText() {
        guard let field = textField else { return }
        textField = nil
        let text = field.stringValue
        field.delegate = nil
        field.removeFromSuperview()
        let color = field.textColor ?? model.currentColor
        let fontSize = editingAnnotation?.fontSize ?? model.currentFontSize
        var annotation = editingAnnotation ?? Annotation(
            kind: .text,
            start: textOrigin,
            end: textOrigin,
            color: color,
            lineWidth: model.currentLineWidth
        )
        annotation.text = text
        annotation.fontSize = fontSize
        annotation.start = textOrigin
        annotation.end = textOrigin
        if annotation.isMeaningful {
            if editingAnnotation != nil {
                model.annotations.append(annotation)
            } else {
                model.add(annotation)
            }
            model.selectedID = annotation.id
        } else if editingAnnotation == nil {
            model.selectedID = nil
        }
        editingAnnotation = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func cancelText() {
        guard let field = textField else { return }
        textField = nil
        field.delegate = nil
        field.removeFromSuperview()
        if let original = editingAnnotation {
            model.annotations.append(original)
        }
        editingAnnotation = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
    }
}

struct CanvasRepresentable: NSViewRepresentable {
    @ObservedObject var model: EditorModel
    let onKeyCommand: (NSEvent) -> Bool
    let onCreated: (CanvasView) -> Void

    func makeNSView(context: Context) -> CanvasView {
        let view = CanvasView(model: model)
        view.onKeyCommand = onKeyCommand
        onCreated(view)
        return view
    }

    func updateNSView(_ nsView: CanvasView, context: Context) {
        nsView.needsDisplay = true
        nsView.window?.invalidateCursorRects(for: nsView)
    }
}
