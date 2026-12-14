import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum WallpaperFamily: String, Codable, CaseIterable, Identifiable {
    case mesh, waves, beams

    static let variants = 12

    var id: String { rawValue }
    var title: String { L10n.tr("video.wallpaper.family.\(rawValue)") }
}

struct RecordingWallpaper: Codable, Equatable {
    var id: String
    var name: String
    var family: WallpaperFamily?
    var seed: Int?
    var file: String?

    init(id: String, name: String, family: WallpaperFamily? = nil, seed: Int? = nil, file: String? = nil) {
        self.id = id
        self.name = name
        self.family = family
        self.seed = seed
        self.file = file
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = (try? container.decode(String.self, forKey: .name)) ?? ""
        family = try? container.decode(WallpaperFamily.self, forKey: .family)
        seed = try? container.decode(Int.self, forKey: .seed)
        if let name = try? container.decode(String.self, forKey: .file), Self.isSafeName(name) {
            file = name
        }
        guard (family != nil && seed != nil) || file != nil else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "empty wallpaper")
        }
    }

    static func isSafeName(_ name: String) -> Bool {
        name.hasPrefix("wallpaper-") && name.hasSuffix(".jpg") && name.count <= 80 && !name.contains("/") && !name.contains("..")
    }

    var key: String { "\(id)|\(family?.rawValue ?? "")|\(seed ?? 0)|\(file ?? "")" }
}

struct SeededRandom {
    private var state: UInt64

    init(_ seed: UInt64) {
        state = seed &* 0x9E3779B97F4A7C15 &+ 0xD1B54A32D192ED03
    }

    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        value ^= value >> 31
        return Double(value >> 11) / Double(1 << 53)
    }

    mutating func next(_ range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * next()
    }
}

