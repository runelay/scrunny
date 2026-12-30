import AppKit

struct FrameSettings: Codable, Equatable {
    var background: BackgroundStyle
    var padding: Double
    var cornerRadius: Double
    var proportionalPadding: Bool?

    var isProportional: Bool { proportionalPadding ?? false }

    static let fallback = FrameSettings(background: .sky, padding: 56, cornerRadius: 12)

    init(background: BackgroundStyle, padding: Double, cornerRadius: Double, proportionalPadding: Bool? = nil) {
        self.background = background
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.proportionalPadding = proportionalPadding
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = FrameSettings.fallback
        background = (try? container.decode(BackgroundStyle.self, forKey: .background)) ?? fallback.background
        padding = FrameSettings.clamp(try? container.decode(Double.self, forKey: .padding), 0...160, fallback.padding)
        cornerRadius = FrameSettings.clamp(try? container.decode(Double.self, forKey: .cornerRadius), 0...40, fallback.cornerRadius)
        proportionalPadding = try? container.decode(Bool.self, forKey: .proportionalPadding)
    }

    private static func clamp(_ value: Double?, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
        guard let value, value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

struct Lenient<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

struct CaptureSource: Codable, Equatable {
    var appBundleID: String?
    var appName: String?
    var windowBundleID: String?
    var windowAppName: String?
    var windowTitle: String?
    var origin: String?
}

struct CaptureMetadata: Codable {
    var version = 1
    var createdAt: Date
    var pixelScale: Double
    var frame: FrameSettings
    var annotations: [Annotation]
    var source: CaptureSource?
    var placedByUser = false
    var composition: Composition?
    var text: String?
    var duration: Double?
    var cloud: CloudLink?

    init(
        createdAt: Date,
        pixelScale: Double,
        frame: FrameSettings,
        annotations: [Annotation],
        source: CaptureSource? = nil,
        composition: Composition? = nil
    ) {
        self.source = source
        self.composition = composition
        self.createdAt = createdAt
        self.pixelScale = pixelScale
        self.frame = frame
        self.annotations = annotations
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? container.decode(Int.self, forKey: .version)) ?? 1
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        let scale = (try? container.decode(Double.self, forKey: .pixelScale)) ?? 2
        pixelScale = scale.isFinite ? min(max(scale, 1), 4) : 2
        frame = (try? container.decode(FrameSettings.self, forKey: .frame)) ?? .fallback
        annotations = ((try? container.decode([Lenient<Annotation>].self, forKey: .annotations)) ?? []).compactMap(\.value)
        source = try? container.decode(CaptureSource.self, forKey: .source)
        placedByUser = (try? container.decode(Bool.self, forKey: .placedByUser)) ?? false
        composition = try? container.decode(Composition.self, forKey: .composition)
        text = try? container.decode(String.self, forKey: .text)
        duration = try? container.decode(Double.self, forKey: .duration)
        cloud = try? container.decode(CloudLink.self, forKey: .cloud)
    }
}

enum AfterCapture: String, Codable, CaseIterable, Identifiable {
    case preview, editor

    var id: String { rawValue }
    var title: String { self == .preview ? L10n.tr("library.after_capture.preview") : L10n.tr("library.after_capture.editor") }
}

enum AfterRecording: String, CaseIterable, Identifiable {
    case preview, editor, copy, link, save

    static let key = "recordingAfter"

    var id: String { rawValue }
    var title: String { L10n.tr("recording.after.\(rawValue)") }

    var symbol: String {
        switch self {
        case .preview: "rectangle.on.rectangle"
        case .editor: "wand.and.stars"
        case .copy: "doc.on.clipboard"
        case .link: "link.icloud"
        case .save: "square.and.arrow.down"
        }
    }

    var exports: Bool { self != .preview && self != .editor }

    static var available: [AfterRecording] { allCases.filter { $0 != .link || Cloud.isAvailable } }

    static var current: AfterRecording {
        let stored = UserDefaults.standard.string(forKey: key).flatMap(AfterRecording.init(rawValue:)) ?? .preview
        return available.contains(stored) ? stored : .preview
    }
}

struct LibrarySettings: Codable {
    var defaultFrame: FrameSettings
    var customBackgrounds: [BackgroundStyle]
    var autoOrganize = true
    var rules: [OrganizeRule] = []
    var afterCapture = AfterCapture.preview
    var copiesOriginal = false
    var customStickers: [String] = []
    var economyMode = false
    var economySavedBytes: Int64 = 0

