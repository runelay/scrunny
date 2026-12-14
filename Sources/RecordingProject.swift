import Foundation

enum VideoAspect: String, Codable, CaseIterable, Identifiable {
    case auto, wide, vertical, square, classic

    var id: String { rawValue }

    var ratio: Double? {
        switch self {
        case .auto: return nil
        case .wide: return 16.0 / 9
        case .vertical: return 9.0 / 16
        case .square: return 1
        case .classic: return 4.0 / 3
        }
    }

    var title: String {
        switch self {
        case .auto: return L10n.tr("video.aspect.auto")
        case .wide: return "16:9"
        case .vertical: return "9:16"
        case .square: return "1:1"
        case .classic: return "4:3"
        }
    }
}

enum WebcamShape: String, Codable, CaseIterable, Identifiable {
    case circle, rounded, wide

    var id: String { rawValue }
    var title: String { L10n.tr("video.webcam.shape.\(rawValue)") }

    var symbol: String {
        switch self {
        case .circle: return "circle"
        case .rounded: return "square"
        case .wide: return "rectangle"
        }
    }

    func box(_ base: Double) -> CGSize {
        guard self == .wide else { return CGSize(width: base, height: base) }
        let height = (base * 0.82).rounded()
        return CGSize(width: (height * 16 / 9).rounded(), height: height)
    }

    func cornerRadius(for size: CGSize) -> Double {
        let short = Double(min(size.width, size.height))
        switch self {
        case .circle: return short / 2
        case .rounded: return short * 0.22
        case .wide: return short * 0.16
        }
    }
}

enum WebcamCorner: String, Codable, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight

    var id: String { rawValue }
    var title: String { L10n.tr("video.webcam.corner.\(rawValue)") }
}

enum WebcamSize: String, Codable, CaseIterable, Identifiable {
    case small, medium, large

    var id: String { rawValue }
    var title: String { L10n.tr("video.webcam.size.\(rawValue)") }

    var fraction: Double {
        switch self {
        case .small: return 0.2
        case .medium: return 0.27
        case .large: return 0.36
        }
    }
}

enum ExportFormat: String, Codable, CaseIterable, Identifiable {
    case mp4, gif

    var id: String { rawValue }
    var title: String { rawValue.uppercased() }
    var fileExtension: String { rawValue }
}

enum ExportResolution: Int, Codable, CaseIterable, Identifiable {
    case p720 = 720
    case p1080 = 1080
    case p2160 = 2160

    var id: Int { rawValue }
    var title: String { self == .p2160 ? "4K" : "\(rawValue)p" }
}

enum GIFSize: Int, Codable, CaseIterable, Identifiable {
    case small = 480
    case medium = 720
    case large = 960

    var id: Int { rawValue }
    var title: String { "\(rawValue) px" }
}

struct CursorSettings: Codable, Equatable {
    static let sizeRange: ClosedRange<Double> = 0.6...3
    static let idleRange: ClosedRange<Double> = 0.5...10

    var visible = true
    var smooth = true
    var size = 1.6
    var hidesWhenIdle = true
    var idleDelay = 2.5
    var clickEffect = true
    var style: CursorStyle?
    var alwaysPointer = false
    var loops = false
    var clickSound: ClickSoundStyle?
    var clickVolume = 0.6

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = CursorSettings()
        visible = (try? container.decode(Bool.self, forKey: .visible)) ?? fallback.visible
        smooth = (try? container.decode(Bool.self, forKey: .smooth)) ?? fallback.smooth
        size = Placement.finite(try? container.decode(Double.self, forKey: .size), Self.sizeRange, fallback.size)
        hidesWhenIdle = (try? container.decode(Bool.self, forKey: .hidesWhenIdle)) ?? fallback.hidesWhenIdle
        idleDelay = Placement.finite(try? container.decode(Double.self, forKey: .idleDelay), Self.idleRange, fallback.idleDelay)
        clickEffect = (try? container.decode(Bool.self, forKey: .clickEffect)) ?? fallback.clickEffect
        style = try? container.decode(CursorStyle.self, forKey: .style)
        alwaysPointer = (try? container.decode(Bool.self, forKey: .alwaysPointer)) ?? false
        loops = (try? container.decode(Bool.self, forKey: .loops)) ?? false
        clickSound = try? container.decode(ClickSoundStyle.self, forKey: .clickSound)
        clickVolume = Placement.finite(try? container.decode(Double.self, forKey: .clickVolume), ClickSounds.volumeRange, fallback.clickVolume)
    }
}

