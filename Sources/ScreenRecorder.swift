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

@available(macOS 15, *)
private final class RecordingSink: NSObject, SCStreamOutput, SCStreamDelegate, SCRecordingOutputDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "com.andersonbr.scrunny.recording", qos: .userInitiated)
    var onFinish: (@Sendable (Error?) -> Void)?
    var onStop: (@Sendable () -> Void)?
    let firstFrameReady = AsyncSignal()
    private let lock = NSLock()
    private var firstFrame: Double?
    private var recordingStart: Double?

    var timing: (firstFrame: Double?, recordingStart: Double?) {
        lock.lock()
        defer { lock.unlock() }
        return (firstFrame, recordingStart)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, timing.firstFrame == nil else { return }
        guard
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
            let raw = attachments.first?[.status] as? Int,
            SCFrameStatus(rawValue: raw) == .complete
        else { return }
        let time = sampleBuffer.presentationTimeStamp.seconds
        lock.lock()
        if firstFrame == nil {
            firstFrame = time
        }
        lock.unlock()
        firstFrameReady.fire()
    }

    func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        let now = HostClock.now
        lock.lock()
        recordingStart = now
        lock.unlock()
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onStop?()
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        onFinish?(nil)
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        onFinish?(error)
    }
}

@available(macOS 15, *)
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
    private var output: SCRecordingOutput?
    private var sink: RecordingSink?
    private var fileURL: URL?
    private var isStopping = false
    private var finished = false
    private var finishError: Error?
    private var finishWaiter: CheckedContinuation<Void, Never>?

    var elapsed: TimeInterval {
        startedAt.map { Date().timeIntervalSince($0) } ?? 0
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
            try await stream.startCapture()
            startedAt = Date()
            guard await sink.firstFrameReady.wait(timeout: timeout) else { throw RecordingError.noFrames }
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
        guard isRecording, let stream, let fileURL, !isStopping else { throw RecordingError.notRecording }
        isStopping = true
        let length = elapsed
        if !finished {
            try? await stream.stopCapture()
            await waitForFinish(timeout: 15 + length)
        }
        let error = finishError
        let timing = sink?.timing
        firstFrameHostTime = timing?.firstFrame
        recordingStartHostTime = timing?.recordingStart
        reset()
        let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size > 0 else {
            try? FileManager.default.removeItem(at: fileURL)
            throw error ?? RecordingError.emptyFile
        }
        return fileURL
    }

    private func build(_ options: RecordingOptions) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let (filter, sourceRect) = try Self.filter(for: options, content: content)
        let scale = CGFloat(filter.pointPixelScale)
        let size = sourceRect?.size ?? filter.contentRect.size
        let width = Self.even(size.width * scale)
        let height = Self.even(size.height * scale)
        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = height
        if let sourceRect {
            configuration.sourceRect = sourceRect
        }
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, options.framesPerSecond)))
        configuration.showsCursor = options.showsCursor
        configuration.queueDepth = 6
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        configuration.ignoreShadowsSingleWindow = true
        configuration.capturesAudio = options.capturesSystemAudio
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48000
        configuration.channelCount = 2
        configuration.captureMicrophone = options.capturesMicrophone
        if options.capturesMicrophone {
            configuration.microphoneCaptureDeviceID = AVCaptureDevice.default(for: .audio)?.uniqueID
        }

        let url = options.outputURL
        let recording = SCRecordingOutputConfiguration()
        recording.outputURL = url
        recording.outputFileType = .mp4
        let needsHEVC = max(width, height) > 4096 || width * height > 4096 * 2304
        recording.videoCodecType = needsHEVC && recording.availableVideoCodecTypes.contains(.hevc) ? .hevc : .h264

        let sink = RecordingSink()
        sink.onFinish = { [weak self] error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.recordingFinished(error) }
            }
        }
        sink.onStop = { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.streamStopped() }
            }
        }
        let output = SCRecordingOutput(configuration: recording, delegate: sink)
        let stream = SCStream(filter: filter, configuration: configuration, delegate: sink)
        try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: sink.queue)
        if options.capturesSystemAudio {
            try stream.addStreamOutput(sink, type: .audio, sampleHandlerQueue: sink.queue)
        }
        if options.capturesMicrophone {
            try stream.addStreamOutput(sink, type: .microphone, sampleHandlerQueue: sink.queue)
        }
        try stream.addRecordingOutput(output)
        self.stream = stream
        self.output = output
        self.sink = sink
        fileURL = url
        pixelScale = scale
        firstFrameHostTime = nil
        recordingStartHostTime = nil
        finished = false
        finishError = nil
    }

    private static func filter(for options: RecordingOptions, content: SCShareableContent) throws -> (SCContentFilter, CGRect?) {
        switch options.target {
        case .display(let id), .area(let id, _):
            guard let display = content.displays.first(where: { $0.displayID == id }) else { throw RecordingError.targetMissing }
            let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
            guard case .area(_, let rect) = options.target else { return (filter, nil) }
            let bounds = CGRect(origin: .zero, size: display.frame.size)
            let clipped = rect.integral.intersection(bounds)
            guard clipped.width >= 2, clipped.height >= 2 else { throw RecordingError.targetMissing }
            return (filter, clipped)
        case .window(let id):
            guard let window = content.windows.first(where: { $0.windowID == id }) else { throw RecordingError.targetMissing }
            return (SCContentFilter(desktopIndependentWindow: window), nil)
        }
    }

    private static func even(_ value: CGFloat) -> Int {
        max(2, Int(value.rounded()) & ~1)
    }

    private func waitForFinish(timeout: TimeInterval) async {
        guard !finished else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            finishWaiter = continuation
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
                MainActor.assumeIsolated { self?.resumeWaiter() }
            }
        }
    }

    private func resumeWaiter() {
        let waiter = finishWaiter
        finishWaiter = nil
        waiter?.resume()
    }

    private func recordingFinished(_ error: Error?) {
        finished = true
        if finishError == nil {
            finishError = error
        }
        resumeWaiter()
    }

    private func streamStopped() {
        guard isRecording, !isStopping, stream != nil else { return }
        onInterrupted?()
    }

    private func reset() {
        resumeWaiter()
        stream = nil
        output = nil
        sink = nil
        fileURL = nil
        startedAt = nil
        isRecording = false
        isStopping = false
        finished = false
        finishError = nil
    }
}