enum WallpaperArt {
    static func color(_ hue: Double, _ saturation: Double, _ brightness: Double, _ alpha: Double = 1) -> CGColor {
        let h = (hue - hue.rounded(.down)) * 6
        let sector = Int(h) % 6
        let fraction = h - Double(Int(h))
        let p = brightness * (1 - saturation)
        let q = brightness * (1 - saturation * fraction)
        let t = brightness * (1 - saturation * (1 - fraction))
        let rgb: (Double, Double, Double)
        switch sector {
        case 0: rgb = (brightness, t, p)
        case 1: rgb = (q, brightness, p)
        case 2: rgb = (p, brightness, t)
        case 3: rgb = (p, q, brightness)
        case 4: rgb = (t, p, brightness)
        default: rgb = (brightness, p, q)
        }
        return CGColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: alpha)
    }

    private static func gradient(_ colors: [CGColor], _ stops: [CGFloat]? = nil) -> CGGradient? {
        CGGradient(colorsSpace: RecordingRenderer.colorSpace, colors: colors as CFArray, locations: stops)
    }

    static func draw(_ family: WallpaperFamily, seed: Int, in rect: CGRect, context: CGContext) {
        var random = SeededRandom(UInt64(truncatingIfNeeded: seed &* 7919 &+ family.rawValue.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }))
        let hue = random.next()
        context.saveGState()
        context.clip(to: rect)
        switch family {
        case .mesh: mesh(hue, &random, rect, context)
        case .waves: waves(hue, &random, rect, context)
        case .beams: beams(hue, &random, rect, context)
        }
        context.restoreGState()
    }

    private static func mesh(_ hue: Double, _ random: inout SeededRandom, _ rect: CGRect, _ context: CGContext) {
        let light = random.next() > 0.6
        context.setFillColor(color(hue, light ? 0.25 : 0.6, light ? 0.96 : 0.24))
        context.fill(rect)
        let reach = Double(max(rect.width, rect.height))
        for index in 0..<6 {
            let center = CGPoint(x: Double(rect.minX) + random.next() * Double(rect.width), y: Double(rect.minY) + random.next() * Double(rect.height))
            let radius = reach * random.next(0.4...0.8)
            let tone = hue + random.next(-0.14...0.2) + (index.isMultiple(of: 3) ? 0.42 : 0)
            let fill = color(tone, random.next(0.55...0.85), random.next(0.82...1), 0.85)
            guard let blob = gradient([fill, fill.copy(alpha: 0) ?? fill]) else { continue }
            context.drawRadialGradient(blob, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
        }
    }

    private static func waves(_ hue: Double, _ random: inout SeededRandom, _ rect: CGRect, _ context: CGContext) {
        let shift = random.next(0.05...0.16)
        if let base = gradient([color(hue, 0.7, 0.3), color(hue + shift, 0.65, 0.92)]) {
            context.drawLinearGradient(base, start: CGPoint(x: rect.midX, y: rect.minY), end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
        }
        let width = Double(rect.width)
        let height = Double(rect.height)
        for index in 0..<6 {
            let level = Double(rect.minY) + height * (0.18 + 0.13 * Double(index)) + height * random.next(-0.03...0.03)
            let amplitude = height * random.next(0.04...0.11)
            let frequency = random.next(0.8...2.2) * 2 * Double.pi / width
            let phase = random.next(0...6.28)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: Double(rect.minX), y: Double(rect.maxY)))
            for step in 0...64 {
                let x = Double(rect.minX) + width * Double(step) / 64
                path.addLine(to: CGPoint(x: x, y: level + amplitude * sin(frequency * (x - Double(rect.minX)) + phase)))
            }
            path.addLine(to: CGPoint(x: Double(rect.maxX), y: Double(rect.maxY)))
            path.closeSubpath()
            context.addPath(path)
            context.setFillColor(color(hue + shift * Double(index) * 0.5, 0.5, 1, 0.16 + 0.03 * Double(index)))
            context.fillPath()
        }
    }

    private static func beams(_ hue: Double, _ random: inout SeededRandom, _ rect: CGRect, _ context: CGContext) {
        if let base = gradient([color(hue, 0.75, 0.16), color(hue + 0.08, 0.7, 0.42)]) {
            context.drawLinearGradient(base, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
        }
        let reach = Double(hypot(rect.width, rect.height))
        let angle = random.next(-0.75 ... -0.35)
        context.translateBy(x: rect.midX, y: rect.midY)
        context.rotate(by: angle)
        for _ in 0..<8 {
            let offset = reach * random.next(-0.5...0.5)
            let width = reach * random.next(0.05...0.2)
            let tone = color(hue + random.next(-0.05...0.22), random.next(0.45...0.8), 1, random.next(0.25...0.6))
            let clear = tone.copy(alpha: 0) ?? tone
            guard let beam = gradient([clear, tone, clear], [0, 0.5, 1]) else { continue }
            context.saveGState()
            context.clip(to: CGRect(x: -reach, y: offset - width / 2, width: reach * 2, height: width))
            context.drawLinearGradient(beam, start: CGPoint(x: 0, y: offset - width / 2), end: CGPoint(x: 0, y: offset + width / 2), options: [])
            context.restoreGState()
        }
    }

    static func draw(_ wallpaper: RecordingWallpaper, bundle: URL?, in rect: CGRect, context: CGContext, maxPixel: Int) -> Bool {
        if let family = wallpaper.family, let seed = wallpaper.seed {
            draw(family, seed: seed, in: rect, context: context)
            return true
        }
        guard let file = wallpaper.file, let bundle, let image = ImageLoading.downsampled(bundle.appendingPathComponent(file), maxPixel: maxPixel) else { return false }
        let size = CGSize(width: image.width, height: image.height)
        let fill = max(rect.width / size.width, rect.height / size.height)
        let target = CGSize(width: size.width * fill, height: size.height * fill)
        context.saveGState()
        context.clip(to: rect)
        Renderer.drawImage(image, in: CGRect(x: rect.midX - target.width / 2, y: rect.midY - target.height / 2, width: target.width, height: target.height), ctx: context)
        context.restoreGState()
        return true
    }
}

struct WallpaperItem: Identifiable, Hashable {
    enum Source: Hashable {
        case procedural(WallpaperFamily, Int)
        case system(URL)
    }

    let id: String
    let name: String
    let source: Source

