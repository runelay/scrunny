import AppKit
import SwiftUI

final class EditorWindow: NSWindow {
    static let topBarHeight: CGFloat = 52

    let model: EditorModel
    private weak var canvas: CanvasView?
    var previousApp: NSRunningApplication?
    private var lightObservers: [NSObjectProtocol] = []

    init(model: EditorModel) {
        self.model = model
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = "Scrunny"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        backgroundColor = Theme.nsWindow
        isRestorable = false
        minSize = NSSize(width: 980, height: 520)
        collectionBehavior = [.moveToActiveSpace, .fullScreenPrimary]

        let root = EditorView(
            model: model,
            onCopy: { [weak self] in self?.copyAndClose() },
            onCopyForAgent: { [weak self] in self?.copyForAgentAndClose() },
            onSave: { [weak self] in self?.save() },
            onSlices: { [weak self] in self?.saveSlices() },
            onKeyCommand: { [weak self] event in self?.handleKey(event) ?? false },
            onCanvasCreated: { [weak self] view in
                self?.canvas = view
                DispatchQueue.main.async { self?.makeFirstResponder(view) }
            }
        )
        host(root)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    func prepareForDisplay() {
        sizeToFitImage()
        contentView?.layoutSubtreeIfNeeded()
        if lightObservers.isEmpty {
            lightObservers = keepTrafficLightsCentered(inBarOfHeight: Self.topBarHeight, leading: 18)
        }
    }

    func present() {
        prepareForDisplay()
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        if let canvas {
            makeFirstResponder(canvas)
        }
    }

    private func sizeToFitImage() {
        let visible = NSWindow.visibleFrameUnderMouse
        let scene = model.scene
        let pointWidth = scene.canvasSize.width / model.pixelScale
        let pointHeight = scene.canvasSize.height / model.pixelScale
        let chromeWidth: CGFloat = 20 + 56
        let chromeHeight: CGFloat = Self.topBarHeight + 56 + 56
        let width = min(max(pointWidth + chromeWidth, minSize.width), visible.width * 0.9)
        let height = min(max(pointHeight + chromeHeight, minSize.height), visible.height * 0.9)
        center(size: NSSize(width: width, height: height), in: visible)
    }

    override func close() {
        lightObservers.forEach(NotificationCenter.default.removeObserver)
        lightObservers = []
        super.close()
    }

    private var isEditingText: Bool {
        firstResponder is NSTextView
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard !isEditingText else { return false }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch event.keyCode {
        case 51, 117:
            model.deleteSelected()
            return true
        case 53:
            close()
            return true
        default:
            break
        }
        guard flags.isEmpty || flags == .shift, let characters = event.charactersIgnoringModifiers?.lowercased() else {
            return false
        }
        if let tool = Tool.allCases.first(where: { $0.shortcut == characters }) {
            model.selectTool(tool)
            return true
        }
        if let color = PaletteColor.allCases.first(where: { $0.shortcut == characters }) {
            model.selectColor(color)
            return true
        }
        if characters == "[" || characters == "]" {
            if let size = StrokeSize(rawValue: model.strokeSize.rawValue + (characters == "]" ? 1 : -1)) {
                model.selectStrokeSize(size)
            }
            return true
        }
        return false
    }

    override func keyDown(with event: NSEvent) {
        if handleKey(event) {
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if let canvas, canvas.isEditingText {
            canvas.cancelText()
            return
        }
        close()
    }

    @objc func moldCopy(_ sender: Any?) {
        if let editor = firstResponder as? NSTextView, editor.selectedRange().length > 0 {
            editor.copy(sender)
            return
        }
        copyAndClose()
    }

    @objc func moldCopyForAgent(_ sender: Any?) {
        copyForAgentAndClose()
    }

    @objc func moldSave(_ sender: Any?) {
        save()
    }

    @objc func moldUndo(_ sender: Any?) {
        if let editor = firstResponder as? NSTextView {
            editor.undoManager?.undo()
            return
        }
        model.undo()
    }

    @objc func moldRedo(_ sender: Any?) {
        if let editor = firstResponder as? NSTextView {
            editor.undoManager?.redo()
            return
        }
        model.redo()
    }

    private func finishTextEditing() {
        canvas?.commitText()
    }

    func persist() {
        finishTextEditing()
        guard let url = model.captureURL, let metadata = model.pendingMetadata() else { return }
        Library.shared.save(metadata, at: url)
    }

    func copyAndClose() {
        persist()
        if model.copyToPasteboard() {
            close()
        } else {
            model.showToast(L10n.tr("editor.toast.copy_failed"))
        }
    }

    func copyForAgentAndClose() {
        persist()
        if model.copyForAgent() {
            close()
        } else {
            model.showToast(L10n.tr("editor.toast.copy_failed"))
        }
    }

    func saveSlices() {
        persist()
        if let export = model.exportSlices() {
            NSWorkspace.shared.activateFileViewerSelecting(export.files)
            model.showToast(L10n.tr("editor.toast.slices_saved", export.files.count, export.folder.lastPathComponent))
        } else {
            model.showToast(L10n.tr("editor.toast.slices_failed"))
        }
    }

    func save() {
        persist()
        if let url = model.saveToDesktop() {
            model.showToast(L10n.tr("editor.toast.saved", url.lastPathComponent))
        } else {
            model.showToast(L10n.tr("editor.toast.save_failed"))
        }
    }
}
