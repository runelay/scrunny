import AppKit
import ScreenCaptureKit

enum RecordingMode: String, CaseIterable, Identifiable {
    case area, window, display

    var id: String { rawValue }
    var title: String { L10n.tr("recording.mode.\(rawValue)") }

    var symbol: String {
        switch self {
        case .area: return "rectangle.dashed"
        case .window: return "macwindow"
        case .display: return "menubar.dock.rectangle"
        }
    }
}

struct RecordingPick {
    let mode: RecordingMode
    let screen: NSScreen
    let rect: NSRect
    let windowID: CGWindowID?
    let source: CaptureSource?

    var target: RecordingTarget? {
        guard let display = screen.displayID else { return nil }
        switch mode {
        case .area: return .area(display, screen.displayRect(fromGlobal: rect))
        case .window: return windowID.map { .window($0) }
        case .display: return .display(display)
        }
    }

    static func display(_ screen: NSScreen) -> RecordingPick {
        RecordingPick(mode: .display, screen: screen, rect: screen.frame, windowID: nil, source: nil)
    }
}

struct WindowCandidate {
    let id: CGWindowID
    let rect: NSRect
    let source: CaptureSource
}

final class SelectionPanel: NSPanel {
    var onKey: ((UInt16) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if onKey?(event.keyCode) != true {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        _ = onKey?(53)
    }
}

@MainActor
final class SelectionView: NSView {
    weak var selection: RecordingSelection?
    let screen: NSScreen
    var picked: NSRect? { didSet { needsDisplay = true } }
    var hovered: NSRect? { didSet { if hovered != oldValue { needsDisplay = true } } }
    var hoveredApp: (icon: NSImage?, name: String?)? { didSet { needsDisplay = true } }
    var showsHint = true { didSet { needsDisplay = true } }
    private var dragStart: NSPoint?
    private var dragRect: NSRect?

    init(screen: NSScreen) {
        self.screen = screen
        super.init(frame: NSRect(origin: .zero, size: screen.frame.size))
    }

