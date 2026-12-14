import AVFoundation
import AppKit
import CoreImage

enum VideoFiles {
    private final class Box: @unchecked Sendable {
        var image: CGImage?
    }

    static func firstFrame(_ url: URL, maxPixel: CGFloat, at seconds: Double = 0) -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        generator.generateCGImageAsynchronously(for: CMTime(seconds: max(0, seconds), preferredTimescale: 600)) { image, _, _ in
            box.image = image
            done.signal()
        }
        guard done.wait(timeout: .now() + 10) == .success else {
            generator.cancelAllCGImageGeneration()
            return nil
        }
        return box.image
    }

    static func duration(_ url: URL) async -> Double? {
        guard let time = try? await AVURLAsset(url: url).load(.duration), time.isNumeric else { return nil }
        return time.seconds
    }

    static func readableDuration(_ url: URL, timeout: Double) async -> Double? {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            if let value = await duration(url), value > 0 {
                return value
            }
            guard Date() < deadline else { return nil }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }
}

enum RecordingMediaError: LocalizedError {
    case missingVideo
    case renderFailed
    case exportFailed

    var errorDescription: String? {
        switch self {
        case .missingVideo: return L10n.tr("video.error.missing")
        case .renderFailed, .exportFailed: return L10n.tr("video.error.export")
        }
    }
}

struct RecordingMedia: @unchecked Sendable {
    struct Source {
        let asset: AVURLAsset
        let track: AVAssetTrack
        let range: CMTimeRange
    }

    let screen: Source
    let audio: [Source]
    let webcam: Source?
    let webcamOffset: Double
    let videoSize: CGSize
    let duration: Double
    let events: RecordingEventsFile?
    let pixelScale: Double

    static func load(bundle: URL, fallbackScale: Double) async throws -> RecordingMedia {
        let asset = AVURLAsset(url: LibraryDisk.video(in: bundle))
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw RecordingMediaError.missingVideo }
        let (size, range) = try await track.load(.naturalSize, .timeRange)
        guard size.width > 1, size.height > 1, range.duration.seconds > 0 else { throw RecordingMediaError.missingVideo }
        var audio: [Source] = []
        for source in (try? await asset.loadTracks(withMediaType: .audio)) ?? [] {
            if let range = try? await source.load(.timeRange), range.duration.seconds > 0 {
                audio.append(Source(asset: asset, track: source, range: range))
            }
        }
        let events = (try? Data(contentsOf: LibraryDisk.events(in: bundle))).flatMap { try? JSONDecoder().decode(RecordingEventsFile.self, from: $0) }
        var webcam: Source?
        let webcamURL = LibraryDisk.webcam(in: bundle)
        if FileManager.default.fileExists(atPath: webcamURL.path) {
            let webcamAsset = AVURLAsset(url: webcamURL)
            if let webcamTrack = try? await webcamAsset.loadTracks(withMediaType: .video).first,
               let webcamRange = try? await webcamTrack.load(.timeRange), webcamRange.duration.seconds > 0 {
                webcam = Source(asset: webcamAsset, track: webcamTrack, range: webcamRange)
            }
        }
        let offset = events.map {
            WebcamAlignment.offset(
                webcamStart: $0.webcamStartHostTime,
                firstFrame: $0.firstFrameHostTime,
                recordingStart: $0.recordingStartHostTime,
                logStart: $0.logStartHostTime
            )
        } ?? 0
        let scale = events?.pixelScale ?? fallbackScale
        return RecordingMedia(
            screen: Source(asset: asset, track: track, range: range),
            audio: audio,
            webcam: webcam,
            webcamOffset: offset,
            videoSize: size,
            duration: range.duration.seconds,
            events: events,
            pixelScale: scale.isFinite ? min(max(scale, 1), 4) : 2
        )
    }
}

final class RecordingComposition: @unchecked Sendable {
    let asset: AVMutableComposition
    let screenID: CMPersistentTrackID
    let webcamID: CMPersistentTrackID?
    let duration: CMTime
    private let voices: [AVURLAsset]

