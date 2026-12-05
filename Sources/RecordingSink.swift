import AVFoundation
import AppKit
import ScreenCaptureKit

final class RecordingSink: NSObject, SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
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
    private var pauses = PauseMap()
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
            guard !closed else { return }
            pauses.pause(at: host)
        }
    }

    func resume(at host: Double) {
        queue.async { [self] in pauses.resume(at: host) }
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
            let end = CMTime(seconds: pauses.end(at: HostClock.now), preferredTimescale: 1_000_000_000)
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

    private func retimed(_ buffer: CMSampleBuffer) -> CMSampleBuffer? {
        let source = buffer.presentationTimeStamp.seconds
        guard let time = pauses.adjusted(source) else { return nil }
        guard source - time > 0 else { return buffer }
        let shift = CMTime(seconds: source - time, preferredTimescale: 1_000_000_000)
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
