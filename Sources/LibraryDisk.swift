import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

final class ScanCache: @unchecked Sendable {
    struct Entry {
        let revision: TimeInterval
        let createdAt: Date?
        let appBundleID: String?
        let appName: String?
        let duration: Double?
        let cloud: CloudLink?
    }

    var entries: [String: Entry] = [:]
}

private struct FileStatus {
    let isDirectory: Bool
    let bytes: Int64
    let modified: TimeInterval
    let created: Date

    init?(_ path: String) {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        self.init(info)
    }

    private init(_ info: stat) {
        isDirectory = info.st_mode & S_IFMT == S_IFDIR
        bytes = Int64(info.st_blocks) * 512
        modified = Self.seconds(info.st_mtimespec)
        created = Date(timeIntervalSince1970: Self.seconds(info.st_birthtimespec))
    }

    private static func seconds(_ time: timespec) -> TimeInterval {
        TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000
    }

    static func names(in directory: String) -> [String] {
        guard let stream = opendir(directory) else { return [] }
        defer { closedir(stream) }
        var names: [String] = []
        while let entry = readdir(stream) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if name != ".", name != ".." { names.append(name) }
        }
        return names
    }

    static func size(of directory: String) -> Int64 {
        names(in: directory).reduce(0) { total, name in
            let path = "\(directory)/\(name)"
            guard let status = FileStatus(path) else { return total }
            return total + (status.isDirectory ? size(of: path) : status.bytes)
        }
    }
}

struct LibraryDisk {
    static let captureExtension = "scrunny"
    static let recordingExtension = "scrunnyrec"
    static let originalName = "original.png"
    static let economyName = "original.webp"
    static let economyMinimumAge: TimeInterval = 60
    static let videoName = "screen.mp4"
    static let webcamName = "webcam.mov"
    static let eventsName = "events.json"
    static let projectName = "project.json"
    static let exportVideoName = "export.mp4"
    static let exportGIFName = "export.gif"
    static let exportRecordName = "export.json"
    static let metadataName = ".meta.json"
    static let thumbnailName = ".thumb-2.jpg"
    static let staleThumbnailName = ".thumb.jpg"
    static let folderMarker = ".scrunny-folder"
    static let supportName = ".scrunny"
    static let thumbnailPixels: CGFloat = 640
    static let maxFolderDepth = 2

    static let rootName = "Scrunny"

    static var pictures: URL {
        FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
    }

    static var standard = LibraryDisk(pictures: pictures)

    static func isCaptureExtension(_ ext: String) -> Bool {
        let ext = ext.lowercased()
        return ext == captureExtension || ext == recordingExtension || ext == Migration.legacyExtension
    }

    private static func isExactCaptureExtension(_ ext: String) -> Bool {
        ext == captureExtension || ext == recordingExtension || ext == Migration.legacyExtension
    }

    init(root: URL) {
        self.root = root
    }

    init(pictures: URL) {
        let current = pictures.appendingPathComponent(Self.rootName, isDirectory: true)
        let legacy = pictures.appendingPathComponent(Migration.legacyRootName, isDirectory: true)
        let files = FileManager.default
        root = !files.fileExists(atPath: current.path) && files.fileExists(atPath: legacy.path) ? legacy : current
    }

    let root: URL

    private var files: FileManager { .default }

    var supportDirectory: URL { root.appendingPathComponent(Self.supportName, isDirectory: true) }
    var backgroundsDirectory: URL { supportDirectory.appendingPathComponent("backgrounds", isDirectory: true) }
    var stickersDirectory: URL { supportDirectory.appendingPathComponent("stickers", isDirectory: true) }
    var incomingDirectory: URL { supportDirectory.appendingPathComponent("incoming", isDirectory: true) }
    var settingsURL: URL { supportDirectory.appendingPathComponent("settings.json") }
    private var legacySupportDirectory: URL { root.appendingPathComponent(Migration.legacySupportName, isDirectory: true) }

    func backgroundURL(named name: String) -> URL {
        let url = backgroundsDirectory.appendingPathComponent(name)
        let legacy = legacySupportDirectory.appendingPathComponent("backgrounds/\(name)")
        return !files.fileExists(atPath: url.path) && files.fileExists(atPath: legacy.path) ? legacy : url
    }

    func stickerURL(named name: String) -> URL {
        stickersDirectory.appendingPathComponent(name)
    }

    private func hasMarker(_ folder: URL) -> Bool {
        [Self.folderMarker, Migration.legacyMarker].contains { files.fileExists(atPath: folder.appendingPathComponent($0).path) }
    }

