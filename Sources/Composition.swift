import AppKit

enum CanvasAspect: String, Codable, CaseIterable, Identifiable {
    case auto, wide, classic, square, portrait, story, xCarousel

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return L10n.tr("editor.aspect.auto")
        case .wide: return "16:9"
        case .classic: return "4:3"
        case .square: return "1:1"
        case .portrait: return "4:5"
        case .story: return "9:16"
        case .xCarousel: return L10n.tr("editor.aspect.x_carousel")
        }
    }

    var ratio: CGFloat? {
        switch self {
        case .auto: return nil
        case .wide: return 16 / 9
        case .classic, .xCarousel: return 4 / 3
        case .square: return 1
        case .portrait: return 4 / 5
        case .story: return 9 / 16
        }
    }

    static let xCarouselPixels = CGSize(width: 3840, height: 2880)
}

struct Placement: Codable, Equatable {
    var x: Double = 0.5
    var y: Double = 0.5
    var scale: Double = 1

    static let centered = Placement()

    init(x: Double = 0.5, y: Double = 0.5, scale: Double = 1) {
        self.x = x
        self.y = y
        self.scale = scale
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        x = Placement.finite(try? container.decode(Double.self, forKey: .x), -2...3, 0.5)
        y = Placement.finite(try? container.decode(Double.self, forKey: .y), -2...3, 0.5)
        scale = Placement.finite(try? container.decode(Double.self, forKey: .scale), Placement.scaleRange, 1)
    }

    static let scaleRange: ClosedRange<Double> = 0.15...5