    required init?(coder: NSCoder) {
        fatalError()
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.crosshair.set()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    private func global(_ point: NSPoint) -> NSPoint {
        NSPoint(x: point.x + screen.frame.minX, y: point.y + screen.frame.minY)
    }

    private func local(_ rect: NSRect) -> NSRect {
        rect.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
    }

    override func mouseMoved(with event: NSEvent) {
        NSCursor.crosshair.set()
        guard dragStart == nil else { return }
        selection?.hover(at: global(convert(event.locationInWindow, from: nil)))
    }

    override func mouseDown(with event: NSEvent) {
        dragStart = convert(event.locationInWindow, from: nil)
        dragRect = nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart, selection?.mode == .area else { return }
        var point = convert(event.locationInWindow, from: nil)
        point.x = min(max(point.x, bounds.minX), bounds.maxX)
        point.y = min(max(point.y, bounds.minY), bounds.maxY)
        guard dragRect != nil || hypot(point.x - dragStart.x, point.y - dragStart.y) > 4 else { return }
        if dragRect == nil {
            selection?.beginDrag()
        }
        hovered = nil
        dragRect = NSRect(x: min(point.x, dragStart.x), y: min(point.y, dragStart.y), width: abs(point.x - dragStart.x), height: abs(point.y - dragStart.y)).integral
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let rect = dragRect
        dragStart = nil
        dragRect = nil
        if let rect, rect.width >= 16, rect.height >= 16 {
            selection?.pickArea(global: rect.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY), on: screen)
        } else {
            selection?.pickHovered(at: global(convert(event.locationInWindow, from: nil)), on: screen)
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let hole = dragRect ?? picked.map(local)
        let path = NSBezierPath(rect: bounds)
        if let hole {
            path.append(NSBezierPath(rect: hole))
            path.windingRule = .evenOdd
        }
        NSColor(white: 0, alpha: 0.38).setFill()
        path.fill()
        if let hole {
            NSColor.white.setStroke()
            let border = NSBezierPath(rect: hole.insetBy(dx: -0.5, dy: -0.5))
            border.lineWidth = 1
            border.stroke()
            drawLabel("\(Int(hole.width)) × \(Int(hole.height))", below: hole)
        } else if let hovered {
            let rect = local(hovered)
            NSColor.systemBlue.withAlphaComponent(0.22).setFill()
            rect.fill()
            NSColor.systemBlue.setStroke()
            let border = NSBezierPath(rect: rect.insetBy(dx: 1, dy: 1))
            border.lineWidth = 2
            border.stroke()
            drawApp(in: rect)
        }
        if showsHint, hole == nil, hovered == nil || hoveredApp == nil {
            drawLabel(selection?.mode == .window ? L10n.tr("recording.selection.hint.window") : L10n.tr("recording.selection.hint"), center: NSPoint(x: bounds.midX, y: bounds.midY))
        }
    }

    private func drawApp(in rect: NSRect) {
        guard let app = hoveredApp, rect.width >= 120, rect.height >= 96 else { return }
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.55)
        shadow.shadowBlurRadius = 8
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        let showsText = rect.height >= 190
        let name = showsText ? app.name : nil
        let nameAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 22, weight: .semibold), .foregroundColor: NSColor.white, .shadow: shadow]
        let sizeAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.9), .shadow: shadow]
        let nameSize = name.map { ($0 as NSString).size(withAttributes: nameAttributes) } ?? .zero
        let detail = showsText ? "\(Int(rect.width)) × \(Int(rect.height))" : nil
        let detailSize = detail.map { ($0 as NSString).size(withAttributes: sizeAttributes) } ?? .zero
        let side: CGFloat = app.icon == nil ? 0 : 72
        let total = side + (name == nil ? 0 : nameSize.height + 10) + (detail == nil ? 0 : detailSize.height + 4)
        var top = rect.midY + total / 2
        if let icon = app.icon {
            NSGraphicsContext.saveGraphicsState()
            shadow.set()
            icon.draw(in: NSRect(x: rect.midX - side / 2, y: top - side, width: side, height: side))
            NSGraphicsContext.restoreGraphicsState()
            top -= side + 10
        }
        if let name {
            (name as NSString).draw(at: NSPoint(x: rect.midX - nameSize.width / 2, y: top - nameSize.height), withAttributes: nameAttributes)
            top -= nameSize.height + 4
        }
        if let detail {
            (detail as NSString).draw(at: NSPoint(x: rect.midX - detailSize.width / 2, y: top - detailSize.height), withAttributes: sizeAttributes)
        }
    }

    private func drawLabel(_ text: String, below rect: NSRect) {
        let size = labelSize(text)
        var center = NSPoint(x: rect.midX, y: rect.minY - size.height / 2 - 8)
        if center.y - size.height / 2 < bounds.minY + 4 {
            center.y = rect.maxY + size.height / 2 + 8
        }
        if center.y + size.height / 2 > bounds.maxY - 4 {
            center.y = rect.minY + size.height / 2 + 8
        }
        drawLabel(text, center: center)
    }

    private var labelAttributes: [NSAttributedString.Key: Any] {
        [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white]
    }

    private func labelSize(_ text: String) -> NSSize {
        let size = (text as NSString).size(withAttributes: labelAttributes)
        return NSSize(width: ceil(size.width) + 20, height: ceil(size.height) + 10)
    }

    private func drawLabel(_ text: String, center: NSPoint) {
        let size = labelSize(text)
        let frame = NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        NSColor(white: 0.08, alpha: 0.85).setFill()
        NSBezierPath(roundedRect: frame, xRadius: Radius.md, yRadius: Radius.md).fill()
        (text as NSString).draw(at: NSPoint(x: frame.minX + 10, y: frame.minY + 5), withAttributes: labelAttributes)
    }
}

@MainActor
final class RecordingSelection {
    private var panels: [SelectionPanel] = []
    private var views: [SelectionView] = []
    private var windows: [WindowCandidate] = []
    private var icons: [String: NSImage] = [:]
    var onPick: ((RecordingPick) -> Void)?
    var onDragStart: (() -> Void)?
    var onCancel: (() -> Void)?
    var onReturn: (() -> Void)?
    var mode: RecordingMode = .area

