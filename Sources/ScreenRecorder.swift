import AVFoundation
import AppKit
import ScreenCaptureKit

enum RecordingTarget: Equatable {
    case display(CGDirectDisplayID)
    case area(CGDirectDisplayID, CGRect)
    case window(CGWindowID)
}

struct RecordingOptions {
    var target: RecordingTarget
    var outputURL: URL
    var capturesSystemAudio = false
    var capturesMicrophone = false
    var showsCursor = false
    var framesPerSecond = 60
}

enum HostClock {
    static var now: Double {
        CMClockGetTime(CMClockGetHostTimeClock()).seconds
    }
}

final class AsyncSignal: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false
    private var waiters: [UUID: CheckedContinuation<Bool, Never>] = [:]

    var isFired: Bool {
        lock.lock()
        defer { lock.unlock() }
        return fired
    }

    func fire() {
        lock.lock()
        fired = true
        let pending = Array(waiters.values)
        waiters = [:]
        lock.unlock()
        pending.forEach { $0.resume(returning: true) }
    }

    func wait(timeout: Double) async -> Bool {
        let id = UUID()
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            lock.lock()
            if fired {
                lock.unlock()
                continuation.resume(returning: true)
                return
            }
            waiters[id] = continuation
            lock.unlock()
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + timeout) { [self] in
                lock.lock()
                let waiter = waiters.removeValue(forKey: id)
                lock.unlock()
                waiter?.resume(returning: false)
            }
        }
    }
}

enum RecordingError: LocalizedError {
    case busy
    case notRecording
    case targetMissing
    case emptyFile
    case noFrames
    case cameraFailed

