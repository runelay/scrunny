import AVFoundation
import AppKit
import CryptoKit
import UniformTypeIdentifiers

struct RecordingInput: @unchecked Sendable {
    let media: RecordingMedia
    let clicks: [MotionPoint]
    private let croppedCursor = CroppedCursorCache()
    let activity: [MotionPoint]
    let scrolls: [MotionPoint]
    let typingTimes: [Double]
    let cursor: CursorTrack?
    let pills: [KeystrokePill]

    init(media: RecordingMedia) {
        var moves: [MotionMove] = []
        var clicks: [MotionPoint] = []
        var strokes: [KeyStroke] = []
        var keyTimes: [Double] = []
        var scrolls: [MotionPoint] = []
        var kind = CursorKind.arrow
        for event in media.events?.events ?? [] where event.t.isFinite {
            switch event.type {
            case "move":
                if let x = event.x, let y = event.y {
                    kind = CursorKind(rawValue: event.cursor ?? "") ?? .arrow
                    moves.append(MotionMove(t: event.t, x: x, y: y, kind: kind))
                }
            case "down":
                if let x = event.x, let y = event.y {
                    clicks.append(MotionPoint(t: event.t, x: x, y: y, onTarget: kind == .pointingHand))
                }
            case "key":
                if let key = event.key, let keys = event.keys {
                    strokes.append(KeyStroke(t: event.t, key: key, keys: keys, modifiers: event.modifiers ?? []))
                }
            case "keytime":
                keyTimes.append(event.t)
            case "scroll":
                if let x = event.x, let y = event.y {
                    scrolls.append(MotionPoint(t: event.t, x: x, y: y))
                }
            default:
                break
            }
        }
        self.media = media
        self.clicks = clicks
        typingTimes = keyTimes.isEmpty ? strokes.map(\.t) : keyTimes
        let cursor = CursorTrack(moves: moves, clicks: clicks, duration: media.duration)
        self.cursor = cursor
        self.scrolls = scrolls
        activity = typingTimes.compactMap { time in
            cursor.map { track in
                let point = track.position(at: time, smooth: false)
                return MotionPoint(t: time, x: Double(point.x), y: Double(point.y))
            }
        }
        pills = media.events?.capturesKeystrokes == false ? [] : KeystrokePlanner.pills(strokes)
    }

    static func load(bundle: URL) async throws -> RecordingInput {
        let fallbackScale = LibraryDisk.standard.readMetadata(at: bundle)?.pixelScale ?? 2
        return RecordingInput(media: try await RecordingMedia.load(bundle: bundle, fallbackScale: fallbackScale))
    }

    static func layout(video: CGSize, pixelScale: Double, project: RecordingProject) -> RecordingLayout {
        let padding = project.frame.background.isNone ? 0 : project.frame.padding * pixelScale
        let crop = project.screenCrop ?? .full
        let cropped = CGSize(width: max(2, video.width * crop.width), height: max(2, video.height * crop.height))
        return RecordingLayout.make(video: cropped, padding: padding, ratio: project.aspect.ratio)
    }

    static func exportSize(layout: RecordingLayout, settings: ExportSettings) -> CGSize {
        var size = settings.format == .mp4
            ? layout.size(shortSide: Double(settings.resolution.rawValue))
            : layout.size(longSide: Double(settings.gifSize.rawValue))
        if max(size.width, size.height) > 4096 {
            size = layout.size(longSide: 4096)
        }
        return size
    }

    func autoZoomSegments() -> [ZoomSegment] {
        ZoomPlanner.segments(clicks: clicks, activity: activity, scrolls: scrolls, duration: media.duration)
    }

    var keyTimingMissing: Bool {
        typingTimes.isEmpty && media.events?.capturesKeyTiming == false
    }

    func autoSpeedSegments(for project: RecordingProject) -> [SpeedSegment] {
        guard !typingTimes.isEmpty else { return [] }
        let trim = project.trimRange(duration: media.duration)
        let outside = [TimeRange(start: 0, end: trim.start), TimeRange(start: trim.end, end: media.duration)].filter { $0.duration > 0 }
        return TypingPlanner.segments(
            keys: typingTimes,
            duration: media.duration,
            excluded: project.cuts + outside,
            zooms: project.zoomSegments ?? [],
            rate: project.speed.typingRate
        )
    }

