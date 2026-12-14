import AVFoundation
import AppKit
import SwiftUI

@MainActor
final class PlaybackClock: ObservableObject {
    @Published var time: Double = 0
}

enum TimelineSelection: Equatable {
    case zoom(UUID)
    case speed(UUID)
    case clip(TimeRange)
    case voice(UUID)
    case layout(UUID)
    case mask(UUID)
}

struct TimelineClip: Identifiable, Equatable {
    let range: TimeRange
    let isCut: Bool

    var id: String { "\(range.start)-\(range.end)" }
}

enum ExportPhase: Equatable {
    case idle
    case running(Double)
    case finished(URL)
    case failed(String)
}

enum ExportAction: Equatable {
    case copy
    case link
    case save(URL)
}

enum ZoomEdge {
    case leading, trailing
}

@MainActor
final class RecordingEditorModel: ObservableObject {
    enum Phase: Equatable {
        case loading, ready, failed(String)
    }

    private struct CameraKey: Equatable {
        let segments: [ZoomSegment]
        let layout: RecordingLayout
        let crop: CropRect?
    }

    static let previewLongSide = 1600.0
    static let previewRate = 60

    @Published private(set) var phase: Phase = .loading
    @Published var project: RecordingProject {
        didSet {
            guard project != oldValue else { return }
            if let segments = refreshedAutoSpeed(from: oldValue) {
                project.speed.segments = segments
            }
            projectChanged(from: oldValue)
        }
    }
    @Published var selection: TimelineSelection?
    @Published private(set) var thumbnails: [CGImage] = []
    @Published private(set) var isPlaying = false
    @Published private(set) var exportPhase: ExportPhase = .idle
    @Published var showsExport = false
    @Published var showsCloseDialog = false
    @Published var splitMode = false
    @Published private(set) var exportAction: ExportAction = .copy
    @Published private(set) var isUploading = false
    @Published var showsVoiceover = false
    @Published private(set) var isRecordingVoiceover = false

    let voiceRecorder = VoiceoverRecorder()
    @Published private(set) var voiceStart: Double?
    private(set) var voiceLead: Double?
    private var voiceOrigin: Double?

    let clock = PlaybackClock()
    let player = AVPlayer()
    var captureURL: URL

    private(set) var media: RecordingMedia?
    private(set) var timeMap = TimeMap(duration: 0, trim: nil, cuts: [])
    private var input: RecordingInput?
    private var composition: RecordingComposition?
    private var camera: (key: CameraKey, track: CameraTrack)?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var saveTask: Task<Void, Never>?
    private var rebuildTask: Task<Void, Never>?
    static let playbackRates: [Float] = [0.5, 1, 1.5, 2]
    @Published var playbackRate: Float = 1 {
        didSet {
            player.defaultRate = playbackRate
            if isPlaying, !isRecordingVoiceover {
                player.rate = playbackRate
            }
        }
    }
    @Published private(set) var isTrackingFace = false
    private var exportTask: Task<Void, Never>?
    private(set) var exportStarted = Date()
    private var refreshQueued = false
    private var seekTarget: Double?
    private var isSeeking = false
    private var undoStack: [RecordingProject] = []
    private var redoStack: [RecordingProject] = []
    private var lastEdit = Date.distantPast
    private var applyingHistory = false
    private var isClosed = false