    static func procedural(_ family: WallpaperFamily, _ seed: Int) -> WallpaperItem {
        WallpaperItem(id: "\(family.rawValue):\(seed)", name: "\(family.title) \(seed + 1)", source: .procedural(family, seed))
    }

    static let generated: [WallpaperFamily: [WallpaperItem]] = Dictionary(uniqueKeysWithValues: WallpaperFamily.allCases.map { family in
        (family, (0..<WallpaperFamily.variants).map { procedural(family, $0) })
    })
}

enum WallpaperThumbnails {
    private final class Box {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 400
        return cache
    }()

    static func cached(_ item: WallpaperItem) -> CGImage? {
        cache.object(forKey: item.id as NSString)?.image
    }

    static func image(for item: WallpaperItem) async -> CGImage? {
        if let hit = cached(item) { return hit }
        let made = await Task.detached(priority: .utility) { () -> CGImage? in
            switch item.source {
            case .procedural(let family, let seed):
                return RecordingRenderer.bitmap(width: 240, height: 150, flipped: true) { context in
                    WallpaperArt.draw(family, seed: seed, in: CGRect(x: 0, y: 0, width: 240, height: 150), context: context)
                }
            case .system(let url):
                return ImageLoading.downsampled(url, maxPixel: 320)
            }
        }.value
        if let made {
            cache.setObject(Box(made), forKey: item.id as NSString)
        }
        return made
    }
}

@MainActor
final class WallpaperCatalog: ObservableObject {
    static let shared = WallpaperCatalog()

    private enum Keys {
        static let favorites = "recordingWallpaperFavorites"
        static let recents = "recordingWallpaperRecents"
    }

    @Published private(set) var system: [WallpaperItem] = []
    @Published private(set) var favorites: [String]
    @Published private(set) var recents: [String]
    private var loaded = false

    private init() {
        favorites = UserDefaults.standard.stringArray(forKey: Keys.favorites) ?? []
        recents = UserDefaults.standard.stringArray(forKey: Keys.recents) ?? []
    }

    var all: [WallpaperItem] {
        WallpaperFamily.allCases.flatMap { WallpaperItem.generated[$0] ?? [] } + system
    }

    func items(_ ids: [String]) -> [WallpaperItem] {
        let lookup = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { lookup[$0] }
    }

    func loadSystem() {
        guard !loaded else { return }
        loaded = true
        Task {
            let found = await Task.detached(priority: .utility) { () -> [WallpaperItem] in
                let folders = ["/System/Library/Desktop Pictures", "/Library/Desktop Pictures"]
                let extensions: Set<String> = ["heic", "jpg", "jpeg", "png", "tiff"]
                var items: [WallpaperItem] = []
                for folder in folders {
                    let urls = (try? FileManager.default.contentsOfDirectory(
                        at: URL(fileURLWithPath: folder, isDirectory: true),
                        includingPropertiesForKeys: [.isRegularFileKey],
                        options: [.skipsHiddenFiles]
                    )) ?? []
                    for url in urls where extensions.contains(url.pathExtension.lowercased()) {
                        items.append(WallpaperItem(id: "system:\(url.path)", name: url.deletingPathExtension().lastPathComponent, source: .system(url)))
                    }
                }
                return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }.value
            system = found
        }
    }

    func isFavorite(_ item: WallpaperItem) -> Bool {
        favorites.contains(item.id)
    }

    func toggleFavorite(_ item: WallpaperItem) {
        if let index = favorites.firstIndex(of: item.id) {
            favorites.remove(at: index)
        } else {
            favorites.insert(item.id, at: 0)
        }
        UserDefaults.standard.set(favorites, forKey: Keys.favorites)
    }

    func remember(_ item: WallpaperItem) {
        recents.removeAll { $0 == item.id }
        recents.insert(item.id, at: 0)
        recents = Array(recents.prefix(12))
        UserDefaults.standard.set(recents, forKey: Keys.recents)
    }
}

extension RecordingEditorModel {
    func setBackground(_ style: BackgroundStyle) {
        var next = project
        next.frame.background = style
        next.wallpaper = nil
        project = next
    }