    func prepared(_ project: RecordingProject) -> (project: RecordingProject, changed: Bool) {
        var project = project
        var changed = project.version != RecordingProject.currentVersion
        let stale = project.autoPlan < RecordingProject.autoPlanVersion
        if project.zoomSegments == nil || stale {
            let manual = (project.zoomSegments ?? []).filter { !$0.isAuto }
            let generated = project.autoZoom ? autoZoomSegments().filter { segment in !manual.contains { $0.range.overlaps(segment.range) } } : []
            project.zoomSegments = (manual + generated).sorted { $0.start < $1.start }
            changed = true
        }
        if project.speed.segments == nil || stale {
            let manual = (project.speed.segments ?? []).filter { !$0.isAuto }
            let generated = project.speed.autoTyping ? autoSpeedSegments(for: project).filter { segment in !manual.contains { $0.range.overlaps(segment.range) } } : []
            project.speed.segments = (manual + generated).sorted { $0.start < $1.start }
            changed = true
        }
        if stale {
            project.autoPlan = RecordingProject.autoPlanVersion
        }
        return (project, changed)
    }

    func layout(for project: RecordingProject) -> RecordingLayout {
        Self.layout(video: media.videoSize, pixelScale: media.pixelScale, project: project)
    }

    func timeMap(for project: RecordingProject) -> TimeMap {
        TimeMap(duration: media.duration, trim: project.trim, cuts: project.cuts, speeds: project.speed.segments ?? [])
    }

    func camera(for project: RecordingProject, layout: RecordingLayout) -> CameraTrack {
        CameraTrack(segments: project.zoomSegments ?? [], cursor: cursor(for: project), layout: layout, duration: media.duration)
    }

    func cursor(for project: RecordingProject) -> CursorTrack? {
        croppedCursor.track(cursor, crop: project.screenCrop, duration: media.duration)
    }

    func plan(
        project: RecordingProject,
        layout: RecordingLayout,
        timeMap: TimeMap,
        renderSize: CGSize,
        camera: CameraTrack,
        hasWebcam: Bool,
        bundle: URL
    ) -> RenderPlan {
        var plan = RenderPlan(
            project: project,
            layout: layout,
            renderSize: renderSize,
            pixelScale: media.pixelScale,
            timeMap: timeMap,
            cursor: cursor(for: project),
            camera: camera,
            pills: pills,
            showsWebcam: project.webcam.visible && hasWebcam,
            lut: project.webcam.grade.lutFile.flatMap { ColorLUTCache.shared.lut(at: bundle.appendingPathComponent($0)) },
            bundle: bundle
        )
        plan.webcamOffset = media.webcamOffset
        if project.webcam.tracksFace, hasWebcam {
            plan.faces = FaceTracker.cached(LibraryDisk.webcam(in: bundle))
        }
        return plan
    }
}

