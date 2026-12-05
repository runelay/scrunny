import AVFoundation
import AppKit
import Combine
import SwiftUI

@MainActor
final class RecordingController {
    enum Phase {
        case idle, selecting, countdown, recording, stopping
    }

    static let shared = RecordingController()

    private(set) var phase: Phase = .idle {
        didSet {
            guard phase != oldValue else { return }
            if phase == .idle || phase == .recording {
                removeKeyMonitor()
                webcamObserver = nil
            }
            onPhaseChange?(phase)
        }
    }
    var onPhaseChange: ((Phase) -> Void)?
    var onStored: ((URL) -> Void)?
    var onFailure: ((String) -> Void)?

    private let preferences = RecordingPreferences.shared
    private let selection = RecordingSelection()
    private var barPanel: SelectionPanel?
    private var barModel: RecordingBarModel?
    private var countdownPanel: OverlayPanel?
    private var countdownTask: Task<Void, Never>?
    private var pick: RecordingPick?
    private var setupScreen: NSScreen?
    private var barSize = NSSize(width: 720, height: 90)
    private var keyMonitor: Any?
    private var webcamObserver: AnyCancellable?
    private var barAnchor: NSPoint?
    private var barDrag: (mouse: NSPoint, origin: NSPoint)?
    private var previousApp: NSRunningApplication?
    private var frontmostSource = CaptureSource()
    private var webcam: WebcamBubble?
    private var border: RecordingBorder?
    private var events: RecordingEventLog?
    private var hudPanel: OverlayPanel?
    private var hudModel: RecordingHUDModel?
    private var hudDrag: (mouse: NSPoint, origin: NSPoint)?
    private var bundle: URL?

    var isRecording: Bool { phase == .recording }
    var startedAt: Date? { ScreenRecorder.shared.startedAt }
    var elapsed: TimeInterval { ScreenRecorder.shared.elapsed }
    var isPaused: Bool { ScreenRecorder.shared.isPaused }

    func togglePause() {
        guard phase == .recording else { return }
        let recorder = ScreenRecorder.shared
        let now = HostClock.now
        if recorder.isPaused {
            recorder.resume(at: now)
            events?.resume(at: now)
        } else {
            recorder.pause(at: now)
            events?.pause(at: now)
        }
        webcam?.setRecordingPaused(recorder.isPaused)
        hudModel?.isPaused = recorder.isPaused
    }

