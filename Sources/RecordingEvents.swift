import AppKit

struct RecordingEvent: Codable {
    var t: Double
    var type: String
    var x: Double?
    var y: Double?
    var button: String?
    var cursor: String?
    var keys: String?
    var key: String?
    var keyCode: Int?
    var modifiers: [String]?
}

struct RecordingRect: Codable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}

struct RecordingEventsFile: Codable {
    var version = 1
    var clock = "host"
    var target: String
    var rect: RecordingRect
    var pixelScale: Double
    var capturesKeystrokes: Bool
    var capturesKeyTiming: Bool?
    var logStartHostTime: Double
    var firstFrameHostTime: Double?
    var recordingStartHostTime: Double?
    var webcamStartHostTime: Double?
    var duration: Double?
    var events: [RecordingEvent]
}

@MainActor
final class RecordingEventLog {
    private struct Pending {
        let host: Double
        var event: RecordingEvent
    }

    private static let cursors: [(name: String, cursor: NSCursor)] = [
        ("arrow", .arrow), ("ibeam", .iBeam), ("pointingHand", .pointingHand),
        ("openHand", .openHand), ("closedHand", .closedHand), ("crosshair", .crosshair),
        ("resizeLeftRight", .resizeLeftRight), ("resizeUpDown", .resizeUpDown)
    ]

    private static let specialKeys: [UInt16: String] = [
        36: "↩", 76: "↩", 48: "⇥", 49: "␣", 51: "⌫", 117: "⌦", 53: "⎋",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12"
    ]

    let rect: NSRect
    let capturesKeystrokes: Bool
    let capturesKeyTiming: Bool
    private(set) var startHostTime: Double = 0
    private var pending: [Pending] = []
    private var monitors: [Any] = []
    private var timer: Timer?
    private var lastLocation: NSPoint?
    private var lastCursorKey: String?
    private var lastCursorName: String?
    private var lastScrollHost = -Double.infinity
    private var gaps: [(start: Double, end: Double?)] = []
    weak var ignoredWindow: NSWindow?

    func pause(at host: Double) {
        gaps.append((host, nil))
    }

    func resume(at host: Double) {
        guard let last = gaps.indices.last, gaps[last].end == nil else { return }
        gaps[last].end = host
    }

    init(rect: NSRect, capturesKeystrokes: Bool) {
        self.rect = rect
        capturesKeyTiming = SystemChecks.hasAccessibility
        self.capturesKeystrokes = capturesKeystrokes && capturesKeyTiming
    }

    func start() {
        guard timer == nil else { return }
        startHostTime = HostClock.now
        pending = []
        lastLocation = nil
        gaps = []
        lastScrollHost = -.infinity
        sampleCursor()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sampleCursor() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        var mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .scrollWheel]
        if capturesKeyTiming {
            mask.insert(.keyDown)
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.record(event) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.record(event) }
            return event
        }) {
            monitors.append(local)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    func file(
        target: String,
        pixelScale: Double,
        firstFrame: Double?,
        recordingStart: Double?,
        webcamStart: Double?,
        duration: Double?
    ) -> RecordingEventsFile {
        let base = firstFrame ?? recordingStart ?? startHostTime
        let events = pending.compactMap { item -> RecordingEvent? in
            var skipped = 0.0
            for gap in gaps where item.host >= gap.start {
                guard let end = gap.end, item.host >= end else { return nil }
                skipped += end - gap.start
            }
            var event = item.event
            event.t = (max(0, item.host - base - skipped) * 1000).rounded() / 1000
            return event
        }
        let primary = NSScreen.screens.first?.frame.maxY ?? rect.maxY
        return RecordingEventsFile(
            target: target,
            rect: RecordingRect(x: rect.minX, y: primary - rect.maxY, width: rect.width, height: rect.height),
            pixelScale: pixelScale,
            capturesKeystrokes: capturesKeystrokes,
            capturesKeyTiming: capturesKeyTiming,
            logStartHostTime: startHostTime,
            firstFrameHostTime: firstFrame,
            recordingStartHostTime: recordingStart,
            webcamStartHostTime: webcamStart,
            duration: duration,
            events: events
        )
    }

    private func normalized(_ point: NSPoint) -> (Double, Double) {
        let x = (point.x - rect.minX) / max(1, rect.width)
        let y = (rect.maxY - point.y) / max(1, rect.height)
        return ((x * 10000).rounded() / 10000, (y * 10000).rounded() / 10000)
    }

    private func sampleCursor() {
        let location = NSEvent.mouseLocation
        guard location != lastLocation else { return }
        lastLocation = location
        let (x, y) = normalized(location)
        pending.append(Pending(host: HostClock.now, event: RecordingEvent(t: 0, type: "move", x: x, y: y, cursor: cursorName())))
    }

    private func cursorName() -> String? {
        guard let cursor = NSCursor.currentSystem else { return lastCursorName }
        let size = cursor.image.size
        let key = "\(cursor.hotSpot.x),\(cursor.hotSpot.y),\(size.width),\(size.height)"
        if key == lastCursorKey { return lastCursorName }
        lastCursorKey = key
        lastCursorName = Self.cursors.first { $0.cursor.hotSpot == cursor.hotSpot && $0.cursor.image.size == size }?.name ?? "other"
        return lastCursorName
    }

    private func hostTime(of event: NSEvent) -> Double {
        let now = HostClock.now
        return abs(event.timestamp - now) < 1 ? event.timestamp : now
    }

    private func record(_ event: NSEvent) {
        if let window = event.window, window === ignoredWindow { return }
        let host = hostTime(of: event)
        switch event.type {
        case .keyDown:
            pending.append(Pending(host: host, event: RecordingEvent(t: 0, type: "keytime")))
            guard capturesKeystrokes, let stroke = Self.describe(event) else { return }
            pending.append(Pending(host: host, event: stroke))
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp:
            let isDown = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type)
            let point = event.window.map { $0.convertPoint(toScreen: event.locationInWindow) } ?? event.locationInWindow
            let (x, y) = normalized(point)
            let button = event.buttonNumber == 0 ? "left" : (event.buttonNumber == 1 ? "right" : "other")
            pending.append(Pending(host: host, event: RecordingEvent(t: 0, type: isDown ? "down" : "up", x: x, y: y, button: button)))
        case .scrollWheel:
            guard event.momentumPhase.isEmpty, host - lastScrollHost >= 0.1 else { return }
            lastScrollHost = host
            let (x, y) = normalized(NSEvent.mouseLocation)
            pending.append(Pending(host: host, event: RecordingEvent(t: 0, type: "scroll", x: x, y: y)))
        default:
            break
        }
    }

    private static func describe(_ event: NSEvent) -> RecordingEvent? {
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        guard let key = specialKeys[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased(), !key.isEmpty else { return nil }
        var symbols = ""
        var modifiers: [String] = []
        if flags.contains(.control) { symbols += "⌃"; modifiers.append("control") }
        if flags.contains(.option) { symbols += "⌥"; modifiers.append("option") }
        if flags.contains(.shift) { symbols += "⇧"; modifiers.append("shift") }
        if flags.contains(.command) { symbols += "⌘"; modifiers.append("command") }
        return RecordingEvent(t: 0, type: "key", keys: symbols + key, key: key, keyCode: Int(event.keyCode), modifiers: modifiers)
    }
}