    static func finite(_ value: Double?, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
        guard let value, value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

struct Sticker: Codable, Equatable, Identifiable {
    var id = UUID()
    var file: String
    var x: Double
    var y: Double
    var size: Double
    var rotation: Double = 0
    var front = true
    var hidden = false

    static let sizeRange: ClosedRange<Double> = 0.02...3

    init(file: String, x: Double, y: Double, size: Double, rotation: Double = 0, front: Bool = true) {
        self.file = file
        self.x = x
        self.y = y
        self.size = size
        self.rotation = rotation
        self.front = front
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        file = try container.decode(String.self, forKey: .file)
        x = Placement.finite(try? container.decode(Double.self, forKey: .x), -2...3, 0.5)
        y = Placement.finite(try? container.decode(Double.self, forKey: .y), -2...3, 0.5)
        size = Placement.finite(try? container.decode(Double.self, forKey: .size), Sticker.sizeRange, 0.3)
        rotation = Placement.finite(try? container.decode(Double.self, forKey: .rotation), -3600...3600, 0)
        front = (try? container.decode(Bool.self, forKey: .front)) ?? true
        hidden = (try? container.decode(Bool.self, forKey: .hidden)) ?? false
    }
}

struct Composition: Codable, Equatable {
    var aspect: CanvasAspect = .auto
    var placement = Placement.centered
    var stickers: [Sticker] = []

    static let standard = Composition()

    var isStandard: Bool { self == .standard }

    init(aspect: CanvasAspect = .auto, placement: Placement = .centered, stickers: [Sticker] = []) {
        self.aspect = aspect
        self.placement = placement
        self.stickers = stickers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        aspect = (try? container.decode(CanvasAspect.self, forKey: .aspect)) ?? .auto
        placement = (try? container.decode(Placement.self, forKey: .placement)) ?? .centered
        stickers = ((try? container.decode([Lenient<Sticker>].self, forKey: .stickers)) ?? [])
            .compactMap(\.value)
            .filter { !$0.file.hasPrefix(StickerFiles.retiredPrefix) }
    }

    var orderedStickers: [Sticker] {
        stickers.filter { !$0.front } + stickers.filter(\.front)
    }
}

enum PlacementPreset: String, CaseIterable, Identifiable {
    case center, large, bleedRight, bleedBottom, corner

    var id: String { rawValue }

    var title: String {
        switch self {
        case .center: return L10n.tr("editor.placement.center")
        case .large: return L10n.tr("editor.placement.large")
        case .bleedRight: return L10n.tr("editor.placement.bleed_right")
        case .bleedBottom: return L10n.tr("editor.placement.bleed_bottom")
        case .corner: return L10n.tr("editor.placement.corner")
        }
    }

    var symbol: String {
        switch self {
        case .center: return "square.dashed.inset.filled"
        case .large: return "rectangle.inset.filled"
        case .bleedRight: return "rectangle.righthalf.inset.filled"
        case .bleedBottom: return "rectangle.bottomhalf.inset.filled"
        case .corner: return "rectangle.inset.bottomright.filled"
        }
    }

    func placement(canvas: CGSize, fit: CGSize) -> Placement {
        guard canvas.width > 0, canvas.height > 0, fit.width > 0, fit.height > 0 else { return .centered }
        let w = canvas.width, h = canvas.height
        func clampScale(_ value: CGFloat) -> Double {
            min(max(Double(value), Placement.scaleRange.lowerBound), Placement.scaleRange.upperBound)
        }
        switch self {
        case .center:
            return .centered
        case .large:
            let scale = clampScale(min(0.9 * w / fit.width, 0.84 * h / fit.height))
            return Placement(x: 0.5, y: 0.5, scale: scale)
        case .bleedRight:
            let left = 0.065 * w
            var scale = 0.68 * h / fit.height
            if left + fit.width * scale < 1.06 * w {
                scale = min((1.06 * w - left) / fit.width, 0.78 * h / fit.height)
            }
            let width = fit.width * scale
            return Placement(x: Double((left + width / 2) / w), y: 0.54, scale: clampScale(scale))
        case .bleedBottom:
            let top = 0.13 * h
            var scale = 0.8 * w / fit.width
            if top + fit.height * scale < 1.12 * h {
                scale = min((1.12 * h - top) / fit.height, 0.94 * w / fit.width)
            }
            let height = fit.height * scale
            return Placement(x: 0.5, y: Double((top + height / 2) / h), scale: clampScale(scale))
        case .corner:
            let left = 0.11 * w, top = 0.16 * h
            let scale = max((1.08 * w - left) / fit.width, min((1.06 * h - top) / fit.height, 1.3 * w / fit.width))
            let size = CGSize(width: fit.width * scale, height: fit.height * scale)
            return Placement(x: Double((left + size.width / 2) / w), y: Double((top + size.height / 2) / h), scale: clampScale(scale))
        }
    }
}

enum StickerFiles {
    static let retiredPrefix = "scene:"

    static func resolve(_ file: String) -> URL? {
        guard !file.hasPrefix(retiredPrefix) else { return nil }
        let url = LibraryDisk.standard.stickerURL(named: (file as NSString).lastPathComponent)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

enum StickerImages {
    private final class Box {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    static func image(_ file: String, maxPixel: Int) -> CGImage? {
        let key = "\(file)|\(maxPixel)" as NSString
        if let box = cache.object(forKey: key) {
            return box.image
        }
        guard let url = StickerFiles.resolve(file), let image = ImageLoading.downsampled(url, maxPixel: maxPixel) else { return nil }
        cache.setObject(Box(image), forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}

struct SliceExport {
    let folder: URL
    let files: [URL]
}

enum Slicer {
    static func slices(of image: CGImage, count: Int) -> [CGImage] {
        let parts = max(1, count)
        let width = image.width
        return (0..<parts).compactMap { index in
            let start = Int((Double(width) * Double(index) / Double(parts)).rounded())
            let end = Int((Double(width) * Double(index + 1) / Double(parts)).rounded())
            return image.cropping(to: CGRect(x: start, y: 0, width: end - start, height: image.height))
        }
    }

    static func png(_ image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    static func write(_ image: CGImage, count: Int, into folder: URL) -> [URL] {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return slices(of: image, count: count).enumerated().compactMap { index, slice in
            let url = folder.appendingPathComponent("\(index + 1).png")
            guard let data = png(slice), (try? data.write(to: url, options: .atomic)) != nil else { return nil }
            return url
        }
    }
}
