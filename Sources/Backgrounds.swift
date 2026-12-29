import AppKit
import ImageIO
import SwiftUI

struct BackgroundStyle: Identifiable, Equatable, Codable {
    let id: String
    let name: String
    let hexColors: [UInt32]
    let imageFile: String?

    init(id: String, name: String, hexColors: [UInt32], imageFile: String? = nil) {
        self.id = id
        self.name = name
        self.hexColors = hexColors
        self.imageFile = imageFile
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let file = try container.decodeIfPresent(String.self, forKey: .imageFile)
        guard file?.hasPrefix(BackgroundStyle.retiredPrefix) != true else {
            self = FrameSettings.fallback.background
            return
        }
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        hexColors = try container.decode([UInt32].self, forKey: .hexColors)
        imageFile = file
    }

    static let retiredPrefix = "scene:"
    static let texturePrefix = "texture:"
    static let solidName = "Cor"
    static let gradientName = "Gradiente"

    static func texture(_ spec: TextureSpec) -> BackgroundStyle {
        BackgroundStyle(id: "texture-\(spec.id)", name: spec.id, hexColors: Array(spec.palette[1...3]), imageFile: texturePrefix + spec.id)
    }

    static func textures(_ family: TextureFamily) -> [BackgroundStyle] {
        TextureSpec.all.filter { $0.family == family }.map(texture)
    }

    var texture: TextureSpec? {
        guard let imageFile, imageFile.hasPrefix(BackgroundStyle.texturePrefix) else { return nil }
        return TextureSpec.find(String(imageFile.dropFirst(BackgroundStyle.texturePrefix.count)))
    }

    var displayName: String {
        if let texture { return L10n.tr("background.texture.\(texture.id)") }
        if BackgroundStyle.all.contains(where: { $0.id == id }) { return L10n.tr("background.style.\(id)") }
        guard isCustom, imageFile == nil else { return name }
        switch name {
        case BackgroundStyle.solidName: return L10n.tr("background.mode.solid")
        case BackgroundStyle.gradientName: return L10n.tr("background.mode.gradient")
        default: return name
        }
    }

    var isNone: Bool { hexColors.isEmpty && imageFile == nil }
    var isCustom: Bool { id.hasPrefix("custom-") }

    var colors: [NSColor] {
        let list = hexColors.map(BackgroundStyle.rgb)
        return list.count == 1 ? [list[0], list[0]] : list
    }

    var swiftUIGradient: LinearGradient {
        LinearGradient(
            colors: colors.map { Color(nsColor: $0) },
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var cgGradient: CGGradient? {
        guard !colors.isEmpty else { return nil }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CGGradient(colorsSpace: space, colors: colors.map { $0.cgColor } as CFArray, locations: nil)
    }

    static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    static func hex(_ color: NSColor) -> UInt32 {
        guard let converted = color.usingColorSpace(.sRGB) else { return 0 }
        let channel = { (value: CGFloat) in UInt32((max(0, min(1, value)) * 255).rounded()) }
        return channel(converted.redComponent) << 16 | channel(converted.greenComponent) << 8 | channel(converted.blueComponent)
    }

    static func custom(name: String, hexColors: [UInt32], imageFile: String? = nil) -> BackgroundStyle {
        BackgroundStyle(id: "custom-\(UUID().uuidString)", name: name, hexColors: hexColors, imageFile: imageFile)
    }

    static let none = BackgroundStyle(id: "none", name: "Sem moldura", hexColors: [])
    static let sky = BackgroundStyle(id: "sky", name: "Azul-céu", hexColors: [Theme.accentHex, 0x4388E6])

    static let all: [BackgroundStyle] = [
        none,
        sky,
        BackgroundStyle(id: "sunset", name: "Pôr do sol", hexColors: [0xFF9A3C, 0xFF4E8A]),
        BackgroundStyle(id: "ocean", name: "Oceano", hexColors: [0x1FA2FF, 0x12D8FA, 0x2BE0B5]),
        BackgroundStyle(id: "mint", name: "Menta", hexColors: [0xA8F0C6, 0x3CC6A4]),
        BackgroundStyle(id: "candy", name: "Algodão-doce", hexColors: [0xFBC2EB, 0xA6C1EE]),
        BackgroundStyle(id: "aurora", name: "Aurora", hexColors: [0x00C9A7, 0x6A5CFF, 0xD16BFF]),
        BackgroundStyle(id: "graphite", name: "Grafite", hexColors: [0x3A3D44, 0x16171B]),
        BackgroundStyle(id: "clean", name: "Claro", hexColors: [0xF7F7F9, 0xE4E6EB]),
        BackgroundStyle(id: "violet", name: "Violeta", hexColors: [0x8E6CFF, 0x4F7BFF])
    ]

    static func style(for id: String) -> BackgroundStyle {
        all.first { $0.id == id } ?? .sky
    }
}

enum BackgroundImages {
    private final class Box {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()

    static func clearCache() {
        cache.removeAllObjects()
    }

    static func cachedTexture(_ spec: TextureSpec, maxPixel: Int) -> CGImage? {
        cache.object(forKey: textureKey(spec, maxPixel))?.image
    }

    static func texture(_ spec: TextureSpec, maxPixel: Int) -> CGImage? {
        if let image = cachedTexture(spec, maxPixel: maxPixel) { return image }
        guard let image = TextureArt.image(spec, maxPixel: maxPixel) else { return nil }
        cache.setObject(Box(image), forKey: textureKey(spec, maxPixel), cost: image.bytesPerRow * image.height)
        return image
    }

    private static func textureKey(_ spec: TextureSpec, _ maxPixel: Int) -> NSString {
        "\(BackgroundStyle.texturePrefix)\(spec.id)|\(maxPixel)" as NSString
    }

    static func image(named file: String, maxPixel: Int = 3840) -> CGImage? {
        if file.hasPrefix(BackgroundStyle.texturePrefix) {
            return TextureSpec.find(String(file.dropFirst(BackgroundStyle.texturePrefix.count))).flatMap { texture($0, maxPixel: maxPixel) }
        }
        let name = (file as NSString).lastPathComponent
        guard !file.hasPrefix(BackgroundStyle.retiredPrefix) else { return nil }
        let url = LibraryDisk.standard.backgroundURL(named: name)
        let key = "\(url.path)|\(maxPixel)" as NSString
        if let box = cache.object(forKey: key) {
            return box.image
        }
        guard let image = ImageLoading.downsampled(url, maxPixel: maxPixel) else { return nil }
        cache.setObject(Box(image), forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}

enum ImageLoading {
    static func downsampled(_ url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func full(_ url: URL) -> CGImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, options)
    }

    static func info(_ url: URL) -> (size: CGSize, dpiScale: CGFloat?)? {
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Double,
            let height = properties[kCGImagePropertyPixelHeight] as? Double,
            width > 0, height > 0
        else { return nil }
        let dpi = properties[kCGImagePropertyDPIWidth] as? Double ?? 72
        return (CGSize(width: width, height: height), dpi > 72 ? max(1, CGFloat(dpi / 72).rounded()) : nil)
    }
}
