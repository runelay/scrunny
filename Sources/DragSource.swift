import AppKit
import SwiftUI

final class DragSourceView: NSView, NSDraggingSource {
    var model: EditorModel?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let model, let url = model.writeDragFile() else { return }
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let preview = NSImage(contentsOf: url) ?? NSImage()
        let maxSide: CGFloat = 160
        let ratio = preview.size.width > 0 ? min(maxSide / preview.size.width, maxSide / preview.size.height, 1) : 1
        let size = NSSize(width: preview.size.width * ratio, height: preview.size.height * ratio)
        let location = convert(event.locationInWindow, from: nil)
        let frame = NSRect(x: location.x - size.width / 2, y: location.y - size.height / 2, width: size.width, height: size.height)
        item.setDraggingFrame(frame, contents: preview)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseDown(with event: NSEvent) {}

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }
}

struct DragSourceRepresentable: NSViewRepresentable {
    let model: EditorModel

    func makeNSView(context: Context) -> DragSourceView {
        let view = DragSourceView()
        view.model = model
        return view
    }

    func updateNSView(_ nsView: DragSourceView, context: Context) {
        nsView.model = model
    }
}