    static func original(in capture: URL) -> URL {
        let economy = capture.appendingPathComponent(economyName)
        return FileManager.default.fileExists(atPath: economy.path) ? economy : capture.appendingPathComponent(originalName)
    }

    static func video(in capture: URL) -> URL { capture.appendingPathComponent(videoName) }
    static func webcam(in capture: URL) -> URL { capture.appendingPathComponent(webcamName) }
    static func events(in capture: URL) -> URL { capture.appendingPathComponent(eventsName) }
    static func project(in capture: URL) -> URL { capture.appendingPathComponent(projectName) }
    static func isVideo(_ capture: URL) -> Bool { capture.pathExtension == recordingExtension }
    static func exported(in capture: URL, format: ExportFormat) -> URL {
        capture.appendingPathComponent(format == .mp4 ? exportVideoName : exportGIFName)
    }
    static func exportRecord(in capture: URL) -> URL { capture.appendingPathComponent(exportRecordName) }
    static func latestExport(in capture: URL) -> (url: URL, date: Date)? {
        [exportVideoName, exportGIFName]
            .map { capture.appendingPathComponent($0) }
            .compactMap { url in
                (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate.map { (url, $0) }
            }
            .max { $0.1 < $1.1 }
    }
    static func shareableVideo(in capture: URL) -> URL { latestExport(in: capture)?.url ?? video(in: capture) }
    static func media(in capture: URL) -> URL { isVideo(capture) ? video(in: capture) : original(in: capture) }
    static func metadata(in capture: URL) -> URL { capture.appendingPathComponent(metadataName) }
    static func thumbnail(in capture: URL) -> URL { capture.appendingPathComponent(thumbnailName) }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    func prepare() throws {
        try files.createDirectory(at: backgroundsDirectory, withIntermediateDirectories: true)
        try files.createDirectory(at: incomingDirectory, withIntermediateDirectories: true)
    }

    private func isRealDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true
    }