enum RecordingRender {
    static func revision(of capture: URL) -> String? {
        guard let project = try? Data(contentsOf: LibraryDisk.project(in: capture)) else { return nil }
        var hasher = SHA256()
        hasher.update(data: project)
        for file in [LibraryDisk.video(in: capture), LibraryDisk.events(in: capture), LibraryDisk.webcam(in: capture)] {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = values?.fileSize ?? -1
            let modified = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
            hasher.update(data: Data("\(file.lastPathComponent)|\(size)|\(modified)".utf8))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func format(of capture: URL) -> ExportFormat {
        let stored = try? Data(contentsOf: LibraryDisk.project(in: capture))
        return RecordingProject.decode(stored, defaultFrame: .fallback)?.export.format ?? .mp4
    }

    private static func records(in capture: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: LibraryDisk.exportRecord(in: capture)) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    static func freshExport(in capture: URL) -> URL? {
        guard let revision = revision(of: capture) else { return nil }
        let format = format(of: capture)
        let file = LibraryDisk.exported(in: capture, format: format)
        guard records(in: capture)[format.rawValue] == revision, FileManager.default.fileExists(atPath: file.path) else { return nil }
        return file
    }

    @MainActor
    static func write(
        _ composition: RecordingComposition,
        plan: RenderPlan,
        settings: ExportSettings,
        capture: URL,
        revision: String?,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> URL {
        let files = FileManager.default
        let temporary = files.temporaryDirectory
            .appendingPathComponent("ScrunnyExport-\(UUID().uuidString).\(settings.format.fileExtension)")
        do {
            switch settings.format {
            case .mp4:
                try await RecordingExporter.mp4(composition, plan: plan, fps: settings.fps, to: temporary, progress: progress)
            case .gif:
                try await RecordingExporter.gif(composition, plan: plan, fps: settings.gifFPS, to: temporary, progress: progress)
            }
            try Task.checkCancellation()
            let destination = LibraryDisk.exported(in: capture, format: settings.format)
            if files.fileExists(atPath: destination.path) {
                try files.removeItem(at: destination)
            }
            try files.moveItem(at: temporary, to: destination)
            var records = records(in: capture)
            records[settings.format.rawValue] = revision
            if let data = try? JSONEncoder().encode(records) {
                try? data.write(to: LibraryDisk.exportRecord(in: capture), options: .atomic)
            }
            return destination
        } catch {
            try? files.removeItem(at: temporary)
            throw error
        }
    }

    @MainActor
    static func render(bundle: URL, defaultFrame: FrameSettings, progress: @escaping @MainActor (Double) -> Void) async throws -> URL {
        let input = try await RecordingInput.load(bundle: bundle)
        let projectURL = LibraryDisk.project(in: bundle)
        let base = RecordingProject(frame: defaultFrame.background.isNone ? .fallback : defaultFrame)
        let decoded = RecordingProject.decode(try? Data(contentsOf: projectURL), defaultFrame: base.frame)
        let prepared = input.prepared(decoded ?? base)
        if decoded == nil || prepared.changed, let data = prepared.project.encoded() {
            try data.write(to: projectURL, options: .atomic)
        }
        let project = prepared.project
        let revision = revision(of: bundle)
        let map = input.timeMap(for: project)
        let composition = try RecordingComposition(
            media: input.media, timeMap: map, voiceovers: project.voiceovers, bundle: bundle,
            clicks: input.clicks.map(\.t), clickSound: ClickSounds.url(for: project.cursor)
        )
        let layout = input.layout(for: project)
        if project.webcam.tracksFace, composition.webcamID != nil {
            _ = await FaceTracker.load(LibraryDisk.webcam(in: bundle))
        }
        var plan = input.plan(
            project: project,
            layout: layout,
            timeMap: map,
            renderSize: RecordingInput.exportSize(layout: layout, settings: project.export),
            camera: input.camera(for: project, layout: layout),
            hasWebcam: composition.webcamID != nil,
            bundle: bundle
        )
        plan.highQuality = true
        return try await write(composition, plan: plan, settings: project.export, capture: bundle, revision: revision, progress: progress)
    }
}

@MainActor
final class RecordingDelivery {
    static let shared = RecordingDelivery()

    private var tasks: [String: Task<URL, Error>] = [:]
    private var listeners: [String: [(Double) -> Void]] = [:]

    func rendered(_ capture: URL, progress: ((Double) -> Void)? = nil) async throws -> URL {
        if let fresh = RecordingRender.freshExport(in: capture) {
            return fresh
        }
        let key = capture.path
        if let progress {
            listeners[key, default: []].append(progress)
        }
        if let task = tasks[key] {
            return try await task.value
        }
        let frame = Library.shared.defaultFrame
        let task = Task { @MainActor [weak self] () throws -> URL in
            defer {
                self?.tasks[key] = nil
                self?.listeners[key] = nil
            }
            return try await RecordingRender.render(bundle: capture, defaultFrame: frame) { value in
                self?.listeners[key]?.forEach { $0(value) }
            }
        }
        tasks[key] = task
        return try await task.value
    }

    func deliverable(_ capture: URL, name: String, progress: ((Double) -> Void)? = nil) async throws -> URL {
        let file = try await rendered(capture, progress: progress)
        guard let named = Exporter.namedFile(file, name: name) else { throw RecordingMediaError.exportFailed }
        return named
    }

    func freshDeliverable(_ capture: URL, name: String) -> URL? {
        RecordingRender.freshExport(in: capture).flatMap { Exporter.namedFile($0, name: name) }
    }
}

final class RecordingPromiseProvider: NSFilePromiseProvider, NSFilePromiseProviderDelegate {
    private let capture: URL
    private let name: String
    private let format: ExportFormat
    private let extra: [NSPasteboard.PasteboardType: String]
    private let onProgress: ((Double) -> Void)?
    private let onFinish: ((Bool) -> Void)?

    init(
        capture: URL,
        name: String,
        extra: [NSPasteboard.PasteboardType: String] = [:],
        onProgress: ((Double) -> Void)? = nil,
        onFinish: ((Bool) -> Void)? = nil
    ) {
        self.capture = capture
        self.name = name
        format = RecordingRender.format(of: capture)
        self.extra = extra
        self.onProgress = onProgress
        self.onFinish = onFinish
        super.init()
        fileType = (format == .mp4 ? UTType.mpeg4Movie : UTType.gif).identifier
        delegate = self
    }

    override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        Array(extra.keys) + super.writableTypes(for: pasteboard)
    }

    override func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions {
        extra[type] == nil ? super.writingOptions(forType: type, pasteboard: pasteboard) : []
    }

    override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        extra[type] ?? super.pasteboardPropertyList(forType: type)
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        "\(name).\(format.fileExtension)"
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping (Error?) -> Void) {
        let capture = capture
        let onProgress = onProgress
        let onFinish = onFinish
        Task { @MainActor in
            do {
                let file = try await RecordingDelivery.shared.rendered(capture, progress: onProgress)
                try FileManager.default.copyItem(at: file, to: url)
                onFinish?(true)
                completionHandler(nil)
            } catch {
                onFinish?(false)
                completionHandler(error)
            }
        }
    }
}
