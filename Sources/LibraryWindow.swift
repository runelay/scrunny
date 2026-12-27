import AppKit
import SwiftUI

final class LibraryWindow: NSWindow, NSDraggingDestination {
    private let library: Library
    private weak var grid: NSView?
    private var lightObservers: [NSObjectProtocol] = []

    init(library: Library, onRepair: @escaping (SetupStep) -> Void) {
        self.library = library
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = "Scrunny"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isRestorable = false
        backgroundColor = Theme.nsWindow
        minSize = NSSize(width: 900, height: 520)
        host(LibraryView(
            library: library,
            onGridCreated: { [weak self] view in
                self?.grid = view
                DispatchQueue.main.async { self?.focusGrid() }
            },
            onRepair: onRepair
        ))
        registerForDraggedTypes([.fileURL])
        setContentSize(NSSize(width: 1080, height: 700))
        center()
        if !Inspector.isActive {
            setFrameAutosaveName("LibraryWindow")
        }
    }

    func prepareForDisplay() {
        keepInsideVisibleFrame()
        if lightObservers.isEmpty {
            lightObservers = keepTrafficLightsCentered(inBarOfHeight: 46, leading: 18)
        }
    }

    override func close() {
        lightObservers.forEach(NotificationCenter.default.removeObserver)
        lightObservers = []
        super.close()
    }

    @objc func moldFind(_ sender: Any?) {
        if !hasDialog {
            library.searchFocusRequests += 1
        }
    }

    func present() {
        prepareForDisplay()
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func focusGrid() {
        if let grid {
            makeFirstResponder(grid)
        }
    }

    private var isEditingText: Bool { firstResponder is NSTextView }
    private var hasDialog: Bool { library.dialog != nil }

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown else { return super.sendEvent(event) }
        if let dialog = library.dialog {
            if event.keyCode == 53 {
                library.dismissDialog()
                focusGrid()
                return
            }
            if event.keyCode == 36 || event.keyCode == 76, case .organize(let plan) = dialog {
                library.dismissDialog()
                library.organize(plan)
                focusGrid()
                return
            }
            if event.keyCode == 36 || event.keyCode == 76, case .confirmTrash(_, let items) = dialog {
                library.dismissDialog()
                library.trash(items)
                focusGrid()
                return
            }
            if dialog.acceptsTyping, isEditingText {
                return super.sendEvent(event)
            }
            return
        }
        if event.keyCode == 53 {
            if let editor = firstResponder as? NSTextView, editor.hasMarkedText() {
                return super.sendEvent(event)
            }
            if !library.query.isEmpty, isEditingText || library.selection.isEmpty {
                library.query = ""
                return
            }
            if isEditingText {
                focusGrid()
                return
            }
        }
        super.sendEvent(event)
    }

    @objc func moldCopy(_ sender: Any?) {
        if let editor = firstResponder as? NSTextView {
            editor.copy(sender)
        } else if !hasDialog {
            library.copy(library.selectedItems)
        }
    }

    @objc func paste(_ sender: Any?) {
        if !hasDialog {
            library.importMedia(from: .general)
        }
    }

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let accepts = !hasDialog && library.draggingIDs.isEmpty && !Library.importableFiles(in: sender.draggingPasteboard).isEmpty
        return accepts ? .copy : []
    }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard !hasDialog, library.draggingIDs.isEmpty else { return false }
        library.importMedia(from: sender.draggingPasteboard)
        return true
    }

    @objc func moldSave(_ sender: Any?) {
        if !hasDialog {
            library.saveToDesktop(library.selectedItems)
        }
    }

    @objc func moldUndo(_ sender: Any?) {
        if let editor = firstResponder as? NSTextView {
            editor.undoManager?.undo()
        } else if !hasDialog {
            library.undoLast()
        }
    }

    @objc func moldRedo(_ sender: Any?) {
        (firstResponder as? NSTextView)?.undoManager?.redo()
    }
}