    init(
        defaultFrame: FrameSettings,
        customBackgrounds: [BackgroundStyle],
        autoOrganize: Bool,
        rules: [OrganizeRule],
        afterCapture: AfterCapture,
        copiesOriginal: Bool,
        customStickers: [String],
        economyMode: Bool,
        economySavedBytes: Int64
    ) {
        self.economyMode = economyMode
        self.economySavedBytes = economySavedBytes
        self.customStickers = customStickers
        self.afterCapture = afterCapture
        self.copiesOriginal = copiesOriginal
        self.autoOrganize = autoOrganize
        self.rules = rules
        self.defaultFrame = defaultFrame
        self.customBackgrounds = customBackgrounds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        defaultFrame = (try? container.decode(FrameSettings.self, forKey: .defaultFrame)) ?? .fallback
        customBackgrounds = ((try? container.decode([Lenient<BackgroundStyle>].self, forKey: .customBackgrounds)) ?? []).compactMap(\.value)
        autoOrganize = (try? container.decode(Bool.self, forKey: .autoOrganize)) ?? true
        rules = ((try? container.decode([Lenient<OrganizeRule>].self, forKey: .rules)) ?? []).compactMap(\.value)
        afterCapture = (try? container.decode(AfterCapture.self, forKey: .afterCapture)) ?? .preview
        copiesOriginal = (try? container.decode(Bool.self, forKey: .copiesOriginal)) ?? false
        customStickers = (try? container.decode([String].self, forKey: .customStickers)) ?? []
        economyMode = (try? container.decode(Bool.self, forKey: .economyMode)) ?? false
        economySavedBytes = (try? container.decode(Int64.self, forKey: .economySavedBytes)) ?? 0
    }
}

struct CaptureItem: Identifiable, Equatable {
    let id: String
    let url: URL
    let folder: String?
    let createdAt: Date
    let bytes: Int64
    let revision: TimeInterval
    var appBundleID: String?
    var appName: String?
    var isVideo = false
    var duration: Double?
    var cloud: CloudLink?

    init(
        url: URL,
        folder: String?,
        createdAt: Date,
        bytes: Int64,
        revision: TimeInterval,
        appBundleID: String? = nil,
        appName: String? = nil,
        isVideo: Bool = false,
        duration: Double? = nil,
        cloud: CloudLink? = nil
    ) {
        id = url.path
        self.url = url
        self.folder = folder
        self.createdAt = createdAt
        self.bytes = bytes
        self.revision = revision
        self.appBundleID = appBundleID
        self.appName = appName
        self.isVideo = isVideo
        self.duration = duration
        self.cloud = cloud
    }

    var name: String { url.deletingPathExtension().lastPathComponent }
    var thumbnailKey: String { "\(id)|\(revision)" }
}

struct FolderMarker: Codable, Equatable {
    var color: UInt32?
    var bundleID: String?
}

struct FolderInfo: Identifiable, Equatable {
    static let palette: [UInt32] = [Theme.accentHex, 0x4B8DF8, 0xE8B33D, 0xE0663C, 0x3CC6A4, 0xE86CA8, 0x9AA1AE]

    let path: String
    var marker: FolderMarker

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var parent: String? { path.contains("/") ? (path as NSString).deletingLastPathComponent : nil }
    var depth: Int { path.components(separatedBy: "/").count - 1 }

    var color: UInt32 {
        if let color = marker.color { return color }
        let hash = path.unicodeScalars.reduce(UInt32(7)) { $0 &* 31 &+ $1.value }
        return Self.palette[Int(hash % UInt32(Self.palette.count))]
    }
}

struct LibrarySnapshot {
    var items: [CaptureItem] = []
    var folders: [FolderInfo] = []
}

struct OrganizePlan {
    var moves: [(capture: URL, destination: OrganizeDestination)] = []

    var summary: [(path: String, count: Int)] {
        Dictionary(grouping: moves, by: { $0.destination.path })
            .map { ($0.key, $0.value.count) }
            .sorted { ($0.1, $1.0) > ($1.1, $0.0) }
    }
}

struct Relocation {
    let origin: URL
    let destination: URL
    var previouslyPlacedByUser: Bool?
    var exportIdentity: String?
}

enum LibraryError: Error {
    case notOwned
    case invalidName
    case missingFolder
}