    private func setWallpaper(_ wallpaper: RecordingWallpaper) {
        var next = project
        next.wallpaper = wallpaper
        if next.frame.background.isNone {
            next.frame.background = FrameSettings.fallback.background
        }
        project = next
    }

    func applyWallpaper(_ item: WallpaperItem) {
        WallpaperCatalog.shared.remember(item)
        switch item.source {
        case .procedural(let family, let seed):
            setWallpaper(RecordingWallpaper(id: item.id, name: item.name, family: family, seed: seed))
        case .system(let url):
            let name = "wallpaper-\(UUID().uuidString).jpg"
            let target = captureURL.appendingPathComponent(name)
            Task { [weak self] in
                let written = await Task.detached(priority: .userInitiated) { () -> Bool in
                    guard let image = ImageLoading.downsampled(url, maxPixel: 3840),
                          let destination = CGImageDestinationCreateWithURL(target as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
                    else { return false }
                    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
                    return CGImageDestinationFinalize(destination)
                }.value
                guard written, let self else { return }
                self.setWallpaper(RecordingWallpaper(id: item.id, name: item.name, file: name))
            }
        }
    }

    func applyRandomWallpaper() {
        if let item = WallpaperCatalog.shared.all.filter({ $0.id != project.wallpaper?.id }).randomElement() {
            applyWallpaper(item)
        }
    }
}

struct WallpaperThumb: View {
    let item: WallpaperItem
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Theme.control
            if let image = image ?? WallpaperThumbnails.cached(item) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            }
        }
        .clipped()
        .task(id: item.id) {
            image = await WallpaperThumbnails.image(for: item)
        }
    }
}

struct WallpaperGallery: View {
    @ObservedObject var model: RecordingEditorModel
    @ObservedObject private var catalog = WallpaperCatalog.shared
    @State private var query = ""

    private struct Section: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let items: [WallpaperItem]
    }

    private var sections: [Section] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        let match = { (items: [WallpaperItem]) in
            needle.isEmpty ? items : items.filter { $0.name.localizedCaseInsensitiveContains(needle) }
        }
        var list = [
            Section(id: "favorites", title: L10n.tr("video.wallpaper.favorites"), symbol: "star", items: match(catalog.items(catalog.favorites))),
            Section(id: "recents", title: L10n.tr("video.wallpaper.recents"), symbol: "clock", items: match(catalog.items(catalog.recents)))
        ]
        list += WallpaperFamily.allCases.map { family in
            Section(id: family.rawValue, title: family.title, symbol: "sparkles", items: match(WallpaperItem.generated[family] ?? []))
        }
        list.append(Section(id: "system", title: L10n.tr("video.wallpaper.system"), symbol: "desktopcomputer", items: match(catalog.system)))
        return list
    }

    var body: some View {
        let sections = sections
        ScrollViewReader { proxy in
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.dimText)
                        TextField(L10n.tr("video.wallpaper.search"), text: $query)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
                    Button {
                        model.applyRandomWallpaper()
                    } label: {
                        Label(L10n.tr("video.wallpaper.random"), systemImage: "shuffle")
                    }
                    .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                }
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(sections) { section in
                            Button {
                                withAnimation(Theme.spring) { proxy.scrollTo(section.id, anchor: .top) }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: section.symbol)
                                        .font(.system(size: 11, weight: .medium))
                                        .frame(width: 16)
                                    Text(section.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(section.items.isEmpty ? Theme.dimText : Theme.primaryText)
                                .padding(.horizontal, 6)
                                .frame(height: 26)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(ClickableButtonStyle())
                            .disabled(section.items.isEmpty)
                        }
                    }
                    .frame(width: 120)
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(sections.filter { !$0.items.isEmpty }) { section in
                                VStack(alignment: .leading, spacing: 6) {
                                    InspectorCaption(text: section.title)
                                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                                        ForEach(section.items) { item in
                                            tile(item)
                                        }
                                    }
                                }
                                .id(section.id)
                            }
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 520, height: 380)
        .onAppear { catalog.loadSystem() }
    }

    private func tile(_ item: WallpaperItem) -> some View {
        let isSelected = model.project.wallpaper?.id == item.id
        let isFavorite = catalog.isFavorite(item)
        return Button {
            model.applyWallpaper(item)
        } label: {
            WallpaperThumb(item: item)
                .aspectRatio(1.6, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .opacity(isSelected ? 1 : 0)
                )
                .overlay(alignment: .topTrailing) {
                    if isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Theme.blockText)
                            .padding(4)
                            .shadow(color: Theme.shadow, radius: 2, y: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(ClickableButtonStyle())
        .help(item.name)
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            Button(L10n.tr(isFavorite ? "video.wallpaper.unfavorite" : "video.wallpaper.favorite")) { catalog.toggleFavorite(item) }
        }
    }
}

