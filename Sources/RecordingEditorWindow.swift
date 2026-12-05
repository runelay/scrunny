import AppKit
import SwiftUI

@MainActor
final class RecordingEditorWindow: NSWindow, NSWindowDelegate {
    static let topBarHeight: CGFloat = 52

    private static var windows: [RecordingEditorWindow] = []

    let model: RecordingEditorModel
    private var keyMonitor: Any?
    private var lightObservers: [NSObjectProtocol] = []

    static func show(capture: URL) {
        guard License.shared.isPro else {
            License.shared.presentUpgrade()
            return
        }
        if let existing = windows.first(where: { $0.model.captureURL.path == capture.path }) {
            existing.present()
            return
        }
        let window = RecordingEditorWindow(capture: capture)
        windows.append(window)
        Presence.shared.track(window)
        window.present()
    }

    static func close(capturesAt paths: Set<String>) {
        windows.filter { paths.contains($0.model.captureURL.path) }.forEach { $0.close() }
    }

    static func relocate(_ relocations: [Relocation]) {
        for window in windows {
            let path = window.model.captureURL.path
            for relocation in relocations {
                if path == relocation.origin.path {
                    window.model.captureURL = relocation.destination
                } else if path.hasPrefix(relocation.origin.path + "/") {
                    let rest = String(path.dropFirst(relocation.origin.path.count + 1))
                    window.model.captureURL = relocation.destination.appendingPathComponent(rest, isDirectory: true)
                }
            }
            window.title = window.model.name
        }
    }

    static func confirmTrash(for model: RecordingEditorModel) {
        windows.first { $0.model === model }?.confirmTrash()
    }

    static func trash(for model: RecordingEditorModel) {
        windows.first { $0.model === model }?.trashRecording()
    }

    static func close(for model: RecordingEditorModel) {
        windows.first { $0.model === model }?.close()
    }

    static func persistAll() {
        windows.forEach { $0.model.save() }
    }

    private init(capture: URL) {
        model = RecordingEditorModel(capture: capture)
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 1240, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = model.name
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isRestorable = false
        backgroundColor = Theme.nsWindow
        minSize = NSSize(width: 980, height: 640)
        collectionBehavior = [.moveToActiveSpace, .fullScreenPrimary]
        delegate = self
        host(RecordingEditorView(model: model))
        let visible = NSWindow.visibleFrameUnderMouse
        center(size: NSSize(width: min(1360, visible.width * 0.9), height: min(900, visible.height * 0.92)), in: visible)
        lightObservers = keepTrafficLightsCentered(inBarOfHeight: Self.topBarHeight, leading: 18)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return handled ? nil : event
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    func present() {
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    func confirmTrash() {
        guard attachedSheet == nil else { return }
        model.pause()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.tr("video.trash.title")
        alert.informativeText = L10n.tr("video.trash.detail", model.name)
        let confirm = alert.addButton(withTitle: L10n.tr("dialog.trash.confirm"))
        confirm.hasDestructiveAction = true
        alert.addButton(withTitle: L10n.tr("common.cancel"))
        alert.beginSheetModal(for: self) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            MainActor.assumeIsolated { self?.trashRecording() }
        }
    }

    private func trashRecording() {
        model.pause()
        model.cancelExport()
        let library = Library.shared
        let url = model.captureURL
        let item = library.items.first { $0.id == url.path }
            ?? CaptureItem(url: url, folder: nil, createdAt: Date(), bytes: 0, revision: 0, isVideo: true)
        library.trash([item])
        if isVisible {
            close()
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        if event.type == .flagsChanged {
            let split = event.modifierFlags.intersection([.command, .option, .control, .shift]) == .option && isKeyWindow
            if model.splitMode != split {
                model.splitMode = split
            }
            return false
        }
        guard event.window === self, attachedSheet == nil, !(firstResponder is NSTextView) else { return false }
        if model.showsCloseDialog {
            if event.keyCode == 53 {
                withAnimation(Theme.spring) { model.showsCloseDialog = false }
            }
            return true
        }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "b" {
            guard model.phase == .ready else { return true }
            model.splitAtPlayhead()
            return true
        }
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "e" {
            guard model.phase == .ready else { return true }
            model.pause()
            model.showsExport = true
            return true
        }
        if flags == .command, event.keyCode == 51 {
            confirmTrash()
            return true
        }
        switch event.keyCode {
        case 49 where flags.isEmpty:
            model.togglePlay()
            return true
        case 51 where flags.isEmpty, 117 where flags.isEmpty:
            model.deleteSelection()
            return true
        case 123 where flags.isEmpty || flags == .shift:
            model.step(frames: flags == .shift ? -60 : -1)
            return true
        case 124 where flags.isEmpty || flags == .shift:
            model.step(frames: flags == .shift ? 60 : 1)
            return true
        case 53 where flags.isEmpty:
            if model.selection != nil {
                model.selection = nil
            } else if !model.showsExport {
                model.pause()
                withAnimation(Theme.spring) { model.showsCloseDialog = true }
            }
            return true
        default:
            return false
        }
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

    func windowDidResignKey(_ notification: Notification) {
        if model.splitMode {
            model.splitMode = false
        }
    }

    func windowWillClose(_ notification: Notification) {
        model.close()
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
        lightObservers.forEach(NotificationCenter.default.removeObserver)
        lightObservers = []
        Presence.shared.untrack(self)
        Self.windows.removeAll { $0 === self }
    }
}

#if DEMO
extension RecordingEditorWindow {
    static func demo(capture: URL) -> RecordingEditorWindow {
        let window = RecordingEditorWindow(capture: capture)
        windows.append(window)
        return window
    }
}
#endif
