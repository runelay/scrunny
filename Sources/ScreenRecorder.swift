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

private final class RecordingSink: NSObject, SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "com.andersonbr.scrunny.recording", qos: .userInitiated)
    var onStop: (@Sendable () -> Void)?
    let firstFrameReady = AsyncSignal()
    let finished = AsyncSignal()

    private let writer: AVAssetWriter
    private let videoSettings: [String: Any]
    private let capturesSystemAudio: Bool
    private let capturesMicrophone: Bool
    private let lock = NSLock()
    private var firstFrame: Double?
    private var failure: Error?

    private var video: AVAssetWriterInput?
    private var systemAudio: AVAssetWriterInput?
    private var microphone: AVAssetWriterInput?
    private var microphoneFormat: CMFormatDescription?
    private var pendingFrame: CMSampleBuffer?
    private var sessionStart = CMTime.invalid
    private var lastVideoTime = CMTime.invalid
    private var gapStart = CMTime.invalid
    private var gapEnd = CMTime.invalid
    private var skipped = CMTime.zero
    private var audioEnds: [ObjectIdentifier: CMTime] = [:]
    private var closed = false

    init(url: URL, videoSettings: [String: Any], capturesSystemAudio: Bool, capturesMicrophone: Bool) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        self.videoSettings = videoSettings
        self.capturesSystemAudio = capturesSystemAudio
        self.capturesMicrophone = capturesMicrophone
    }

    static func videoSettings(url: URL, width: Int, height: Int, framesPerSecond: Int) -> [String: Any] {
        let needsHEVC = max(width, height) > 4096 || width * height > 4096 * 2304
        let rate = Double(width * height) * Double(framesPerSecond) * 0.08
        func settings(_ codec: AVVideoCodecType) -> [String: Any] {
            var compression: [String: Any] = [
                AVVideoAverageBitRateKey: Int(min(max(rate, 6_000_000), 48_000_000)),
                AVVideoExpectedSourceFrameRateKey: framesPerSecond,
                AVVideoMaxKeyFrameIntervalDurationKey: 2,
                AVVideoAllowFrameReorderingKey: false
            ]
            if codec == .h264 {
                compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
            }
            return [
                AVVideoCodecKey: codec,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: compression
            ]
        }
        guard needsHEVC, let probe = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return settings(.h264) }
        let hevc = settings(.hevc)
        return probe.canApply(outputSettings: hevc, forMediaType: .video) ? hevc : settings(.h264)
    }

    var timing: (firstFrame: Double?, failure: Error?) {
        lock.lock()
        defer { lock.unlock() }
        return (firstFrame, failure)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sampleBuffer.isValid else { return }
        switch type {
        case .screen: appendFrame(sampleBuffer)
        case .audio: appendAudio(sampleBuffer, to: systemAudio)
        default: appendMicrophone(sampleBuffer)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard sampleBuffer.isValid, let clock = connection.inputPorts.first?.clock else { return }
        var timing = CMSampleTimingInfo(
            duration: sampleBuffer.duration,
            presentationTimeStamp: CMSyncConvertTime(sampleBuffer.presentationTimeStamp, from: clock, to: CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid
        )
        if sampleBuffer.numSamples > 1 {
            timing.duration = CMTime(value: sampleBuffer.duration.value, timescale: sampleBuffer.duration.timescale * CMTimeScale(sampleBuffer.numSamples))
        }
        var retimed: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: sampleBuffer, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &retimed)
        if let retimed {
            appendMicrophone(retimed)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onStop?()
    }

    func pause(at host: Double) {
        queue.async { [self] in
            guard !closed, !gapStart.isValid || gapEnd.isValid else { return }
            if gapStart.isValid {
                skipped = skipped + (gapEnd - gapStart)
            }
            gapStart = CMTime(seconds: host, preferredTimescale: 1_000_000_000)
            gapEnd = .invalid
        }
    }

    func resume(at host: Double) {
        queue.async { [self] in
            guard gapStart.isValid, !gapEnd.isValid else { return }
            gapEnd = CMTime(seconds: host, preferredTimescale: 1_000_000_000)
        }
    }

    func finish() {
        queue.async { [self] in
            guard !closed else { return }
            closed = true
            pendingFrame = nil
            guard sessionStart.isValid, writer.status == .writing else {
                if writer.status == .writing {
                    writer.cancelWriting()
                }
                fail(writer.error)
                finished.fire()
                return
            }
            let end = adjusted(CMClockGetTime(CMClockGetHostTimeClock())) ?? (gapStart - skipped)
            if lastVideoTime.isValid, end > lastVideoTime {
                writer.endSession(atSourceTime: end)
            }
            [video, systemAudio, microphone].forEach { $0?.markAsFinished() }
            writer.finishWriting { [self] in
                if writer.status != .completed {
                    fail(writer.error)
                }
                finished.fire()
            }
        }
    }

    private func appendFrame(_ sampleBuffer: CMSampleBuffer) {
        guard
            !closed,
            sampleBuffer.imageBuffer != nil,
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
            let raw = attachments.first?[.status] as? Int,
            SCFrameStatus(rawValue: raw) == .complete
        else { return }
        if let buffer = sampleBuffer.imageBuffer {
            CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
            CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_sRGB, .shouldPropagate)
            CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        }
        guard sessionStart.isValid else {
            let isWaiting = pendingFrame != nil
            pendingFrame = sampleBuffer
            if !capturesMicrophone || microphoneFormat != nil {
                begin()
            } else if !isWaiting {
                queue.asyncAfter(deadline: .now() + 1) { [self] in begin() }
            }
            return
        }
        write(sampleBuffer)
    }

    private func appendMicrophone(_ sampleBuffer: CMSampleBuffer) {
        guard !closed else { return }
        guard sessionStart.isValid else {
            microphoneFormat = sampleBuffer.formatDescription
            if pendingFrame != nil {
                begin()
            }
            return
        }
        appendAudio(sampleBuffer, to: microphone)
    }

    private func appendAudio(_ sampleBuffer: CMSampleBuffer, to input: AVAssetWriterInput?) {
        guard
            !closed, let input, sessionStart.isValid, writer.status == .writing,
            sampleBuffer.presentationTimeStamp >= sessionStart,
            let buffer = retimed(sampleBuffer)
        else { return }
        let key = ObjectIdentifier(input)
        let time = buffer.presentationTimeStamp
        if let end = audioEnds[key], end - time > CMTime(value: 1, timescale: 1000) { return }
        guard input.isReadyForMoreMediaData, input.append(buffer) else { return }
        audioEnds[key] = buffer.duration.isNumeric ? time + buffer.duration : time
    }

    private func write(_ sample: CMSampleBuffer) {
        guard let video, writer.status == .writing, let frame = retimed(sample) else { return }
        let time = frame.presentationTimeStamp
        if lastVideoTime.isValid, time <= lastVideoTime { return }
        guard video.isReadyForMoreMediaData, video.append(frame) else { return }
        lastVideoTime = time
    }

    private func adjusted(_ time: CMTime) -> CMTime? {
        guard gapStart.isValid, time >= gapStart else { return time - skipped }
        guard gapEnd.isValid, time >= gapEnd else { return nil }
        return time - skipped - (gapEnd - gapStart)
    }

    private func retimed(_ buffer: CMSampleBuffer) -> CMSampleBuffer? {
        guard let time = adjusted(buffer.presentationTimeStamp) else { return nil }
        let shift = buffer.presentationTimeStamp - time
        guard shift > .zero else { return buffer }
        var count: CMItemCount = 0
        CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        guard count > 0 else { return nil }
        var timing = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
        CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: count, arrayToFill: &timing, entriesNeededOut: &count)
        for index in timing.indices {
            timing[index].presentationTimeStamp = timing[index].presentationTimeStamp - shift
            if timing[index].decodeTimeStamp.isValid {
                timing[index].decodeTimeStamp = timing[index].decodeTimeStamp - shift
            }
        }
        var copy: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: buffer, sampleTimingEntryCount: count, sampleTimingArray: &timing, sampleBufferOut: &copy)
        return copy
    }

    private func begin() {
        guard !closed, !sessionStart.isValid, let frame = pendingFrame else { return }
        pendingFrame = nil
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        video.expectsMediaDataInRealTime = true
        writer.add(video)
        self.video = video
        if capturesSystemAudio {
            systemAudio = audioInput(sampleRate: 48000, channels: 2)
        }
        if let description = microphoneFormat?.audioStreamBasicDescription {
            microphone = audioInput(sampleRate: description.mSampleRate, channels: Int(description.mChannelsPerFrame))
        }
        guard writer.startWriting() else {
            closed = true
            fail(writer.error ?? RecordingError.noFrames)
            firstFrameReady.fire()
            return
        }
        let time = frame.presentationTimeStamp
        writer.startSession(atSourceTime: time)
        sessionStart = time
        lock.lock()
        firstFrame = time.seconds
        lock.unlock()
        write(frame)
        firstFrameReady.fire()
    }

    private func audioInput(sampleRate: Double, channels: Int) -> AVAssetWriterInput? {
        let count = min(max(channels, 1), 2)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate >= 44100 ? sampleRate : 48000,
            AVNumberOfChannelsKey: count,
            AVEncoderBitRateKey: count == 2 ? 160_000 : 96_000
        ]
        guard writer.canApply(outputSettings: settings, forMediaType: .audio) else { return nil }
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        return input
    }

    private func fail(_ error: Error?) {
        lock.lock()
        if failure == nil {
            failure = error
        }
        lock.unlock()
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