struct MotionBlurSettings: Codable, Equatable {
    static let amountRange: ClosedRange<Double> = 0...1

    var enabled = true
    var amount = 0.5
    var cinematic = true

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = MotionBlurSettings()
        enabled = (try? container.decode(Bool.self, forKey: .enabled)) ?? fallback.enabled
        amount = Placement.finite(try? container.decode(Double.self, forKey: .amount), Self.amountRange, fallback.amount)
        cinematic = (try? container.decode(Bool.self, forKey: .cinematic)) ?? false
    }

    static var legacy: MotionBlurSettings {
        var settings = MotionBlurSettings()
        settings.cinematic = false
        return settings
    }
}

struct WebcamSettings: Codable, Equatable {
    var visible = true
    var shape = WebcamShape.circle
    var corner = WebcamCorner.bottomRight
    var size = WebcamSize.medium
    var mirrored = true
    var shrinksOnZoom = true
    var grade = ColorGrade()
    var crop: CropRect?
    var tracksFace = false

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = WebcamSettings()
        visible = (try? container.decode(Bool.self, forKey: .visible)) ?? fallback.visible
        shape = (try? container.decode(WebcamShape.self, forKey: .shape)) ?? fallback.shape
        corner = (try? container.decode(WebcamCorner.self, forKey: .corner)) ?? fallback.corner
        size = (try? container.decode(WebcamSize.self, forKey: .size)) ?? fallback.size
        mirrored = (try? container.decode(Bool.self, forKey: .mirrored)) ?? fallback.mirrored
        shrinksOnZoom = (try? container.decode(Bool.self, forKey: .shrinksOnZoom)) ?? fallback.shrinksOnZoom
        grade = (try? container.decode(ColorGrade.self, forKey: .grade)) ?? ColorGrade()
        crop = try? container.decode(CropRect.self, forKey: .crop)
        tracksFace = (try? container.decode(Bool.self, forKey: .tracksFace)) ?? false
    }
}

struct SpeedSettings: Codable, Equatable {
    static let typingRange: ClosedRange<Double> = 1.5...8

    var autoTyping = true
    var typingRate = SpeedSegment.defaultRate
    var segments: [SpeedSegment]?

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = SpeedSettings()
        autoTyping = (try? container.decode(Bool.self, forKey: .autoTyping)) ?? fallback.autoTyping
        typingRate = Placement.finite(try? container.decode(Double.self, forKey: .typingRate), Self.typingRange, fallback.typingRate)
        if container.contains(.segments) {
            segments = ((try? container.decode([Lenient<SpeedSegment>].self, forKey: .segments)) ?? []).compactMap(\.value)
        }
    }
}

struct ExportSettings: Codable, Equatable {
    static let videoRates = [30, 60]
    static let gifRates = [10, 15, 20]

    var format = ExportFormat.mp4
    var resolution = ExportResolution.p1080
    var fps = 60
    var gifSize = GIFSize.medium
    var gifFPS = 15

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = ExportSettings()
        format = (try? container.decode(ExportFormat.self, forKey: .format)) ?? fallback.format
        resolution = (try? container.decode(ExportResolution.self, forKey: .resolution)) ?? fallback.resolution
        let fps = (try? container.decode(Int.self, forKey: .fps)) ?? fallback.fps
        self.fps = Self.videoRates.contains(fps) ? fps : fallback.fps
        gifSize = (try? container.decode(GIFSize.self, forKey: .gifSize)) ?? fallback.gifSize
        let gifFPS = (try? container.decode(Int.self, forKey: .gifFPS)) ?? fallback.gifFPS
        self.gifFPS = Self.gifRates.contains(gifFPS) ? gifFPS : fallback.gifFPS
    }
}

extension CodingUserInfoKey {
    static let recordingDefaultFrame = CodingUserInfoKey(rawValue: "recordingDefaultFrame")!
}