    var errorDescription: String? {
        switch self {
        case .busy: return L10n.tr("recording.error.busy")
        case .notRecording: return L10n.tr("recording.error.not_recording")
        case .targetMissing: return L10n.tr("recording.error.target_missing")
        case .emptyFile: return L10n.tr("recording.error.empty")
        case .noFrames: return L10n.tr("recording.error.no_frames")
        case .cameraFailed: return L10n.tr("recording.error.camera")
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    func displayRect(fromGlobal rect: NSRect) -> CGRect {
        CGRect(x: rect.minX - frame.minX, y: frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
}

@MainActor
final class ScreenRecorder {
    static let shared = ScreenRecorder()

    private(set) var isRecording = false
    private(set) var startedAt: Date?
    private(set) var pixelScale: CGFloat = 2
    private(set) var firstFrameHostTime: Double?
    private(set) var recordingStartHostTime: Double?
    var onInterrupted: (() -> Void)?

    private var stream: SCStream?
    private var microphone: AVCaptureSession?
    private var sink: RecordingSink?
    private var fileURL: URL?
    private var isStopping = false

    private var pauseBegan: Date?
    private var pausedTotal: TimeInterval = 0

    var isPaused: Bool { pauseBegan != nil }

    var elapsed: TimeInterval {
        guard let startedAt else { return 0 }
        return (pauseBegan ?? Date()).timeIntervalSince(startedAt) - pausedTotal
    }

    func pause(at host: Double) {
        guard isRecording, startedAt != nil, !isStopping, pauseBegan == nil else { return }
        pauseBegan = Date()
        sink?.pause(at: host)
    }

    func resume(at host: Double) {
        guard let pauseBegan else { return }
        pausedTotal += Date().timeIntervalSince(pauseBegan)
        self.pauseBegan = nil
        sink?.resume(at: host)
    }

    func prepare(options: RecordingOptions) async throws {
        guard !isRecording, stream == nil else { throw RecordingError.busy }
        isRecording = true
        do {
            try await build(options)
        } catch {
            reset()
            throw error
        }
    }

    func start(timeout: TimeInterval = 5) async throws {
        guard isRecording, let stream, let sink, startedAt == nil, !isStopping else { throw RecordingError.notRecording }
        do {
            if let microphone {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    sink.queue.async {
                        microphone.startRunning()
                        continuation.resume()
                    }
                }
            }
            try await stream.startCapture()
            startedAt = Date()
            guard await sink.firstFrameReady.wait(timeout: timeout) else { throw RecordingError.noFrames }
            if let failure = sink.timing.failure {
                throw failure
            }
        } catch {
            await discard()
            throw error
        }
    }

    func discard() async {
        guard isRecording, !isStopping else { return }
        let url = fileURL
        if startedAt != nil {
            _ = try? await stop()
        } else {
            reset()
        }
        if let url {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func stop() async throws -> URL {
        guard isRecording, let stream, let sink, let fileURL, !isStopping else { throw RecordingError.notRecording }
        isStopping = true
        try? await stream.stopCapture()
        microphone?.stopRunning()
        sink.finish()
        _ = await sink.finished.wait(timeout: 15)
        let timing = sink.timing
        firstFrameHostTime = timing.firstFrame
        recordingStartHostTime = timing.firstFrame
        reset()
        let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size > 0, timing.failure == nil else {
            try? FileManager.default.removeItem(at: fileURL)
            throw timing.failure ?? RecordingError.emptyFile
        }
        return fileURL
    }

    private func build(_ options: RecordingOptions) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let source = try Self.source(for: options, content: content)
        let filter = source.filter
        var scale = source.scale
        var size = source.size
        if #available(macOS 14, *) {
            scale = CGFloat(filter.pointPixelScale)
            size = filter.contentRect.size
        }
        size = source.rect?.size ?? size
        let width = Self.even(size.width * scale)
        let height = Self.even(size.height * scale)
        let framesPerSecond = max(1, options.framesPerSecond)
        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = height
        if let rect = source.rect {
            configuration.sourceRect = rect
        }
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(framesPerSecond))
        configuration.showsCursor = options.showsCursor
        configuration.queueDepth = 6
        configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        configuration.capturesAudio = options.capturesSystemAudio
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48000
        configuration.channelCount = 2
        if #available(macOS 14, *) {
            configuration.ignoreShadowsSingleWindow = true
        }
        var capturesInStream = false
        if #available(macOS 15, *), options.capturesMicrophone {
            configuration.captureMicrophone = true
            configuration.microphoneCaptureDeviceID = AVCaptureDevice.default(for: .audio)?.uniqueID
            capturesInStream = true
        }

        let url = options.outputURL
        let sink = try RecordingSink(
            url: url,
            videoSettings: RecordingSink.videoSettings(url: url, width: width, height: height, framesPerSecond: framesPerSecond),
            capturesSystemAudio: options.capturesSystemAudio,
            capturesMicrophone: options.capturesMicrophone
        )
        sink.onStop = { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.streamStopped() }
            }
        }
        let stream = SCStream(filter: filter, configuration: configuration, delegate: sink)
        try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: sink.queue)
        if options.capturesSystemAudio {
            try stream.addStreamOutput(sink, type: .audio, sampleHandlerQueue: sink.queue)
        }
        if #available(macOS 15, *), capturesInStream {
            try stream.addStreamOutput(sink, type: .microphone, sampleHandlerQueue: sink.queue)
        }
        microphone = options.capturesMicrophone && !capturesInStream ? Self.microphoneSession(for: sink) : nil
        self.stream = stream
        self.sink = sink
        fileURL = url
        pixelScale = scale
        firstFrameHostTime = nil
        recordingStartHostTime = nil
    }

    private static func microphoneSession(for sink: RecordingSink) -> AVCaptureSession? {
        guard let device = AVCaptureDevice.default(for: .audio), let input = try? AVCaptureDeviceInput(device: device) else { return nil }
        let session = AVCaptureSession()
        let output = AVCaptureAudioDataOutput()
        guard session.canAddInput(input), session.canAddOutput(output) else { return nil }
        session.addInput(input)
        session.addOutput(output)
        output.setSampleBufferDelegate(sink, queue: sink.queue)
        return session
    }

    private struct Source {
        var filter: SCContentFilter
        var rect: CGRect?
        var size: CGSize
        var scale: CGFloat
    }

    private static func source(for options: RecordingOptions, content: SCShareableContent) throws -> Source {
        switch options.target {
        case .display(let id), .area(let id, _):
            guard let display = content.displays.first(where: { $0.displayID == id }) else { throw RecordingError.targetMissing }
            let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
            var source = Source(filter: filter, rect: nil, size: display.frame.size, scale: backingScale(of: id))
            guard case .area(_, let rect) = options.target else { return source }
            let bounds = CGRect(origin: .zero, size: display.frame.size)
            let clipped = rect.integral.intersection(bounds)
            guard clipped.width >= 2, clipped.height >= 2 else { throw RecordingError.targetMissing }
            source.rect = clipped
            return source
        case .window(let id):
            guard let window = content.windows.first(where: { $0.windowID == id }) else { throw RecordingError.targetMissing }
            let display = content.displays.first { $0.frame.intersects(window.frame) }
            return Source(
                filter: SCContentFilter(desktopIndependentWindow: window),
                rect: nil,
                size: window.frame.size,
                scale: backingScale(of: display?.displayID ?? CGMainDisplayID())
            )
        }
    }

    private static func backingScale(of display: CGDirectDisplayID) -> CGFloat {
        (NSScreen.screens.first { $0.displayID == display } ?? NSScreen.main)?.backingScaleFactor ?? 2
    }

    private static func even(_ value: CGFloat) -> Int {
        max(2, Int(value.rounded()) & ~1)
    }

    private func streamStopped() {
        guard isRecording, !isStopping, stream != nil else { return }
        onInterrupted?()
    }

    private func reset() {
        stream = nil
        microphone = nil
        sink = nil
        fileURL = nil
        startedAt = nil
        isRecording = false
        isStopping = false
        pauseBegan = nil
        pausedTotal = 0
    }
}