struct RecordingBackgroundCard: View {
    enum Source: String, CaseIterable, Identifiable {
        case wallpaper, gradient, color, image

        var id: String { rawValue }

        var title: String {
            switch self {
            case .wallpaper: return L10n.tr("video.wallpaper.source")
            case .gradient: return L10n.tr("background.mode.gradient")
            case .color: return L10n.tr("background.mode.solid")
            case .image: return L10n.tr("background.mode.image")
            }
        }

        var symbol: String {
            switch self {
            case .wallpaper: return "photo.on.rectangle"
            case .gradient: return "circle.lefthalf.filled"
            case .color: return "paintpalette"
            case .image: return "photo"
            }
        }
    }

    @ObservedObject var model: RecordingEditorModel
    @ObservedObject var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked: Source?
    @State private var showsGallery = false
    @State private var failed = false

    static let liveID = "custom-recording"
    static let palette: [UInt32] = {
        var seen = Set<UInt32>()
        return BackgroundStyle.all.flatMap(\.hexColors).filter { seen.insert($0).inserted }
    }()

    private var background: BackgroundStyle { model.project.frame.background }

    private var source: Source {
        if let picked { return picked }
        if model.project.wallpaper != nil { return .wallpaper }
        if background.imageFile != nil { return .image }
        return background.hexColors.count == 1 ? .color : .gradient
    }

    var body: some View {
        InspectorCard(title: InspectorTab.background.title) {
            HStack(spacing: 6) {
                ForEach(Source.allCases) { item in
                    InspectorTile(title: item.title, symbol: item.symbol, isSelected: source == item) {
                        withAnimation(reduceMotion ? nil : Theme.spring) { picked = item }
                    }
                }
            }
            switch source {
            case .wallpaper: wallpaper
            case .gradient: gradient
            case .color: color
            case .image: image
            }
        }
    }