    private func samePath(_ a: URL, _ b: URL) -> Bool {
        a.resolvingSymlinksInPath().standardizedFileURL.path == b.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private func depthBelowRoot(_ directory: URL) -> Int? {
        var current = directory
        for depth in 0...Self.maxFolderDepth {
            if samePath(current, root) { return depth }
            let name = current.lastPathComponent
            guard !name.hasPrefix("."), !Self.isCaptureExtension(current.pathExtension) else { return nil }
            current = current.deletingLastPathComponent()
        }
        return nil
    }

    func directory(forFolder folder: String?) -> URL? {
        guard let folder else { return root }
        let components = folder.components(separatedBy: "/")
        guard components.count <= Self.maxFolderDepth else { return nil }
        var url = root
        for component in components {
            guard !component.isEmpty, !component.hasPrefix(".") else { return nil }
            guard !Self.isCaptureExtension((component as NSString).pathExtension) else { return nil }
            url.appendPathComponent(component, isDirectory: true)
            guard isRealDirectory(url) else { return nil }
        }
        return url
    }

    func isOwnedCapture(_ url: URL) -> Bool {
        guard Self.isExactCaptureExtension(url.pathExtension), !url.lastPathComponent.hasPrefix(".") else { return false }
        guard isRealDirectory(url), hasMedia(url) else { return false }
        return depthBelowRoot(url.deletingLastPathComponent()) != nil
    }

    private func hasMedia(_ capture: URL) -> Bool {
        files.fileExists(atPath: (Self.isVideo(capture) ? Self.video(in: capture) : Self.original(in: capture)).path)
    }

    private func isInsideRoot(_ url: URL) -> Bool {
        depthBelowRoot(url.deletingLastPathComponent()) != nil
    }

    func scan(cache: ScanCache) -> LibrarySnapshot {
        var snapshot = LibrarySnapshot()
        var seen: [String: ScanCache.Entry] = [:]
        scan(root, folder: nil, depth: 0, cache: cache, seen: &seen, into: &snapshot)
        snapshot.folders.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        cache.entries = seen
        return snapshot
    }

    private func scan(
        _ directory: URL,
        folder: String?,
        depth: Int,
        cache: ScanCache,
        seen: inout [String: ScanCache.Entry],
        into snapshot: inout LibrarySnapshot
    ) {
        let parent = directory.path
        for name in FileStatus.names(in: parent) where !name.hasPrefix(".") {
            guard FileStatus("\(parent)/\(name)")?.isDirectory == true else { continue }
            let url = directory.appendingPathComponent(name, isDirectory: true)
            if Self.isExactCaptureExtension(url.pathExtension) {
                if let item = item(at: url, folder: folder, cache: cache, seen: &seen) {
                    snapshot.items.append(item)
                }
            } else if depth < Self.maxFolderDepth, !Self.isCaptureExtension(url.pathExtension) {
                let path = folder.map { "\($0)/\(name)" } ?? name
                snapshot.folders.append(FolderInfo(path: path, marker: readMarker(url) ?? FolderMarker()))
                scan(url, folder: path, depth: depth + 1, cache: cache, seen: &seen, into: &snapshot)
            }
        }
    }

    private func item(
        at url: URL,
        folder: String?,
        cache: ScanCache,
        seen: inout [String: ScanCache.Entry]
    ) -> CaptureItem? {
        let path = url.path
        let status = { (name: String) in FileStatus("\(path)/\(name)") }
        let isVideo = Self.isVideo(url)
        guard let original = isVideo ? status(Self.videoName) : status(Self.economyName) ?? status(Self.originalName) else { return nil }
        let metadata = status(Self.metadataName)
        let exportDate = isVideo ? [Self.exportVideoName, Self.exportGIFName].compactMap { status($0)?.modified }.max() ?? 0 : 0
        let revision = max(metadata?.modified ?? 0, exportDate)
        let entry: ScanCache.Entry
        if let cached = cache.entries[path], cached.revision == revision {
            entry = cached
        } else {
            let stored = metadata == nil ? nil : readMetadata(at: url)
            let source = stored?.source
            entry = ScanCache.Entry(
                revision: revision,
                createdAt: stored?.createdAt,
                appBundleID: source?.windowBundleID ?? source?.appBundleID,
                appName: source?.windowBundleID == nil ? source?.appName : (source?.windowAppName ?? source?.windowBundleID.flatMap(AppIcons.name)),
                duration: stored?.duration,
                cloud: stored?.cloud
            )
        }
        seen[path] = entry
        return CaptureItem(
            url: url,
            folder: folder,
            createdAt: entry.createdAt ?? original.created,
            bytes: FileStatus.size(of: path),
            revision: revision,
            appBundleID: entry.appBundleID,
            appName: entry.appName,
            isVideo: isVideo,
            duration: isVideo ? (entry.duration ?? 0) : nil,
            cloud: entry.cloud
        )
    }

    func readMetadata(at capture: URL) -> CaptureMetadata? {
        guard let data = try? Data(contentsOf: Self.metadata(in: capture)) else { return nil }
        return try? Self.decoder.decode(CaptureMetadata.self, from: data)
    }

    func writeMetadata(_ metadata: CaptureMetadata, at capture: URL) throws {
        guard isOwnedCapture(capture) else { throw LibraryError.notOwned }
        try Self.encoder.encode(metadata).write(to: Self.metadata(in: capture), options: .atomic)
    }

    func metadataOrDefault(at capture: URL, defaultFrame: FrameSettings) -> CaptureMetadata {
        if let metadata = readMetadata(at: capture) {
            return metadata
        }
        let originalURL = Self.original(in: capture)
        let created = (try? originalURL.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()
        let scale = ImageLoading.info(originalURL)?.dpiScale ?? 1
        return CaptureMetadata(createdAt: created, pixelScale: Double(scale), frame: defaultFrame, annotations: [])
    }

    func scene(for capture: URL, defaultFrame: FrameSettings, maxPixel: Int? = nil) -> Scene? {
        let originalURL = Self.original(in: capture)
        guard let size = ImageLoading.info(originalURL)?.size else { return nil }
        let image: CGImage?
        if let maxPixel, CGFloat(maxPixel) < max(size.width, size.height) {
            image = ImageLoading.downsampled(originalURL, maxPixel: maxPixel)
        } else {
            image = ImageLoading.full(originalURL)
        }
        guard let image else { return nil }
        return Scene(image: image, imageSize: size, metadata: metadataOrDefault(at: capture, defaultFrame: defaultFrame))
    }

    func originalPNG(in capture: URL) -> Data? {
        let url = Self.original(in: capture)
        guard url.lastPathComponent == Self.economyName else { return try? Data(contentsOf: url) }
        guard let image = ImageLoading.full(url) else { return nil }
        let scale = max(readMetadata(at: capture)?.pixelScale ?? 1, 1)
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: Double(image.width) / scale, height: Double(image.height) / scale)
        return rep.representation(using: .png, properties: [:])
    }

    func economize(_ capture: URL) -> Int64 {
        let png = capture.appendingPathComponent(Self.originalName)
        let webp = capture.appendingPathComponent(Self.economyName)
        let staging = capture.appendingPathComponent(".economy.webp")
        let keys: Set<URLResourceKey> = [.fileSizeKey, .creationDateKey, .contentModificationDateKey]
        guard
            let source = try? png.resourceValues(forKeys: keys),
            isOwnedCapture(capture), !Self.isVideo(capture),
            let size = source.fileSize, let modified = source.contentModificationDate
        else { return 0 }
        if let stored = (try? webp.resourceValues(forKeys: keys))?.fileSize {
            try? files.removeItem(at: png)
            return Int64(size - stored)
        }
        guard
            Date().timeIntervalSince(modified) > Self.economyMinimumAge,
            let metadata = readMetadata(at: capture), metadata.cloud == nil,
            let image = ImageLoading.full(png),
            let data = WebPEncoder.encode(image), data.count < size
        else { return 0 }
        do {
            try data.write(to: staging)
            guard let stored = ImageLoading.full(staging), WebPEncoder.matches(image, stored) else {
                try? files.removeItem(at: staging)
                return 0
            }
            try files.setAttributes([.creationDate: source.creationDate ?? modified, .modificationDate: modified], ofItemAtPath: staging.path)
            try files.moveItem(at: staging, to: webp)
            try files.removeItem(at: png)
        } catch {
            try? files.removeItem(at: staging)
            return 0
        }
        return Int64(size - data.count)
    }

    func storeCapture(from temporary: URL, metadata: CaptureMetadata) throws -> URL {
        try prepare()
        let isVideo = temporary.pathExtension == Self.recordingExtension
        let ext = isVideo ? Self.recordingExtension : Self.captureExtension
        let staging = incomingDirectory.appendingPathComponent("\(UUID().uuidString).\(ext)", isDirectory: true)
        if isVideo {
            try files.moveItem(at: temporary, to: staging)
        } else {
            try files.createDirectory(at: staging, withIntermediateDirectories: false)
            try files.moveItem(at: temporary, to: Self.original(in: staging))
        }
        try? Self.encoder.encode(metadata).write(to: Self.metadata(in: staging), options: .atomic)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let base = L10n.tr(isVideo ? "library.recording_name" : "library.capture_name", formatter.string(from: metadata.createdAt))
        let destination = Self.uniqueURL(in: root, base: base, ext: ext)
        try files.moveItem(at: staging, to: destination)
        return destination
    }

    static func isImportableVideo(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
    }

    func importMedia(
        from source: URL,
        named name: String?,
        toFolder folder: String?,
        frame: FrameSettings,
        progress: (Double) -> Void = { _ in }
    ) -> URL? {
        defer { progress(1) }
        let isVideo = Self.isImportableVideo(source)
        let media = ProjectFile.isProject(source)
            ? stageProject(from: source, progress: progress)
            : isVideo ? stageVideo(from: source, progress: progress) : stageImage(from: source)
        guard let staged = media else { return nil }
        var metadata = CaptureMetadata(createdAt: Date(), pixelScale: staged.scale, frame: frame, annotations: [])
        metadata.duration = staged.duration
        guard var stored = try? storeCapture(from: staged.url, metadata: metadata) else {
            try? files.removeItem(at: staged.url)
            return nil
        }
        if let name, let renamed = try? renameCapture(stored, to: name) {
            stored = renamed.destination
        }
        if folder != nil, let moved = try? moveCapture(stored, toFolder: folder) {
            stored = moved.destination
        }
        return stored
    }

    private func stageImage(from source: URL) -> (url: URL, scale: Double, duration: Double?)? {
        let temporary = files.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        guard
            let info = ImageLoading.info(source),
            let image = ImageLoading.downsampled(source, maxPixel: Int(max(info.size.width, info.size.height))),
            let destination = CGImageDestinationCreateWithURL(temporary as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return (temporary, Double(info.dpiScale ?? 1), nil)
    }

    private func stageProject(from source: URL, progress: (Double) -> Void) -> (url: URL, scale: Double, duration: Double?)? {
        guard let unpacked = try? ProjectFile.unpack(source, into: self, progress: progress) else { return nil }
        let asset = AVURLAsset(url: Self.video(in: unpacked.bundle))
        let seconds = asset.duration.seconds
        guard seconds.isFinite, seconds > 0, !asset.tracks(withMediaType: .video).isEmpty else {
            try? files.removeItem(at: unpacked.bundle)
            return nil
        }
        return (unpacked.bundle, unpacked.scale, seconds)
    }

    private func stageVideo(from source: URL, progress: (Double) -> Void) -> (url: URL, scale: Double, duration: Double?)? {
        let asset = AVURLAsset(url: source)
        let seconds = asset.duration.seconds
        guard seconds.isFinite, seconds > 0, let track = asset.tracks(withMediaType: .video).first else { return nil }
        let upright = track.preferredTransform.isIdentity
        let bundle = files.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(Self.recordingExtension)", isDirectory: true)
        let target = Self.video(in: bundle)
        guard (try? files.createDirectory(at: bundle, withIntermediateDirectories: true)) != nil else { return nil }
        let copied = upright && ["mp4", "m4v"].contains(source.pathExtension.lowercased())
            ? (try? files.copyItem(at: source, to: target)) != nil
            : Self.exportMP4(asset, to: target, upright: upright, progress: progress)
        guard copied else {
            try? files.removeItem(at: bundle)
            return nil
        }
        return (bundle, 2, seconds)
    }

    private static func exportMP4(_ asset: AVAsset, to target: URL, upright: Bool, progress: (Double) -> Void) -> Bool {
        for preset in (upright ? [AVAssetExportPresetPassthrough] : []) + [AVAssetExportPresetHighestQuality] {
            guard let session = AVAssetExportSession(asset: asset, presetName: preset), session.supportedFileTypes.contains(.mp4) else { continue }
            try? FileManager.default.removeItem(at: target)
            session.outputURL = target
            session.outputFileType = .mp4
            if !upright {
                session.videoComposition = AVMutableVideoComposition(propertiesOf: asset)
            }
            let done = DispatchSemaphore(value: 0)
            session.exportAsynchronously { done.signal() }
            while done.wait(timeout: .now() + 0.2) == .timedOut {
                progress(Double(session.progress))
            }
            if session.status == .completed {
                return true
            }
        }
        return false
    }

    func recoverIncoming() {
        for incoming in [incomingDirectory, legacySupportDirectory.appendingPathComponent("incoming", isDirectory: true)] {
            for name in (try? files.contentsOfDirectory(atPath: incoming.path)) ?? [] {
                let staging = incoming.appendingPathComponent(name, isDirectory: true)
                guard Self.isExactCaptureExtension(staging.pathExtension), isRealDirectory(staging) else { continue }
                guard hasMedia(staging) else { continue }
                try? files.moveItem(at: staging, to: Self.uniqueURL(in: root, base: L10n.tr("library.capture_name.recovered"), ext: staging.pathExtension))
            }
        }
    }

    static func uniqueURL(in directory: URL, base: String, ext: String) -> URL {
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        var candidate = directory.appendingPathComponent(base + suffix)
        var index = 2
        while (try? candidate.checkResourceIsReachable()) == true {
            candidate = directory.appendingPathComponent("\(base) \(index)\(suffix)")
            index += 1
        }
        return candidate
    }

    static func sanitizedFolderName(_ raw: String) -> String? {
        var name = raw.precomposedStringWithCanonicalMapping
            .components(separatedBy: CharacterSet.controlCharacters.union(.newlines)).joined(separator: " ")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") || name.hasPrefix(" ") {
            name.removeFirst()
        }
        name = String(name.prefix(60))
        while name.utf8.count > 200 {
            name.removeLast()
        }
        if isCaptureExtension((name as NSString).pathExtension) {
            name = (name as NSString).deletingPathExtension + " \((name as NSString).pathExtension)"
        }
        name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    private func availableFolderName(_ raw: String, in parent: URL, excluding current: String?) throws -> String {
        guard let base = Self.sanitizedFolderName(raw) else { throw LibraryError.invalidName }
        let key = { (name: String) in name.folding(options: [.caseInsensitive], locale: nil) }
        var taken = Set(((try? files.contentsOfDirectory(atPath: parent.path)) ?? []).map(key))
        if let current {
            taken.remove(key(current))
        }
        var candidate = base
        var index = 2
        while taken.contains(key(candidate)) {
            candidate = "\(base) \(index)"
            index += 1
        }
        return candidate
    }

    private func markFolder(_ url: URL, marker: FolderMarker = FolderMarker()) {
        try? Self.encoder.encode(marker).write(to: url.appendingPathComponent(Self.folderMarker), options: .atomic)
    }

    private func readMarker(_ url: URL) -> FolderMarker? {
        for name in [Self.folderMarker, Migration.legacyMarker] {
            if let data = try? Data(contentsOf: url.appendingPathComponent(name)) {
                return try? Self.decoder.decode(FolderMarker.self, from: data)
            }
        }
        return nil
    }

    func setFolderColor(_ color: UInt32?, folder: String) {
        guard let url = directory(forFolder: folder) else { return }
        guard hasMarker(url) else { return }
        var marker = readMarker(url) ?? FolderMarker()
        marker.color = color ?? marker.bundleID.flatMap(AppIcons.dominantColor)
        markFolder(url, marker: marker)
    }

    func ensureFolder(_ destination: OrganizeDestination, created: inout [String]) throws -> String {
        var path: [String] = []
        var parent = root
        for (index, component) in destination.components.enumerated() {
            let key = { (name: String) in name.folding(options: [.caseInsensitive], locale: nil) }
            let existing = ((try? files.contentsOfDirectory(atPath: parent.path)) ?? []).first {
                key($0) == key(component) && directory(forFolder: (path + [$0]).joined(separator: "/")) != nil
            }
            if let existing {
                path.append(existing)
            } else {
                let name = try availableFolderName(component, in: parent, excluding: nil)
                let url = parent.appendingPathComponent(name, isDirectory: true)
                try files.createDirectory(at: url, withIntermediateDirectories: false)
                let bundleID = index == 0 ? destination.bundleID : nil
                markFolder(url, marker: FolderMarker(color: destination.bundleID.flatMap(AppIcons.dominantColor), bundleID: bundleID))
                path.append(name)
                created.append(path.joined(separator: "/"))
            }
            parent.appendPathComponent(path[index], isDirectory: true)
        }
        return path.joined(separator: "/")
    }

    func organize(_ plan: OrganizePlan) -> (moved: [Relocation], created: [String]) {
        var created: [String] = []
        var moved: [Relocation] = []
        for move in plan.moves {
            guard let folder = try? ensureFolder(move.destination, created: &created) else { continue }
            if let relocation = try? moveCapture(move.capture, toFolder: folder, byUser: false) {
                moved.append(relocation)
            }
        }
        return (moved, created)
    }

    func organizePlan(for captures: [URL], rules: [OrganizeRule]) -> OrganizePlan {
        var plan = OrganizePlan()
        for capture in captures {
            guard let metadata = readMetadata(at: capture), !metadata.placedByUser else { continue }
            if let destination = Organizer.destination(for: metadata.source, rules: rules) {
                plan.moves.append((capture, destination))
            }
        }
        return plan
    }

    func createFolder(named raw: String) throws -> String {
        let name = try availableFolderName(raw, in: root, excluding: nil)
        let url = root.appendingPathComponent(name, isDirectory: true)
        try files.createDirectory(at: url, withIntermediateDirectories: false)
        markFolder(url)
        return name
    }

    func renameFolder(_ folder: String, to raw: String) throws -> (name: String, relocation: Relocation?) {
        guard let source = directory(forFolder: folder) else { throw LibraryError.missingFolder }
        let parent = source.deletingLastPathComponent()
        let current = source.lastPathComponent
        let name = try availableFolderName(raw, in: parent, excluding: current)
        guard name != current else { return (folder, nil) }
        let destination = parent.appendingPathComponent(name, isDirectory: true)
        guard rename(source.path, destination.path) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
        let path = (folder.components(separatedBy: "/").dropLast() + [name]).joined(separator: "/")
        return (path, Relocation(origin: source, destination: destination))
    }

    func moveCapture(_ capture: URL, toFolder folder: String?, byUser: Bool = true) throws -> Relocation? {
        guard isOwnedCapture(capture) else { throw LibraryError.notOwned }
        guard let target = directory(forFolder: folder) else { throw LibraryError.missingFolder }
        guard !samePath(capture.deletingLastPathComponent(), target) else { return nil }
        let base = capture.deletingPathExtension().lastPathComponent
        let destination = Self.uniqueURL(in: target, base: base, ext: capture.pathExtension)
        try files.moveItem(at: capture, to: destination)
        let previous = setPlacedByUser(byUser, at: destination)
        return Relocation(origin: capture, destination: destination, previouslyPlacedByUser: previous)
    }

    func renameCapture(_ capture: URL, to raw: String) throws -> Relocation? {
        guard isOwnedCapture(capture) else { throw LibraryError.notOwned }
        guard let base = Self.sanitizedFolderName(raw) else { throw LibraryError.invalidName }
        let current = capture.deletingPathExtension().lastPathComponent
        guard base != current else { return nil }
        let parent = capture.deletingLastPathComponent()
        let destination: URL
        if base.folding(options: [.caseInsensitive], locale: nil) == current.folding(options: [.caseInsensitive], locale: nil) {
            destination = parent.appendingPathComponent("\(base).\(capture.pathExtension)", isDirectory: true)
        } else {
            destination = Self.uniqueURL(in: parent, base: base, ext: capture.pathExtension)
        }
        guard rename(capture.path, destination.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        return Relocation(origin: capture, destination: destination)
    }

    func storeText(_ text: String, at capture: URL) {
        guard var metadata = readMetadata(at: capture), metadata.text != text else { return }
        let revision = metadataRevision(of: capture)
        metadata.text = text
        guard (try? writeMetadata(metadata, at: capture)) != nil else { return }
        if let revision {
            try? files.setAttributes([.modificationDate: revision], ofItemAtPath: Self.metadata(in: capture).path)
        }
    }

    func storeCloud(_ link: CloudLink?, at capture: URL) {
        guard var metadata = readMetadata(at: capture), metadata.cloud != link else { return }
        let revision = metadataRevision(of: capture)
        metadata.cloud = link
        guard (try? writeMetadata(metadata, at: capture)) != nil else { return }
        if let revision {
            try? files.setAttributes([.modificationDate: revision], ofItemAtPath: Self.metadata(in: capture).path)
        }
    }

    @discardableResult
    private func setPlacedByUser(_ placed: Bool, at capture: URL) -> Bool? {
        guard var metadata = readMetadata(at: capture) else { return nil }
        let previous = metadata.placedByUser
        guard previous != placed else { return previous }
        let revision = metadataRevision(of: capture)
        metadata.placedByUser = placed
        guard (try? writeMetadata(metadata, at: capture)) != nil else { return nil }
        if let revision {
            try? files.setAttributes([.modificationDate: revision], ofItemAtPath: Self.metadata(in: capture).path)
        }
        return previous
    }

    func updateEdits(frame: FrameSettings, annotations: [Annotation], composition: Composition?, fallback: CaptureMetadata, at capture: URL) throws {
        var metadata = readMetadata(at: capture) ?? fallback
        metadata.frame = frame
        metadata.annotations = annotations
        metadata.composition = composition
        try writeMetadata(metadata, at: capture)
    }

    func trashCapture(_ capture: URL) throws -> Relocation {
        guard isOwnedCapture(capture) else { throw LibraryError.notOwned }
        return try trash(capture)
    }

    func trashFolderIfEmpty(_ folder: String) -> Relocation? {
        guard let url = directory(forFolder: folder) else { return nil }
        guard let contents = try? files.contentsOfDirectory(atPath: url.path) else { return nil }
        guard hasMarker(url) else { return nil }
        guard contents.allSatisfy({ [Self.folderMarker, Migration.legacyMarker, ".DS_Store"].contains($0) }) else { return nil }
        return try? trash(url)
    }

    func trashEmptyAppFolders() -> [Relocation] {
        FileStatus.names(in: root.path).compactMap { name in
            guard let url = directory(forFolder: name), readMarker(url)?.bundleID != nil else { return nil }
            return trashFolderIfEmpty(name)
        }
    }

    private func trash(_ url: URL) throws -> Relocation {
        var result: NSURL?
        #if DEMO
        let bin = files.temporaryDirectory.appendingPathComponent("ScrunnyDemoTrash-\(ProcessInfo.processInfo.processIdentifier)/\(UUID().uuidString)")
        try files.createDirectory(at: bin, withIntermediateDirectories: true)
        result = bin.appendingPathComponent(url.lastPathComponent) as NSURL
        try files.moveItem(at: url, to: bin.appendingPathComponent(url.lastPathComponent))
        #else
        try files.trashItem(at: url, resultingItemURL: &result)
        #endif
        guard let destination = result as URL? else { throw CocoaError(.fileNoSuchFile) }
        return Relocation(origin: url, destination: destination)
    }

    func restore(_ relocation: Relocation) throws -> Relocation {
        guard isInsideRoot(relocation.origin) else { throw LibraryError.notOwned }
        let parent = relocation.origin.deletingLastPathComponent()
        if !files.fileExists(atPath: parent.path) {
            try files.createDirectory(at: parent, withIntermediateDirectories: true)
            markFolder(parent)
        }
        var target = relocation.origin
        if (try? target.checkResourceIsReachable()) == true {
            target = Self.uniqueURL(in: parent, base: target.deletingPathExtension().lastPathComponent, ext: target.pathExtension)
        }
        try files.moveItem(at: relocation.destination, to: target)
        if let placed = relocation.previouslyPlacedByUser {
            setPlacedByUser(placed, at: target)
        }
        return Relocation(origin: relocation.destination, destination: target)
    }

    func readSettings() -> LibrarySettings? {
        for url in [settingsURL, legacySupportDirectory.appendingPathComponent("settings.json")] {
            if let data = try? Data(contentsOf: url) {
                return try? Self.decoder.decode(LibrarySettings.self, from: data)
            }
        }
        return nil
    }

    func writeSettings(_ settings: LibrarySettings) throws {
        try prepare()
        try Self.encoder.encode(settings).write(to: settingsURL, options: .atomic)
    }

    func importBackgroundImage(from source: URL) throws -> String {
        try prepare()
        guard ImageLoading.downsampled(source, maxPixel: 64) != nil else { throw CocoaError(.fileReadCorruptFile) }
        let ext = source.pathExtension.isEmpty ? "img" : source.pathExtension.lowercased()
        let name = "\(UUID().uuidString).\(ext)"
        try files.copyItem(at: source, to: backgroundsDirectory.appendingPathComponent(name))
        return name
    }

    func importSticker(from source: URL) throws -> String {
        try prepare()
        guard ImageLoading.downsampled(source, maxPixel: 64) != nil else { throw CocoaError(.fileReadCorruptFile) }
        try files.createDirectory(at: stickersDirectory, withIntermediateDirectories: true)
        let ext = source.pathExtension.isEmpty ? "png" : source.pathExtension.lowercased()
        let name = "\(UUID().uuidString).\(ext)"
        try files.copyItem(at: source, to: stickersDirectory.appendingPathComponent(name))
        return name
    }

    func freshThumbnail(for capture: URL) -> CGImage? {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let url = Self.thumbnail(in: capture)
        guard let date = (try? url.resourceValues(forKeys: keys))?.contentModificationDate else { return nil }
        let exports = Self.isVideo(capture) ? [Self.exported(in: capture, format: .mp4), Self.exported(in: capture, format: .gif)] : []
        for source in [Self.metadata(in: capture), Self.original(in: capture), Self.video(in: capture)] + exports {
            if let other = (try? source.resourceValues(forKeys: keys))?.contentModificationDate, other > date {
                return nil
            }
        }
        return ImageLoading.downsampled(url, maxPixel: Int(Self.thumbnailPixels))
    }

    @discardableResult
    func renderThumbnail(for capture: URL, defaultFrame: FrameSettings) -> CGImage? {
        let revision = metadataRevision(of: capture)
        if Self.isVideo(capture) {
            return renderVideoThumbnail(for: capture, revision: revision)
        }
        guard let scene = scene(for: capture, defaultFrame: defaultFrame, maxPixel: Int(Self.thumbnailPixels)) else { return nil }
        let size = scene.canvasSize
        let scale = min(1, Self.thumbnailPixels / max(size.width, size.height, 1))
        guard let image = Renderer.renderImage(scene, scale: scale, matte: BackgroundStyle.rgb(0x17191D).cgColor) else { return nil }
        let rep = NSBitmapImageRep(cgImage: image)
        if let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.84]),
           revision == metadataRevision(of: capture), isOwnedCapture(capture) {
            try? data.write(to: Self.thumbnail(in: capture), options: .atomic)
            try? files.removeItem(at: capture.appendingPathComponent(Self.staleThumbnailName))
        }
        return image
    }

    private func renderVideoThumbnail(for capture: URL, revision: Date?) -> CGImage? {
        let source = Self.shareableVideo(in: capture)
        let frame = source.pathExtension.lowercased() == "gif"
            ? ImageLoading.downsampled(source, maxPixel: Int(Self.thumbnailPixels))
            : VideoFiles.firstFrame(source, maxPixel: Self.thumbnailPixels)
        guard let image = frame else { return nil }
        let rep = NSBitmapImageRep(cgImage: image)
        if let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.84]),
           revision == metadataRevision(of: capture), isOwnedCapture(capture) {
            try? data.write(to: Self.thumbnail(in: capture), options: .atomic)
        }
        return image
    }

    private func metadataRevision(of capture: URL) -> Date? {
        (try? Self.metadata(in: capture).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
}
