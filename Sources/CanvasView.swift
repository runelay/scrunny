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
    private var hoversAnnotation = false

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

    private func imagePoint(fromView point: CGPoint) -> CGPoint {
        let scale = viewScale
        let origin = canvasOrigin
        let padding = model.scene.padding
        return CGPoint(
            x: (point.x - origin.x) / scale - padding,
            y: (point.y - origin.y) / scale - padding
        )
    }

    private func viewPoint(fromImage point: CGPoint) -> CGPoint {
        let scale = viewScale
        let origin = canvasOrigin
        let padding = model.scene.padding
        return CGPoint(
            x: (point.x + padding) * scale + origin.x,
            y: (point.y + padding) * scale + origin.y
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let scale = viewScale
        let origin = canvasOrigin
        let scene = model.scene
        if scene.background.isNone {
            drawCheckerboard(in: CGRect(origin: origin, size: CGSize(width: scene.canvasSize.width * scale, height: scene.canvasSize.height * scale)), ctx: ctx)
        }
        if let base = baseImage(scene: scene, scale: scale) {
            let size = CGSize(width: scene.canvasSize.width * scale, height: scene.canvasSize.height * scale)
            Renderer.drawImage(base, in: CGRect(origin: origin, size: size), ctx: ctx)
        }
        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: scale, y: scale)
        ctx.interpolationQuality = .medium
        Renderer.drawAnnotations(
            scene,
            in: ctx,
            shadowScale: scale,
            overlay: SelectionOverlay(selectedID: textField == nil ? model.selectedID : nil, viewScale: scale)
        )
        ctx.restoreGState()
    }

    private func baseImage(scene: Scene, scale: CGFloat) -> CGImage? {
        let backing = window?.backingScaleFactor ?? 2
        let key = "\(scale)|\(backing)|\(scene.background.id)|\(scene.paddingPoints)|\(scene.cornerRadiusPoints)"
        if key != baseKey {
            base = Renderer.renderImage(scene, scale: scale * backing, baseOnly: true)
            baseKey = key
        }
        return base
    }

    private func drawCheckerboard(in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.setFillColor(NSColor(white: 0.16, alpha: 1).cgColor)
        ctx.fill(rect)
        ctx.setFillColor(NSColor(white: 0.2, alpha: 1).cgColor)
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
        guard model.tool == .select, textField == nil else { return }
        updateHover(with: event)
    }

    private func updateHover(with event: NSEvent) {
        let hovers = model.topAnnotation(at: imagePoint(from: event), tolerance: 6 / viewScale) != nil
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
        let tolerance = 6 / viewScale

        switch model.tool {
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
        let wasMoving = movingID != nil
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
        field.font = NSFont.systemFont(ofSize: fontSize * scale, weight: .bold)
        field.placeholderString = "Digite aqui"
        field.delegate = self
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        let location = viewPoint(fromImage: origin)
        let height = ceil(fontSize * scale * 1.3)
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