    static func candidates() async -> [WindowCandidate] {
        let own = ProcessInfo.processInfo.processIdentifier
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return [] }
        let capturable = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        let primary = NSScreen.screens.first?.frame.maxY ?? 0
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.compactMap { info in
            guard
                info[kCGWindowLayer] as? Int == 0,
                let number = info[kCGWindowNumber] as? CGWindowID,
                let window = capturable[number],
                let pid = info[kCGWindowOwnerPID] as? pid_t, pid != own,
                window.frame.width >= 40, window.frame.height >= 40
            else { return nil }
            let frame = window.frame
            let app = window.owningApplication
            let source = CaptureSource(
                appBundleID: app?.bundleIdentifier, appName: app?.applicationName,
                windowBundleID: app?.bundleIdentifier, windowAppName: app?.applicationName, windowTitle: window.title
            )
            return WindowCandidate(id: number, rect: NSRect(x: frame.minX, y: primary - frame.maxY, width: frame.width, height: frame.height), source: source)
        }
    }

    var isActive: Bool { !panels.isEmpty }

    func begin(windows: [WindowCandidate]) {
        close()
        self.windows = windows
        for screen in NSScreen.screens {
            let panel = SelectionPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = .screenSaver
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.acceptsMouseMovedEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.onKey = { [weak self] code in self?.handleKey(code) ?? false }
            let view = SelectionView(screen: screen)
            view.selection = self
            panel.contentView = view
            panel.setFrame(screen.frame, display: false)
            panels.append(panel)
            views.append(view)
        }
        panels.forEach { $0.orderFrontRegardless() }
        NSApp.activate(ignoringOtherApps: true)
        let mouse = NSEvent.mouseLocation
        let target = panels.first { NSMouseInRect(mouse, $0.frame, false) } ?? panels.first
        target?.makeKeyAndOrderFront(nil)
        target?.makeFirstResponder(target?.contentView)
        hover(at: mouse)
    }

    func close() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
        views = []
        windows = []
    }

    func reset(to mode: RecordingMode) {
        self.mode = mode
        views.forEach {
            $0.picked = nil
            $0.showsHint = true
        }
        hover(at: NSEvent.mouseLocation)
    }

    func hover(at point: NSPoint) {
        let found = mode == .display ? nil : windows.first { $0.rect.contains(point) }
        let app = found.map { (icon: icon(for: $0.source.windowBundleID), name: $0.source.windowAppName) }
        views.forEach {
            $0.hoveredApp = app
            $0.hovered = found?.rect
        }
    }

    private func icon(for bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let cached = icons[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleID] = image
        return image
    }

    func beginDrag() {
        views.forEach { $0.showsHint = false }
        onDragStart?()
    }

    func pickArea(global rect: NSRect, on screen: NSScreen) {
        mode = .area
        finish(RecordingPick(mode: .area, screen: screen, rect: rect, windowID: nil, source: nil))
    }

    func pickHovered(at point: NSPoint, on screen: NSScreen) {
        if mode != .display, let window = windows.first(where: { $0.rect.contains(point) }) {
            let host = NSScreen.screens.first { $0.frame.contains(NSPoint(x: window.rect.midX, y: window.rect.midY)) } ?? screen
            finish(RecordingPick(mode: .window, screen: host, rect: window.rect, windowID: window.id, source: window.source))
        } else if mode == .display {
            pickDisplay(screen)
        } else {
            views.forEach { $0.showsHint = true }
        }
    }

    func pickDisplay(_ screen: NSScreen? = nil) {
        let mouse = NSEvent.mouseLocation
        let target = screen ?? NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let target else { return }
        mode = .display
        finish(.display(target))
    }

    private func finish(_ pick: RecordingPick) {
        views.forEach {
            $0.hovered = nil
            $0.showsHint = false
            $0.picked = pick.rect
        }
        onPick?(pick)
    }

    private func handleKey(_ code: UInt16) -> Bool {
        switch code {
        case 53:
            onCancel?()
            return true
        case 36, 76, 3:
            onReturn?()
            return true
        default:
            return false
        }
    }
}