    private var wallpaper: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                showsGallery = true
            } label: {
                HStack(spacing: 10) {
                    Group {
                        if let current = model.project.wallpaper, let item = WallpaperCatalog.shared.items([current.id]).first {
                            WallpaperThumb(item: item)
                        } else {
                            Theme.controlActive
                        }
                    }
                    .frame(width: 48, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                    Text(model.project.wallpaper?.name ?? L10n.tr("video.wallpaper.choose"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.primaryText)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.dimText)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
                .contentShape(Rectangle())
            }
            .buttonStyle(ClickableButtonStyle())
            .popover(isPresented: $showsGallery, arrowEdge: .leading) {
                WallpaperGallery(model: model)
                    .localizedRoot()
            }
            Button {
                model.applyRandomWallpaper()
            } label: {
                Label(L10n.tr("video.wallpaper.pick_random"), systemImage: "shuffle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
        }
        .onAppear { WallpaperCatalog.shared.loadSystem() }
    }

    private var gradient: some View {
        VStack(alignment: .leading, spacing: 10) {
            BackgroundPicker(
                library: library,
                selectedID: model.project.wallpaper == nil ? background.id : nil,
                columns: 5,
                styles: library.backgrounds.filter { $0.isNone || ($0.imageFile == nil && $0.hexColors.count > 1) },
                allowsCreate: false
            ) { model.setBackground($0) }
                .inspectFrame("recording.background")
            HStack(spacing: 8) {
                InspectorCaption(text: L10n.tr("video.background.colors"))
                Spacer(minLength: 8)
                well(0)
                well(1)
            }
            hueSlider
        }
    }

    private var color: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(Self.palette, id: \.self) { hex in
                    let isSelected = model.project.wallpaper == nil && background.hexColors == [hex]
                    Button {
                        model.setBackground(BackgroundStyle(id: Self.liveID, name: BackgroundStyle.solidName, hexColors: [hex]))
                    } label: {
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(Color(nsColor: BackgroundStyle.rgb(hex)))
                            .frame(height: 26)
                            .padding(2)
                            .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(isSelected ? Theme.ring : Color.clear))
                    }
                    .buttonStyle(ClickableButtonStyle())
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            HStack(spacing: 8) {
                InspectorCaption(text: L10n.tr("background.mode.solid"))
                Spacer(minLength: 8)
                well(nil)
            }
            hueSlider
        }
    }

    private var image: some View {
        VStack(alignment: .leading, spacing: 10) {
            let images = library.backgrounds.filter { $0.imageFile != nil }
            if !images.isEmpty {
                BackgroundPicker(
                    library: library,
                    selectedID: model.project.wallpaper == nil ? background.id : nil,
                    columns: 5,
                    styles: images,
                    allowsCreate: false
                ) { model.setBackground($0) }
            }
            Text(failed ? L10n.tr("background.open_failed") : L10n.tr("background.image_note"))
                .font(.system(size: 11))
                .foregroundStyle(failed ? Theme.danger : Theme.dimText)
            Button(L10n.tr("background.choose_image")) {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.image]
                panel.allowsMultipleSelection = false
                panel.prompt = L10n.tr("background.use")
                guard panel.runModal() == .OK, let url = panel.url else { return }
                if let style = library.importBackgroundImage(from: url) {
                    failed = false
                    model.setBackground(style)
                } else {
                    failed = true
                }
            }
            .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
        }
    }

    private var liveColors: [UInt32] {
        let colors = background.hexColors
        if source == .color {
            return [colors.first ?? 0x2B2F36]
        }
        return colors.count >= 2 ? colors : [colors.first ?? 0x8E6CFF, 0x4F7BFF]
    }

    private func write(_ colors: [UInt32]) {
        let name = colors.count == 1 ? BackgroundStyle.solidName : BackgroundStyle.gradientName
        model.setBackground(BackgroundStyle(id: Self.liveID, name: name, hexColors: colors))
    }

    private func well(_ index: Int?) -> some View {
        let colors = liveColors
        let position = index.map { $0 == 0 ? 0 : colors.count - 1 } ?? 0
        return ColorPicker(
            "",
            selection: Binding(
                get: { Color(nsColor: BackgroundStyle.rgb(colors[position])) },
                set: { value in
                    var next = colors
                    next[position] = BackgroundStyle.hex(NSColor(value))
                    write(next)
                }
            ),
            supportsOpacity: false
        )
        .labelsHidden()
        .clickableCursor()
    }

    private static func hue(_ hex: UInt32) -> Double {
        Double(BackgroundStyle.rgb(hex).hueComponent)
    }

    private static func rotated(_ hex: UInt32, by delta: Double) -> UInt32 {
        let color = BackgroundStyle.rgb(hex)
        let turned = Double(color.hueComponent) + delta
        let saturation = max(color.saturationComponent, 0.35)
        return BackgroundStyle.hex(NSColor(
            hue: CGFloat(turned - turned.rounded(.down)),
            saturation: saturation,
            brightness: color.brightnessComponent,
            alpha: 1
        ))
    }

    private var hueSlider: some View {
        let colors = liveColors
        return InspectorSlider(
            title: L10n.tr("video.background.hue"),
            value: Binding(
                get: { Self.hue(colors[0]) * 360 },
                set: { value in
                    let delta = value / 360 - Self.hue(colors[0])
                    write(colors.map { Self.rotated($0, by: delta) })
                }
            ),
            range: 0...359,
            label: { "\(Int($0.rounded()))°" }
        )
    }
}