    init(
        media: RecordingMedia,
        timeMap: TimeMap,
        voiceovers: [VoiceoverClip] = [],
        bundle: URL? = nil,
        clicks: [Double] = [],
        clickSound: URL? = nil
    ) throws {
        let composition = AVMutableComposition()
        guard let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw RecordingMediaError.missingVideo
        }
        let audio = media.audio.compactMap { source in
            composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid).map { ($0, source) }
        }
        let webcam = media.webcam == nil ? nil : composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        let screen = media.screen
        var cursor = CMTime.zero
        var webcamFilled = false
        var audioFilled = Set<CMPersistentTrackID>()
        for piece in timeMap.pieces {
            let wanted = CMTimeRange(start: screen.range.start + Self.time(piece.start), duration: Self.time(piece.end - piece.start))
            let range = wanted.intersection(screen.range)
            guard range.duration > Self.time(1.0 / 240) else { continue }
            try video.insertTimeRange(range, of: screen.track, at: cursor)
            for (track, source) in audio {
                let part = range.intersection(source.range)
                guard part.duration > Self.time(1.0 / 240) else { continue }
                if (try? track.insertTimeRange(part, of: source.track, at: cursor + (part.start - range.start))) != nil {
                    audioFilled.insert(track.trackID)
                }
            }
            if let webcam, let source = media.webcam,
               Self.insertWebcam(source, into: webcam, screenRange: range, screenStart: screen.range.start, offset: media.webcamOffset, at: cursor) {
                webcamFilled = true
            }
            if abs(piece.rate - 1) > 0.001 {
                let scaled = Self.time(range.duration.seconds / piece.rate)
                composition.scaleTimeRange(CMTimeRange(start: cursor, duration: range.duration), toDuration: scaled)
                cursor = cursor + scaled
            } else {
                cursor = cursor + range.duration
            }
        }
        guard cursor > .zero else { throw RecordingMediaError.missingVideo }
        for (track, _) in audio where !audioFilled.contains(track.trackID) {
            composition.removeTrack(track)
        }
        if let webcam, !webcamFilled {
            composition.removeTrack(webcam)
        }
        var voices: [AVURLAsset] = []
        if let bundle {
            for clip in voiceovers where VoiceoverClip.isSafeName(clip.file) {
                let source = AVURLAsset(url: bundle.appendingPathComponent(clip.file))
                guard let track = source.tracks(withMediaType: .audio).first else { continue }
                let at = Self.time(timeMap.output(at: clip.start))
                let room = cursor - at
                guard room > Self.time(0.05) else { continue }
                let range = CMTimeRange(start: Self.time(clip.offset), duration: CMTimeMinimum(Self.time(clip.duration), room))
                    .intersection(track.timeRange)
                guard range.duration > .zero,
                      let target = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
                else { continue }
                if (try? target.insertTimeRange(range, of: track, at: at)) != nil {
                    voices.append(source)
                } else {
                    composition.removeTrack(target)
                }
            }
        }
        if let clickSound, !clicks.isEmpty {
            let source = AVURLAsset(url: clickSound)
            if let track = source.tracks(withMediaType: .audio).first,
               let target = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let length = track.timeRange.duration
                let times = clicks
                    .filter { at in timeMap.pieces.contains { at >= $0.start && at < $0.end } }
                    .map { timeMap.output(at: $0) }
                    .sorted()
                var placed = false
                for (index, at) in times.enumerated() {
                    let start = Self.time(at)
                    let limit = index + 1 < times.count ? Self.time(times[index + 1]) : cursor
                    let duration = CMTimeMinimum(length, limit - start)
                    guard duration > Self.time(0.01) else { continue }
                    if (try? target.insertTimeRange(CMTimeRange(start: track.timeRange.start, duration: duration), of: track, at: start)) != nil {
                        placed = true
                    }
                }
                if placed {
                    voices.append(source)
                } else {
                    composition.removeTrack(target)
                }
            }
        }
        self.voices = voices
        asset = composition
        screenID = video.trackID
        webcamID = webcamFilled ? webcam?.trackID : nil
        duration = cursor
    }

    static func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 60000)
    }

    private static func insertWebcam(
        _ source: RecordingMedia.Source,
        into track: AVMutableCompositionTrack,
        screenRange: CMTimeRange,
        screenStart: CMTime,
        offset: Double,
        at cursor: CMTime
    ) -> Bool {
        let start = (screenRange.start - screenStart).seconds
        let segments = WebcamAlignment.segments(
            start: start,
            end: start + screenRange.duration.seconds,
            offset: offset,
            duration: source.range.duration.seconds
        )
        let still = CMTimeMinimum(time(1.0 / 30), source.range.duration)
        var filled = false
        for segment in segments {
            let at = cursor + time(segment.at)
            let span = time(segment.duration)
            switch segment.kind {
            case .media:
                let part = CMTimeRange(start: source.range.start + time(segment.source), duration: span).intersection(source.range)
                guard part.duration > .zero, (try? track.insertTimeRange(part, of: source.track, at: at)) != nil else { continue }
            case .holdFirst, .holdLast:
                let from = segment.kind == .holdFirst ? source.range.start : source.range.end - still
                guard (try? track.insertTimeRange(CMTimeRange(start: from, duration: still), of: source.track, at: at)) != nil else { continue }
                track.scaleTimeRange(CMTimeRange(start: at, duration: still), toDuration: span)
            }
            filled = true
        }
        return filled
    }

    func videoComposition(plan: RenderPlan, fps: Int) -> AVMutableVideoComposition {
        let composition = AVMutableVideoComposition()
        composition.customVideoCompositorClass = RecordingCompositor.self
        composition.renderSize = plan.renderSize
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, fps)))
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        composition.instructions = [
            RecordingInstruction(timeRange: CMTimeRange(start: .zero, duration: duration), plan: plan, screenID: screenID, webcamID: webcamID)
        ]
        return composition
    }
}