struct RecordingProject: Codable, Equatable {
    static let currentVersion = 2
    static let autoPlanVersion = 4
    static let shadowRange: ClosedRange<Double> = 0...1

    var version = RecordingProject.currentVersion
    var autoPlan = RecordingProject.autoPlanVersion
    var frame: FrameSettings
    var aspect = VideoAspect.auto
    var shadow = 0.6
    var autoZoom = true
    var zoomSegments: [ZoomSegment]?
    var cursor = CursorSettings()
    var webcam = WebcamSettings()
    var motionBlur = MotionBlurSettings()
    var showsKeystrokes = true
    var trim: TimeRange?
    var splits: [Double] = []
    var cuts: [TimeRange] = []
    var speed = SpeedSettings()
    var export = ExportSettings()
    var voiceovers: [VoiceoverClip] = []
    var wallpaper: RecordingWallpaper?
    var screenCrop: CropRect?
    var layouts: [LayoutBlock] = []
    var masks: [MaskBlock] = []

    init(frame: FrameSettings) {
        self.frame = frame
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallbackFrame = decoder.userInfo[.recordingDefaultFrame] as? FrameSettings ?? .fallback
        version = (try? container.decode(Int.self, forKey: .version)) ?? 1
        autoPlan = (try? container.decode(Int.self, forKey: .autoPlan)) ?? 1
        frame = (try? container.decode(FrameSettings.self, forKey: .frame)) ?? fallbackFrame
        aspect = (try? container.decode(VideoAspect.self, forKey: .aspect)) ?? .auto
        shadow = Placement.finite(try? container.decode(Double.self, forKey: .shadow), Self.shadowRange, 0.6)
        autoZoom = (try? container.decode(Bool.self, forKey: .autoZoom)) ?? true
        if container.contains(.zoomSegments) {
            zoomSegments = ((try? container.decode([Lenient<ZoomSegment>].self, forKey: .zoomSegments)) ?? []).compactMap(\.value)
        }
        cursor = (try? container.decode(CursorSettings.self, forKey: .cursor)) ?? CursorSettings()
        webcam = (try? container.decode(WebcamSettings.self, forKey: .webcam)) ?? WebcamSettings()
        motionBlur = (try? container.decode(MotionBlurSettings.self, forKey: .motionBlur)) ?? .legacy
        showsKeystrokes = (try? container.decode(Bool.self, forKey: .showsKeystrokes)) ?? true
        trim = try? container.decode(TimeRange.self, forKey: .trim)
        splits = ((try? container.decode([Double].self, forKey: .splits)) ?? []).filter { $0.isFinite && $0 > 0 }
        cuts = TimeRange.merged(((try? container.decode([Lenient<TimeRange>].self, forKey: .cuts)) ?? []).compactMap(\.value))
        speed = (try? container.decode(SpeedSettings.self, forKey: .speed)) ?? SpeedSettings()
        export = (try? container.decode(ExportSettings.self, forKey: .export)) ?? ExportSettings()
        voiceovers = ((try? container.decode([Lenient<VoiceoverClip>].self, forKey: .voiceovers)) ?? []).compactMap(\.value)
        wallpaper = try? container.decode(RecordingWallpaper.self, forKey: .wallpaper)
        screenCrop = try? container.decode(CropRect.self, forKey: .screenCrop)
        layouts = ((try? container.decode([Lenient<LayoutBlock>].self, forKey: .layouts)) ?? []).compactMap(\.value)
        masks = ((try? container.decode([Lenient<MaskBlock>].self, forKey: .masks)) ?? []).compactMap(\.value)
    }

    static func decode(_ data: Data?, defaultFrame: FrameSettings) -> RecordingProject? {
        guard let data else { return nil }
        let decoder = JSONDecoder()
        decoder.userInfo[.recordingDefaultFrame] = defaultFrame
        return try? decoder.decode(RecordingProject.self, from: data)
    }

    func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var copy = self
        copy.version = Self.currentVersion
        return try? encoder.encode(copy)
    }

    func trimRange(duration: Double) -> TimeRange {
        let start = min(max(0, trim?.start ?? 0), duration)
        let end = max(start, min(trim?.end ?? duration, duration))
        return TimeRange(start: start, end: end)
    }
}