    private func showHUD() {
        let model = RecordingHUDModel()
        model.elapsed = { ScreenRecorder.shared.elapsed }
        model.onPause = { [weak self] in self?.togglePause() }
        model.onStop = { [weak self] in
            Task { await self?.stop() }
        }
        model.onDragChanged = { [weak self] in self?.dragHUD() }
        model.onDragEnded = { [weak self] in self?.hudDrag = nil }
        let host = FirstMouseHostingView(rootView: RecordingHUD(model: model).localizedRoot())
        let size = host.fittingSize
        var origin = barOrigin(size: size)
        if let barAnchor {
            origin = NSPoint(x: (barAnchor.x - size.width / 2).rounded(), y: barAnchor.y.rounded())
        }
        let panel = OverlayPanel(
            frame: NSRect(origin: origin, size: size),
            level: NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1),
            clickThrough: false
        )
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.hasShadow = true
        panel.contentView = host
        hudModel = model
        hudPanel = panel
        events?.ignoredWindow = panel
        panel.orderFrontRegardless()
    }

    private func dragHUD() {
        guard let panel = hudPanel else { return }
        let mouse = NSEvent.mouseLocation
        guard let drag = hudDrag else {
            hudDrag = (mouse, panel.frame.origin)
            return
        }
        panel.setFrameOrigin(NSPoint(x: (drag.origin.x + mouse.x - drag.mouse.x).rounded(), y: (drag.origin.y + mouse.y - drag.mouse.y).rounded()))
    }

    func toggle() {
        switch phase {
        case .idle: beginSetup()
        case .selecting, .countdown: cancel()
        case .recording: Task { await stop() }
        case .stopping: break
        }
    }

    func beginSetup() {
        guard phase == .idle else { return }
        rememberFrontmost()
        phase = .selecting
        pick = nil
        let mouse = NSEvent.mouseLocation
        setupScreen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        selection.onPick = { [weak self] in self?.picked($0) }
        selection.onDragStart = { [weak self] in self?.hideBar() }
        selection.onCancel = { [weak self] in self?.cancel() }
        selection.onReturn = { [weak self] in self?.recordPressed() }
        barAnchor = nil
        showBar(mode: preferences.mode)
        enter(preferences.mode)
        webcamObserver = preferences.$webcam
            .removeDuplicates()
            .sink { [weak self] isOn in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.syncWebcam(isOn) }
                }
            }
    }

    private static func bubbleArea(_ pick: RecordingPick) -> NSRect {
        pick.mode == .display ? pick.screen.visibleFrame : pick.rect
    }

    private var bubbleArea: NSRect {
        if let pick {
            return Self.bubbleArea(pick)
        }
        return (setupScreen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func syncWebcam(_ isOn: Bool) {
        guard phase == .selecting else { return }
        guard isOn, WebcamBubble.isAuthorized else {
            webcam?.close()
            webcam = nil
            return
        }
        if webcam == nil {
            webcam = WebcamBubble(in: bubbleArea)
            if webcam == nil {
                barModel?.hint = L10n.tr("recording.hint.camera_missing")
                preferences.webcam = false
                return
            }
        }
        webcam?.show()
    }

    @discardableResult
    func start(_ pick: RecordingPick, countdown: Bool = true) async -> Bool {
        guard phase == .idle || phase == .selecting else { return false }
        if phase == .idle {
            rememberFrontmost()
        }
        self.pick = pick
        hideBar()
        selection.close()
        phase = .countdown
        if preferences.webcam, WebcamBubble.isAuthorized {
            if webcam == nil {
                webcam = WebcamBubble(in: Self.bubbleArea(pick))
            }
            webcam?.place(in: Self.bubbleArea(pick))
            webcam?.show()
        } else {
            webcam?.close()
            webcam = nil
        }
        if pick.mode == .area {
            border = RecordingBorder(around: pick.rect)
            border?.show()
        }
        previousApp?.activate()
        let task = Task { [weak self] in
            guard let self else { return }
            let overlay = showCountdown(on: pick.rect)
            guard let folder = await prepare(pick) else {
                closeCountdown()
                return
            }
            if countdown {
                await runCountdown(overlay)
            }
            closeCountdown()
            guard !Task.isCancelled, phase == .countdown else {
                await discard(folder)
                return
            }
            await record(pick, in: folder)
        }
        countdownTask = task
        await task.value
        return phase == .recording
    }

    @discardableResult
    func stop() async -> URL? {
        guard phase == .recording, let bundle, let pick else { return nil }
        phase = .stopping
        hudPanel?.orderOut(nil)
        let webcamStart = await webcam?.stopRecording()
        events?.stop()
        let recorder = ScreenRecorder.shared
        let scale = recorder.pixelScale
        let screen: URL?
        do {
            screen = try await recorder.stop()
        } catch {
            screen = nil
            onFailure?(error.localizedDescription)
        }
        closeOverlays()
        guard let screen else {
            try? FileManager.default.removeItem(at: bundle)
            finishSession()
            return nil
        }
        let duration = await VideoFiles.readableDuration(screen, timeout: 10)
        if let log = events {
            let file = log.file(
                target: pick.mode.rawValue,
                pixelScale: Double(scale),
                firstFrame: recorder.firstFrameHostTime,
                recordingStart: recorder.recordingStartHostTime,
                webcamStart: webcamStart,
                duration: duration
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try? encoder.encode(file).write(to: LibraryDisk.events(in: bundle), options: .atomic)
        }
        let project: [String: Any] = ["version": 1, "webcam": preferences.webcamLayout]
        if let data = try? JSONSerialization.data(withJSONObject: project, options: [.sortedKeys]) {
            try? data.write(to: LibraryDisk.project(in: bundle), options: .atomic)
        }
        let webcamFile = LibraryDisk.webcam(in: bundle)
        if ((try? webcamFile.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) == 0 {
            try? FileManager.default.removeItem(at: webcamFile)
        }
        let source = pick.source ?? frontmostSource
        let stored: URL? = await withCheckedContinuation { continuation in
            Library.shared.store(temporary: bundle, pixelScale: scale, source: source, recognizesText: false, duration: duration ?? 0) { url, _ in
                continuation.resume(returning: url)
            }
        }
        finishSession()
        if let stored {
            onStored?(stored)
        } else {
            onFailure?(L10n.tr("recording.error.store_failed"))
        }
        return stored
    }

    func cancel() {
        guard phase == .selecting || phase == .countdown else { return }
        countdownTask?.cancel()
        countdownTask = nil
        selection.close()
        hideBar()
        closeCountdown()
        closeOverlays()
        pick = nil
        setupScreen = nil
        phase = .idle
        previousApp?.activate()
    }

    private func rememberFrontmost() {
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
        frontmostSource = SystemChecks.frontmostSource()
    }

    private func picked(_ pick: RecordingPick) {
        self.pick = pick
        webcam?.place(in: Self.bubbleArea(pick))
        showBar(mode: pick.mode)
    }

    private func showBar(mode: RecordingMode) {
        let model = barModel ?? RecordingBarModel(mode: mode)
        model.mode = mode
        model.canRecord = mode == .display || pick != nil
        model.keystrokesAllowed = SystemChecks.hasAccessibility
        model.refreshPermissions()
        model.onRecord = { [weak self] in self?.recordPressed() }
        model.onCancel = { [weak self] in self?.cancel() }
        model.onMode = { [weak self] mode in self?.enter(mode) }
        model.onDragChanged = { [weak self] in self?.dragBar() }
        model.onDragEnded = { [weak self] in self?.barDrag = nil }
        barModel = model
        let panel = barPanel ?? makeBarPanel(model: model)
        barPanel = panel
        placeBar()
        installKeyMonitor()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let code = event.keyCode
            let handled = MainActor.assumeIsolated { self?.handleKey(code) ?? false }
            return handled ? nil : event
        }
    }

    private func handleKey(_ code: UInt16) -> Bool {
        guard phase == .selecting || phase == .countdown else { return false }
        switch code {
        case 53:
            cancel()
            return true
        case 36, 76:
            guard phase == .selecting else { return false }
            recordPressed()
            return true
        default:
            return false
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }

    private func fittingBarSize() -> NSSize {
        guard let host = barPanel?.contentView else { return barSize }
        host.layoutSubtreeIfNeeded()
        let fitting = host.fittingSize
        guard fitting.width > 1, fitting.height > 1 else { return barSize }
        return NSSize(width: ceil(fitting.width), height: ceil(fitting.height))
    }

    private func placeBar() {
        guard let panel = barPanel else { return }
        barSize = fittingBarSize()
        var origin = barOrigin(size: barSize)
        if let barAnchor {
            origin = NSPoint(x: (barAnchor.x - barSize.width / 2).rounded(), y: barAnchor.y.rounded())
        }
        panel.setFrame(NSRect(origin: origin, size: barSize), display: true)
        panel.invalidateShadow()
    }

    private func dragBar() {
        guard let panel = barPanel else { return }
        let mouse = NSEvent.mouseLocation
        guard let drag = barDrag else {
            barDrag = (mouse, panel.frame.origin)
            return
        }
        let origin = NSPoint(x: (drag.origin.x + mouse.x - drag.mouse.x).rounded(), y: (drag.origin.y + mouse.y - drag.mouse.y).rounded())
        panel.setFrameOrigin(origin)
        barAnchor = NSPoint(x: origin.x + panel.frame.width / 2, y: origin.y)
    }

    private func resizeBar(_ size: CGSize) {
        guard barPanel?.isVisible == true, NSSize(width: ceil(size.width), height: ceil(size.height)) != barSize else { return }
        placeBar()
    }

    private func recordPressed() {
        guard phase == .selecting else { return }
        if let pick {
            Task { await start(pick) }
            return
        }
        let mode = barModel?.mode ?? preferences.mode
        if mode == .display, let screen = setupScreen ?? NSScreen.main {
            Task { await start(.display(screen)) }
        } else {
            enter(mode)
        }
    }

    private func enter(_ mode: RecordingMode) {
        guard phase == .selecting else { return }
        preferences.mode = mode
        barModel?.mode = mode
        pick = nil
        if selection.isActive {
            applySelection(mode)
            return
        }
        Task {
            let windows = await RecordingSelection.candidates()
            guard phase == .selecting else { return }
            if !selection.isActive {
                selection.begin(windows: windows)
            }
            applySelection(barModel?.mode ?? mode)
        }
    }

    private func applySelection(_ mode: RecordingMode) {
        if mode == .display {
            selection.pickDisplay(pick?.screen ?? setupScreen)
            return
        }
        selection.reset(to: mode)
        showBar(mode: mode)
    }

    private func makeBarPanel(model: RecordingBarModel) -> SelectionPanel {
        let panel = SelectionPanel(contentRect: NSRect(x: 0, y: 0, width: 720, height: 80), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.onKey = { [weak self] code in
            guard code == 53 else { return false }
            self?.cancel()
            return true
        }
        let bar = RecordingBar(model: model, preferences: preferences) { [weak self] size in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.resizeBar(size) }
            }
        }
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = FirstMouseHostingView(rootView: bar.localizedRoot())
        return panel
    }

    private func barOrigin(size: NSSize) -> NSPoint {
        guard let pick else {
            let visible = (setupScreen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            return NSPoint(x: (visible.midX - size.width / 2).rounded(), y: (visible.minY + 24).rounded())
        }
        let visible = pick.screen.visibleFrame
        var origin = NSPoint(x: pick.rect.midX - size.width / 2, y: pick.rect.minY - size.height + 8)
        if pick.mode == .display || origin.y < visible.minY {
            origin.y = max(visible.minY, pick.rect.minY) + 24
        }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)
        return NSPoint(x: origin.x.rounded(), y: origin.y.rounded())
    }

    private func hideBar() {
        barPanel?.orderOut(nil)
    }

    private func showCountdown(on rect: NSRect) -> CountdownModel {
        let model = CountdownModel()
        let size = NSSize(width: 160, height: 160)
        let panel = OverlayPanel(
            frame: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
            level: NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1),
            clickThrough: true
        )
        let host = NSHostingView(rootView: CountdownView(model: model).localizedRoot())
        host.sizingOptions = []
        panel.contentView = host
        countdownPanel = panel
        panel.orderFrontRegardless()
        return model
    }

    private func runCountdown(_ model: CountdownModel) async {
        for value in [3, 2, 1] {
            model.value = value
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled || phase != .countdown { break }
        }
    }

    private func closeCountdown() {
        countdownPanel?.orderOut(nil)
        countdownPanel = nil
    }

    private func prepare(_ pick: RecordingPick) async -> URL? {
        guard let target = pick.target else {
            fail(RecordingError.targetMissing.localizedDescription)
            return nil
        }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).\(LibraryDisk.recordingExtension)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            fail(error.localizedDescription)
            return nil
        }
        webcam?.startRecording(to: LibraryDisk.webcam(in: folder))
        var options = RecordingOptions(target: target, outputURL: LibraryDisk.video(in: folder))
        options.capturesSystemAudio = preferences.systemAudio
        options.capturesMicrophone = preferences.microphone && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        do {
            try await ScreenRecorder.shared.prepare(options: options)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            if phase == .countdown {
                fail(error.localizedDescription)
            }
            return nil
        }
        if let webcam, phase == .countdown, !(await webcam.waitUntilRecording(timeout: 5)) {
            await discard(folder)
            if phase == .countdown {
                fail(RecordingError.cameraFailed.localizedDescription)
            }
            return nil
        }
        guard !Task.isCancelled, phase == .countdown else {
            await discard(folder)
            return nil
        }
        return folder
    }

    private func discard(_ folder: URL) async {
        await ScreenRecorder.shared.discard()
        try? FileManager.default.removeItem(at: folder)
    }

    private func record(_ pick: RecordingPick, in folder: URL) async {
        let log = RecordingEventLog(rect: pick.rect, capturesKeystrokes: preferences.keystrokes)
        log.start()
        let recorder = ScreenRecorder.shared
        recorder.onInterrupted = { [weak self] in
            Task { await self?.stop() }
        }
        do {
            try await recorder.start()
        } catch {
            log.stop()
            try? FileManager.default.removeItem(at: folder)
            if phase == .countdown {
                fail(error.localizedDescription)
            }
            return
        }
        guard phase == .countdown else {
            log.stop()
            await discard(folder)
            return
        }
        events = log
        bundle = folder
        phase = .recording
        showHUD()
    }

    private func fail(_ message: String) {
        closeCountdown()
        closeOverlays()
        finishSession()
        onFailure?(message)
    }

    private func closeOverlays() {
        hudPanel?.orderOut(nil)
        hudPanel = nil
        hudModel = nil
        hudDrag = nil
        webcam?.close()
        webcam = nil
        border?.close()
        border = nil
    }

    private func finishSession() {
        countdownTask = nil
        events = nil
        bundle = nil
        pick = nil
        phase = .idle
    }
}