final class RecordingInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let plan: RenderPlan
    let screenID: CMPersistentTrackID
    let webcamID: CMPersistentTrackID?

    init(timeRange: CMTimeRange, plan: RenderPlan, screenID: CMPersistentTrackID, webcamID: CMPersistentTrackID?) {
        self.timeRange = timeRange
        self.plan = plan
        self.screenID = screenID
        self.webcamID = webcamID
        requiredSourceTrackIDs = ([screenID] + (webcamID.map { [$0] } ?? [])).map { NSNumber(value: $0) }
        super.init()
    }
}

final class RecordingCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    private static let attributes: [String: any Sendable] = [
        kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
        kCVPixelBufferIOSurfacePropertiesKey as String: [String: Int]()
    ]
    static let videoColorAttachments: [String: String] = [
        kCVImageBufferColorPrimariesKey as String: kCVImageBufferColorPrimaries_ITU_R_709_2 as String,
        kCVImageBufferTransferFunctionKey as String: kCVImageBufferTransferFunction_ITU_R_709_2 as String,
        kCVImageBufferYCbCrMatrixKey as String: kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String
    ]
    private static let outputSpace = CVImageBufferCreateColorSpaceFromAttachments(videoColorAttachments as CFDictionary)?.takeRetainedValue()
        ?? RecordingRenderer.colorSpace

    private let queue = DispatchQueue(label: "com.andersonbr.scrunny.compositor", qos: .userInitiated)
    private let context = CIContext(options: [.cacheIntermediates: false, .name: "ScrunnyCompositor"])
    private let lock = NSLock()
    private var generation = 0

    var sourcePixelBufferAttributes: [String: any Sendable]? { Self.attributes }
    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] { Self.attributes }

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        lock.lock()
        let started = generation
        lock.unlock()
        queue.async { [self] in
            lock.lock()
            let cancelled = started != generation
            lock.unlock()
            if cancelled {
                request.finishCancelledRequest()
                return
            }
            autoreleasepool { render(request) }
        }
    }

    func cancelAllPendingVideoCompositionRequests() {
        lock.lock()
        generation += 1
        lock.unlock()
    }

    private func render(_ request: AVAsynchronousVideoCompositionRequest) {
        guard
            let instruction = request.videoCompositionInstruction as? RecordingInstruction,
            let output = request.renderContext.newPixelBuffer()
        else {
            request.finish(with: RecordingMediaError.renderFailed)
            return
        }
        let plan = instruction.plan
        let screen = request.sourceFrame(byTrackID: instruction.screenID).map { CIImage(cvPixelBuffer: $0) }
        let webcam = instruction.webcamID.flatMap { request.sourceFrame(byTrackID: $0) }.map { CIImage(cvPixelBuffer: $0) }
        let composed = request.compositionTime.seconds
        let time = plan.timeMap.source(at: composed)
        var image = RecordingRenderer.render(time: time, rate: plan.timeMap.rate(at: composed), screen: screen, webcam: webcam, plan: plan)
        let width = CGFloat(CVPixelBufferGetWidth(output))
        let height = CGFloat(CVPixelBufferGetHeight(output))
        if abs(width - plan.renderSize.width) > 0.5 || abs(height - plan.renderSize.height) > 0.5 {
            image = image.transformed(by: CGAffineTransform(scaleX: width / plan.renderSize.width, y: height / plan.renderSize.height), highQualityDownsample: true)
        }
        CVBufferSetAttachments(output, Self.videoColorAttachments as CFDictionary, .shouldPropagate)
        context.render(image, to: output, bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: Self.outputSpace)
        request.finish(withComposedVideoFrame: output)
    }
}