    init(capture: URL) {
        captureURL = capture
        let frame = Library.shared.defaultFrame
        project = RecordingProject(frame: frame.background.isNone ? .fallback : frame)
        player.actionAtItemEnd = .pause
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.playerAdvanced(time.seconds) }
        }
        Task { await load() }
    }

    var name: String { captureURL.deletingPathExtension().lastPathComponent }
    var duration: Double { media?.duration ?? 0 }
    var hasWebcam: Bool { composition?.webcamID != nil }
    var hasKeystrokes: Bool { !(input?.pills.isEmpty ?? true) }
    var hasCursor: Bool { input?.cursor != nil }
    var outputDuration: Double { timeMap.duration }
    var segments: [ZoomSegment] { project.zoomSegments ?? [] }
    var speedSegments: [SpeedSegment] { project.speed.segments ?? [] }
    var hasTypingData: Bool { !(input?.typingTimes.isEmpty ?? true) }
    var typingNotice: String {
        input?.keyTimingMissing == true ? L10n.tr("video.speed.no_access") : L10n.tr("video.speed.no_events")
    }

    var screenAspect: CGFloat {
        guard let size = media?.videoSize, size.height > 0 else { return 16.0 / 9 }
        return size.width / size.height
    }

    var canvasAspect: CGSize {
        guard media != nil else { return CGSize(width: 16, height: 9) }
        return layout.canvas
    }

    var layout: RecordingLayout {
        RecordingInput.layout(video: media?.videoSize ?? CGSize(width: 1600, height: 900), pixelScale: media?.pixelScale ?? 2, project: project)
    }

    var selectedZoom: ZoomSegment? {
        guard case .zoom(let id) = selection else { return nil }
        return segments.first { $0.id == id }
    }

    var selectedSpeed: SpeedSegment? {
        guard case .speed(let id) = selection else { return nil }
        return speedSegments.first { $0.id == id }
    }

    var clips: [TimelineClip] {
        let trim = project.trimRange(duration: duration)
        var points = [trim.start]
        for split in project.splits.sorted() where split > trim.start + 0.05 && split < trim.end - 0.05 {
            if let last = points.last, split - last > 0.05 {
                points.append(split)
            }
        }
        points.append(trim.end)
        return zip(points, points.dropFirst()).map { start, end in
            let range = TimeRange(start: start, end: end)
            return TimelineClip(range: range, isCut: project.cuts.contains { $0.contains(range.middle) })
        }
    }

    private func load() async {
        do {
            let input = try await RecordingInput.load(bundle: captureURL)
            guard !isClosed else { return }
            let media = input.media
            self.media = media
            self.input = input
            let stored = try? Data(contentsOf: LibraryDisk.project(in: captureURL))
            let loaded = input.prepared(RecordingProject.decode(stored, defaultFrame: project.frame) ?? project)
            let needsSave = loaded.changed
            project = loaded.project
            timeMap = makeTimeMap(media)
            try rebuildPlayer(keeping: timeMap.source(at: 0))
            phase = .ready
            loadFaceTrack()
            if needsSave {
                save()
            }
            loadThumbnails()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func autoSegments() -> [ZoomSegment] {
        input?.autoZoomSegments() ?? []
    }

    private func autoSpeedSegments(for project: RecordingProject) -> [SpeedSegment] {
        input?.autoSpeedSegments(for: project) ?? []
    }

    private func mergedSpeedSegments(for project: RecordingProject) -> [SpeedSegment] {
        let manual = (project.speed.segments ?? []).filter { !$0.isAuto }
        guard project.speed.autoTyping else { return manual }
        let generated = autoSpeedSegments(for: project).filter { generated in !manual.contains { $0.range.overlaps(generated.range) } }
        return (manual + generated).sorted { $0.start < $1.start }
    }

    private func refreshedAutoSpeed(from old: RecordingProject) -> [SpeedSegment]? {
        guard phase == .ready, !applyingHistory, project.speed.autoTyping,
              old.trim != project.trim || old.cuts != project.cuts
        else { return nil }
        let segments = mergedSpeedSegments(for: project)
        return segments == speedSegments ? nil : segments
    }

    private func makeTimeMap(_ media: RecordingMedia) -> TimeMap {
        TimeMap(duration: media.duration, trim: project.trim, cuts: project.cuts, speeds: speedSegments)
    }

    private func projectChanged(from old: RecordingProject) {
        guard phase == .ready else { return }
        scheduleSave()
        var comparable = old
        comparable.export = project.export
        guard comparable != project else { return }
        recordHistory(old)
        if project.webcam.tracksFace, !old.webcam.tracksFace {
            loadFaceTrack()
        }
        if old.trim != project.trim || old.cuts != project.cuts || old.speed.segments != project.speed.segments || old.voiceovers != project.voiceovers || old.cursor.clickSound != project.cursor.clickSound || old.cursor.clickVolume != project.cursor.clickVolume {
            scheduleRebuild()
        } else {
            queueRefresh()
        }
    }

    private func recordHistory(_ old: RecordingProject) {
        guard !applyingHistory else { return }
        let now = Date()
        if now.timeIntervalSince(lastEdit) > 0.6 {
            undoStack.append(old)
            if undoStack.count > 100 {
                undoStack.removeFirst()
            }
        }
        lastEdit = now
        redoStack.removeAll()
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(project)
        restore(previous)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(project)
        restore(next)
    }

    private func restore(_ snapshot: RecordingProject) {
        var snapshot = snapshot
        snapshot.export = project.export
        applyingHistory = true
        project = snapshot
        applyingHistory = false
        lastEdit = .distantPast
        if case .zoom(let id) = selection, !segments.contains(where: { $0.id == id }) {
            selection = nil
        } else if case .speed(let id) = selection, !speedSegments.contains(where: { $0.id == id }) {
            selection = nil
        } else if case .clip(let range) = selection, !clips.contains(where: { $0.range == range }) {
            selection = nil
        } else if case .voice(let id) = selection, !project.voiceovers.contains(where: { $0.id == id }) {
            selection = nil
        } else if case .layout(let id) = selection, !project.layouts.contains(where: { $0.id == id }) {
            selection = nil
        } else if case .mask(let id) = selection, !project.masks.contains(where: { $0.id == id }) {
            selection = nil
        }
    }

    func makePlan(renderSize: CGSize? = nil) -> RenderPlan? {
        guard let input else { return nil }
        let layout = layout
        return input.plan(
            project: project,
            layout: layout,
            timeMap: timeMap,
            renderSize: renderSize ?? layout.size(longSide: Self.previewLongSide),
            camera: cameraTrack(layout: layout),
            hasWebcam: composition?.webcamID != nil,
            bundle: captureURL
        )
    }

    private func cameraTrack(layout: RecordingLayout) -> CameraTrack {
        let key = CameraKey(segments: segments, layout: layout, crop: project.screenCrop)
        if let camera, camera.key == key {
            return camera.track
        }
        let track = CameraTrack(segments: segments, cursor: input?.cursor(for: project), layout: layout, duration: duration)
        camera = (key, track)
        return track
    }

    func loadFaceTrack() {
        guard project.webcam.tracksFace, !isTrackingFace else { return }
        let url = LibraryDisk.webcam(in: captureURL)
        guard FileManager.default.fileExists(atPath: url.path), FaceTracker.cached(url) == nil else { return }
        isTrackingFace = true
        Task { [weak self] in
            _ = await FaceTracker.load(url)
            guard let self else { return }
            self.isTrackingFace = false
            self.queueRefresh()
        }
    }

    private func queueRefresh() {
        guard !refreshQueued else { return }
        refreshQueued = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refreshQueued = false
                self.refresh()
            }
        }
    }

    private func refresh() {
        guard let composition, let item = player.currentItem, let plan = makePlan() else { return }
        item.videoComposition = composition.videoComposition(plan: plan, fps: Self.previewRate)
        if !isPlaying {
            enqueueSeek(timeMap.output(at: clock.time))
        }
    }

    private func scheduleRebuild() {
        rebuildTask?.cancel()
        rebuildTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled, let self else { return }
            try? rebuildPlayer(keeping: clock.time)
        }
    }

    private func rebuildPlayer(keeping source: Double) throws {
        guard let media else { return }
        let map = makeTimeMap(media)
        let composition = try RecordingComposition(
            media: media, timeMap: map, voiceovers: project.voiceovers, bundle: captureURL,
            clicks: input?.clicks.map(\.t) ?? [], clickSound: ClickSounds.url(for: project.cursor)
        )
        timeMap = map
        self.composition = composition
        let item = AVPlayerItem(asset: composition.asset)
        item.audioTimePitchAlgorithm = .spectral
        if let plan = makePlan() {
            item.videoComposition = composition.videoComposition(plan: plan, fps: Self.previewRate)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.playbackEnded() }
        }
        let wasPlaying = isPlaying
        player.replaceCurrentItem(with: item)
        seek(toSource: source)
        if wasPlaying {
            player.play()
        }
    }

    private func playerAdvanced(_ output: Double) {
        guard isPlaying, !isSeeking, seekTarget == nil else { return }
        clock.time = timeMap.source(at: output)
        measureVoiceLead()
    }

    private func measureVoiceLead() {
        guard isRecordingVoiceover, let origin = voiceOrigin else { return }
        let played = player.currentTime().seconds - origin
        guard played > 0.02, played < 1 else { return }
        voiceLead = max(voiceLead ?? 0, voiceRecorder.recordedSeconds - played)
    }

    private func playbackEnded() {
        stopVoiceover()
        isPlaying = false
        clock.time = timeMap.source(at: timeMap.duration)
    }

    func togglePlay() {
        guard phase == .ready else { return }
        if isPlaying {
            stopVoiceover()
            player.pause()
            isPlaying = false
            return
        }
        if timeMap.output(at: clock.time) >= timeMap.duration - 0.05 {
            seek(toSource: timeMap.source(at: 0))
        }
        player.play()
        isPlaying = true
    }

    func pause() {
        stopVoiceover()
        guard isPlaying else { return }
        player.pause()
        isPlaying = false
    }

    func seek(toSource time: Double) {
        let output = min(max(0, timeMap.output(at: time)), timeMap.duration)
        clock.time = timeMap.source(at: output)
        enqueueSeek(output)
    }

    func step(frames: Int) {
        pause()
        seek(toSource: timeMap.source(at: timeMap.output(at: clock.time) + Double(frames) / 60))
    }

    private func enqueueSeek(_ output: Double) {
        seekTarget = output
        guard !isSeeking else { return }
        performSeek()
    }

    private func performSeek() {
        guard let target = seekTarget else { return }
        seekTarget = nil
        isSeeking = true
        player.seek(to: CMTime(seconds: target, preferredTimescale: 60000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isSeeking = false
                    self.performSeek()
                }
            }
        }
    }

    private func loadThumbnails() {
        let url = LibraryDisk.video(in: captureURL)
        let duration = duration
        Task { [weak self] in
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 320, height: 320)
            generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 4)
            generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 4)
            let count = 18
            var images: [CGImage] = []
            for index in 0..<count {
                let time = CMTime(seconds: duration * (Double(index) + 0.5) / Double(count), preferredTimescale: 600)
                if let image = try? await generator.image(at: time).image {
                    images.append(image)
                }
            }
            self?.thumbnails = images
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        saveTask?.cancel()
        saveTask = nil
        guard phase == .ready, FileManager.default.fileExists(atPath: captureURL.path), let data = project.encoded() else { return }
        try? data.write(to: LibraryDisk.project(in: captureURL), options: .atomic)
    }

    func close() {
        save()
        isClosed = true
        stopVoiceover()
        voiceRecorder.shutdown()
        cancelExport()
        player.pause()
        player.replaceCurrentItem(with: nil)
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
    }

    func setAutoZoom(_ enabled: Bool) {
        var next = project
        var kept = segments.filter { !$0.isAuto }
        if enabled {
            kept += autoSegments().filter { generated in !kept.contains { $0.range.overlaps(generated.range) } }
        }
        next.autoZoom = enabled
        next.zoomSegments = kept.sorted { $0.start < $1.start }
        if case .zoom(let id) = selection, !kept.contains(where: { $0.id == id }) {
            selection = nil
        }
        project = next
    }

    func addZoom(at time: Double? = nil) {
        let time = time ?? clock.time
        if let inside = segments.first(where: { $0.range.contains(time) }) {
            selection = .zoom(inside.id)
            return
        }
        var lower = 0.0
        var upper = duration
        for segment in segments.sorted(by: { $0.start < $1.start }) {
            if segment.end <= time {
                lower = max(lower, segment.end)
            } else if segment.start >= time {
                upper = min(upper, segment.start)
                break
            }
        }
        let length = min(3, upper - lower)
        guard length >= ZoomSegment.minimumDuration else { return }
        let start = min(max(lower, time - 0.4), upper - length)
        let segment = ZoomSegment(start: start, end: start + length)
        project.zoomSegments = (segments + [segment]).sorted { $0.start < $1.start }
        selection = .zoom(segment.id)
    }

    private func neighborBounds(of index: Int, in list: [TimeRange]) -> (lower: Double, upper: Double) {
        let current = list[index]
        var lower = 0.0
        var upper = duration
        for (offset, other) in list.enumerated() where offset != index {
            if other.end <= current.start + 0.0001 {
                lower = max(lower, other.end)
            } else if other.start >= current.end - 0.0001 {
                upper = min(upper, other.start)
            }
        }
        return (lower, upper)
    }

    func moveZoom(_ id: UUID, start: Double) {
        var list = segments
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        let bounds = neighborBounds(of: index, in: list.map(\.range))
        let length = list[index].end - list[index].start
        let clamped = min(max(bounds.lower, start), bounds.upper - length)
        list[index].start = clamped
        list[index].end = clamped + length
        list[index].isAuto = false
        project.zoomSegments = list
    }

    func resizeZoom(_ id: UUID, edge: ZoomEdge, to time: Double) {
        var list = segments
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        let bounds = neighborBounds(of: index, in: list.map(\.range))
        switch edge {
        case .leading:
            list[index].start = min(max(bounds.lower, time), list[index].end - ZoomSegment.minimumDuration)
        case .trailing:
            list[index].end = max(min(bounds.upper, time), list[index].start + ZoomSegment.minimumDuration)
        }
        list[index].isAuto = false
        project.zoomSegments = list
    }

    func setZoomScale(_ id: UUID, scale: Double) {
        var list = segments
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        list[index].scale = min(max(scale, ZoomSegment.scaleRange.lowerBound), ZoomSegment.scaleRange.upperBound)
        list[index].isAuto = false
        project.zoomSegments = list
    }

    private func updateZoom(_ id: UUID, _ change: (inout ZoomSegment) -> Void) {
        var list = segments
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[index])
        list[index].isAuto = false
        project.zoomSegments = list
    }

    func setZoomStyle(_ id: UUID, style: ZoomStyle) {
        updateZoom(id) { $0.style = style }
    }

    func setLoupeSize(_ id: UUID, size: Double) {
        updateZoom(id) { $0.loupeSize = min(max(size, ZoomSegment.loupeSizeRange.lowerBound), ZoomSegment.loupeSizeRange.upperBound) }
    }

    func setZoomFocus(_ id: UUID, focus: ZoomFocus?) {
        updateZoom(id) { segment in
            segment.focus = focus.map { ZoomFocus(x: min(max($0.x, 0), 1), y: min(max($0.y, 0), 1)) }
        }
    }

    func suggestedFocus(for segment: ZoomSegment) -> ZoomFocus {
        guard let cursor = input?.cursor(for: project) else { return ZoomFocus(x: 0.5, y: 0.5) }
        let point = cursor.position(at: segment.start + min(0.6, (segment.end - segment.start) / 2), smooth: true)
        return ZoomFocus(x: min(max(Double(point.x), 0), 1), y: min(max(Double(point.y), 0), 1))
    }

    func thumbnail(at time: Double) -> CGImage? {
        guard !thumbnails.isEmpty, duration > 0 else { return nil }
        let index = Int(time / duration * Double(thumbnails.count))
        let image = thumbnails[min(max(index, 0), thumbnails.count - 1)]
        guard let crop = project.screenCrop, !crop.isFull else { return image }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let area = CGRect(x: crop.x * bounds.width, y: crop.y * bounds.height, width: crop.width * bounds.width, height: crop.height * bounds.height)
        return image.cropping(to: area.integral.intersection(bounds)) ?? image
    }

    func deleteZoom(_ id: UUID) {
        project.zoomSegments = segments.filter { $0.id != id }
        if selection == .zoom(id) {
            selection = nil
        }
    }

    func setAutoTyping(_ enabled: Bool) {
        var next = project
        next.speed.autoTyping = enabled
        next.speed.segments = mergedSpeedSegments(for: next)
        if case .speed(let id) = selection, !(next.speed.segments ?? []).contains(where: { $0.id == id }) {
            selection = nil
        }
        project = next
    }

    func setTypingRate(_ rate: Double) {
        var next = project
        next.speed.typingRate = min(max(rate, SpeedSettings.typingRange.lowerBound), SpeedSettings.typingRange.upperBound)
        next.speed.segments = speedSegments.map { segment in
            var segment = segment
            if segment.isAuto {
                segment.rate = SpeedSegment.clamp(next.speed.typingRate)
            }
            return segment
        }
        project = next
    }

    func addSpeed(at time: Double? = nil) {
        let time = time ?? clock.time
        if let inside = speedSegments.first(where: { $0.range.contains(time) }) {
            selection = .speed(inside.id)
            return
        }
        let trim = project.trimRange(duration: duration)
        var lower = trim.start
        var upper = trim.end
        for segment in speedSegments.sorted(by: { $0.start < $1.start }) {
            if segment.end <= time {
                lower = max(lower, segment.end)
            } else if segment.start >= time {
                upper = min(upper, segment.start)
                break
            }
        }
        let length = min(3, upper - lower)
        guard length >= SpeedSegment.minimumDuration, time >= lower, time <= upper else { return }
        let start = min(max(lower, time - 0.4), upper - length)
        let segment = SpeedSegment(start: start, end: start + length, rate: project.speed.typingRate)
        project.speed.segments = (speedSegments + [segment]).sorted { $0.start < $1.start }
        selection = .speed(segment.id)
    }

    func moveSpeed(_ id: UUID, start: Double) {
        var list = speedSegments
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        let bounds = neighborBounds(of: index, in: list.map(\.range))
        let length = list[index].end - list[index].start
        let clamped = min(max(bounds.lower, start), bounds.upper - length)
        list[index].start = clamped
        list[index].end = clamped + length
        list[index].isAuto = false
        project.speed.segments = list
    }

    func resizeSpeed(_ id: UUID, edge: ZoomEdge, to time: Double) {
        var list = speedSegments
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        let bounds = neighborBounds(of: index, in: list.map(\.range))
        switch edge {
        case .leading:
            list[index].start = min(max(bounds.lower, time), list[index].end - SpeedSegment.minimumDuration)
        case .trailing:
            list[index].end = max(min(bounds.upper, time), list[index].start + SpeedSegment.minimumDuration)
        }
        list[index].isAuto = false
        project.speed.segments = list
    }

    func setSpeedRate(_ id: UUID, rate: Double) {
        var list = speedSegments
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        list[index].rate = SpeedSegment.clamp(rate)
        list[index].isAuto = false
        project.speed.segments = list
    }

    func deleteSpeed(_ id: UUID) {
        project.speed.segments = speedSegments.filter { $0.id != id }
        if selection == .speed(id) {
            selection = nil
        }
    }

    func startVoiceover() {
        guard phase == .ready, !isRecordingVoiceover, voiceRecorder.canRecord else { return }
        pause()
        if timeMap.output(at: clock.time) >= timeMap.duration - 0.3 {
            seek(toSource: timeMap.source(at: 0))
        }
        let url = captureURL.appendingPathComponent("voiceover-\(UUID().uuidString).m4a")
        voiceRecorder.onStarted = { [weak self] in self?.voiceoverBegan() }
        voiceRecorder.onFinished = { [weak self] url, finished in self?.voiceoverEnded(url, finished: finished) }
        voiceStart = nil
        guard voiceRecorder.record(to: url) else { return }
        isRecordingVoiceover = true
        showsVoiceover = false
    }

    private func voiceoverBegan() {
        guard isRecordingVoiceover, !isClosed else { return }
        voiceOrigin = timeMap.output(at: clock.time)
        voiceLead = nil
        withAnimation(Theme.elastic) { voiceStart = clock.time }
        player.isMuted = true
        player.play()
        player.rate = 1
        isPlaying = true
    }

    func stopVoiceover() {
        guard isRecordingVoiceover, voiceRecorder.isRecording else { return }
        voiceRecorder.stop()
    }

    private func voiceoverEnded(_ url: URL, finished: Bool) {
        let start = voiceStart
        let live = voiceRecorder.livePeaks()
        let lead = voiceLead
        let played = voiceOrigin.map { timeMap.output(at: clock.time) - $0 }
        voiceOrigin = nil
        isRecordingVoiceover = false
        player.isMuted = false
        if isPlaying {
            player.pause()
            isPlaying = false
        }
        guard finished, let start, !isClosed else {
            try? FileManager.default.removeItem(at: url)
            withAnimation(Theme.settle) { voiceStart = nil }
            return
        }
        Task { [weak self] in
            let seconds = (try? await AVURLAsset(url: url).load(.duration))?.seconds ?? 0
            guard let self else { return }
            guard !self.isClosed, seconds.isFinite, seconds >= VoiceoverClip.minimumDuration else {
                try? FileManager.default.removeItem(at: url)
                withAnimation(Theme.settle) { self.voiceStart = nil }
                return
            }
            var clip = VoiceoverClip(file: url.lastPathComponent, start: start, duration: seconds, length: seconds)
            if let lead, let played {
                clip.offset = min(max(0, lead), seconds - VoiceoverClip.minimumDuration)
                let full = seconds - clip.offset
                clip.duration = played < full && full - played < 0.5 ? max(VoiceoverClip.minimumDuration, played) : full
            }
            if !live.isEmpty {
                WaveformStore.shared.seed(url, peaks: live)
            }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                self.project.voiceovers = (self.project.voiceovers + [clip]).sorted { $0.start < $1.start }
                self.voiceStart = nil
                self.selection = .voice(clip.id)
            }
        }
    }

    func moveVoiceover(_ id: UUID, start: Double) {
        guard let index = project.voiceovers.firstIndex(where: { $0.id == id }) else { return }
        let clip = project.voiceovers[index]
        project.voiceovers[index].start = min(max(0, start), max(0, duration - clip.duration))
    }

    func resizeVoiceover(_ id: UUID, edge: ZoomEdge, to time: Double) {
        guard let index = project.voiceovers.firstIndex(where: { $0.id == id }) else { return }
        var clip = project.voiceovers[index]
        switch edge {
        case .leading:
            let lowest = max(-clip.offset, -clip.start)
            let delta = min(max(time - clip.start, lowest), clip.duration - VoiceoverClip.minimumDuration)
            clip.start += delta
            clip.offset += delta
            clip.duration -= delta
        case .trailing:
            let longest = min(clip.length - clip.offset, max(VoiceoverClip.minimumDuration, duration - clip.start))
            clip.duration = min(max(time - clip.start, VoiceoverClip.minimumDuration), longest)
        }
        project.voiceovers[index] = clip
    }

    func deleteVoiceover(_ id: UUID) {
        project.voiceovers.removeAll { $0.id == id }
        if selection == .voice(id) {
            selection = nil
        }
    }

    func setTrim(start: Double? = nil, end: Double? = nil) {
        var range = project.trimRange(duration: duration)
        if let start {
            range.start = min(max(0, start), range.end - 0.5)
        }
        if let end {
            range.end = max(min(duration, end), range.start + 0.5)
        }
        project.trim = range.start <= 0.001 && range.end >= duration - 0.001 ? nil : range
    }

    func splitAtPlayhead() {
        split(at: clock.time)
    }

    func split(at time: Double) {
        pause()
        seek(toSource: time)
        let trim = project.trimRange(duration: duration)
        guard time > trim.start + 0.1, time < trim.end - 0.1, !project.splits.contains(where: { abs($0 - time) < 0.1 }) else { return }
        project.splits = (project.splits + [time]).sorted()
    }

    func toggleClip(_ clip: TimelineClip) {
        if clip.isCut {
            project.cuts = project.cuts.flatMap { $0.subtracting(clip.range) }
        } else {
            guard clips.contains(where: { !$0.isCut && $0 != clip }) else { return }
            project.cuts = TimeRange.merged(project.cuts + [clip.range])
        }
        selection = nil
    }

    func deleteSelection() {
        switch selection {
        case .zoom(let id):
            deleteZoom(id)
        case .speed(let id):
            deleteSpeed(id)
        case .clip(let range):
            if let clip = clips.first(where: { $0.range == range }), !clip.isCut {
                toggleClip(clip)
            }
        case .voice(let id):
            deleteVoiceover(id)
        case .layout(let id):
            deleteLayout(id)
        case .mask(let id):
            deleteMask(id)
        case nil:
            break
        }
    }

    var canExport: Bool {
        phase == .ready && exportTask == nil && !isTrackingFace
    }

    func exportSize(_ settings: ExportSettings) -> CGSize {
        RecordingInput.exportSize(layout: layout, settings: settings)
    }

    func estimatedBytes(_ settings: ExportSettings) -> Int64 {
        let size = exportSize(settings)
        let pixels = Double(size.width * size.height)
        let seconds = max(0, outputDuration)
        switch settings.format {
        case .mp4:
            let bitrate = pixels * Double(settings.fps) * 0.07
            return Int64(bitrate * seconds / 8)
        case .gif:
            let frames = seconds * Double(settings.gifFPS)
            return Int64(frames * pixels * 0.35)
        }
    }

    func framePreview(longSide: Double) async -> CGImage? {
        guard let composition, let plan = makePlan(renderSize: layout.size(longSide: longSide)) else { return nil }
        let generator = AVAssetImageGenerator(asset: composition.asset)
        generator.videoComposition = composition.videoComposition(plan: plan, fps: 30)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let time = CMTime(seconds: min(timeMap.output(at: clock.time), max(0, timeMap.duration - 0.05)), preferredTimescale: 600)
        return try? await generator.image(at: time).image
    }

    func startExport(_ action: ExportAction) {
        guard canExport, let media else { return }
        pause()
        save()
        let settings = project.export
        guard var plan = makePlan(renderSize: exportSize(settings)) else { return }
        plan.highQuality = true
        let map = timeMap
        let voiceovers = project.voiceovers
        let clicks = input?.clicks.map(\.t) ?? []
        let clickSound = ClickSounds.url(for: project.cursor)
        let capture = captureURL
        let revision = RecordingRender.revision(of: capture)
        exportAction = action
        exportStarted = Date()
        exportPhase = .running(0)
        exportTask = Task { [weak self] in
            do {
                let composition = try RecordingComposition(
                    media: media, timeMap: map, voiceovers: voiceovers, bundle: capture, clicks: clicks, clickSound: clickSound
                )
                let progress: @MainActor (Double) -> Void = { value in
                    guard let self, case .running = self.exportPhase else { return }
                    self.exportPhase = .running(min(1, max(0, value)))
                }
                let destination = try await RecordingRender.write(
                    composition, plan: plan, settings: settings, capture: capture, revision: revision, progress: progress
                )
                let files = FileManager.default
                var result = destination
                switch action {
                case .copy:
                    guard let named = Exporter.namedFile(destination, name: capture.deletingPathExtension().lastPathComponent) else {
                        throw RecordingMediaError.exportFailed
                    }
                    Exporter.copyFiles([named])
                case .link:
                    self?.isUploading = true
                    self?.exportPhase = .running(0)
                    try await Cloud.shared.copyLink(for: capture, file: destination) { percent in
                        guard let self, case .running = self.exportPhase else { return }
                        self.exportPhase = .running(Double(percent) / 100)
                    }
                case .save(let target):
                    if files.fileExists(atPath: target.path) {
                        try files.removeItem(at: target)
                    }
                    try files.copyItem(at: destination, to: target)
                    result = target
                }
                self?.isUploading = false
                self?.exportPhase = .finished(result)
                if action != .link {
                    Cloud.shared.didStore(capture)
                }
                if action == .copy || action == .link {
                    self?.dismissExport(after: 1.5, finished: result)
                }
            } catch is CancellationError {
                self?.isUploading = false
                self?.exportPhase = .idle
            } catch {
                self?.isUploading = false
                self?.exportPhase = Task.isCancelled ? .idle : .failed(error.localizedDescription)
            }
            self?.exportTask = nil
        }
    }

    private func dismissExport(after seconds: Double, finished url: URL) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard let self, self.exportPhase == .finished(url) else { return }
            self.showsExport = false
            self.exportPhase = .idle
        }
    }

    func cancelExport() {
        exportTask?.cancel()
    }

    func resetExport() {
        guard exportTask == nil else { return }
        exportPhase = .idle
    }

    func revealExport() {
        guard case .finished(let url) = exportPhase else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
