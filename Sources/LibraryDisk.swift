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
    private static let folderClutter = [folderMarker, Migration.legacyMarker, ".DS_Store"]
    static let supportName = ".scrunny"
    static let thumbnailPixels: CGFloat = 640
    static let maxFolderDepth = 2

    static let rootName = "Scrunny"

    static var pictures: URL {
        FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
    }

    static var projectsRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Scrunny Projects", isDirectory: true)
    }

    static var standard = LibraryDisk(root: projectsRoot)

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
        bases.forEach { _ = try? ensureDirectory([], in: $0) }
    }

    private func isRealDirectory(_ url: URL) -> Bool {
        FileStatus(url.path)?.isDirectory == true
    }

    private func samePath(_ a: URL, _ b: URL) -> Bool {
        a.resolvingSymlinksInPath().standardizedFileURL.path == b.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private static func nameKey(_ name: String) -> String {
        name.folding(options: [.caseInsensitive], locale: nil)
    }

    private var bases: [URL] { [base(video: false), base(video: true)] }

    private func base(video: Bool) -> URL {
        root.appendingPathComponent(video ? ProjectLayout.models : ProjectLayout.pictures, isDirectory: true)
    }

    private func location(of directory: URL) -> (base: URL, components: [String])? {
        var current = directory
        var components: [String] = []
        while FileStatus(current.path)?.isDirectory != false {
            if let base = bases.first(where: { samePath(current, $0) }) {
                return FileStatus(base.path)?.isDirectory == false ? nil : (base, components)
            }
            let name = current.lastPathComponent
            guard components.count < Self.maxFolderDepth, !name.hasPrefix("."), !Self.isCaptureExtension(current.pathExtension) else { return nil }
            components.insert(name, at: 0)
            current = current.deletingLastPathComponent()
        }
        return nil
    }

    func folder(of capture: URL) -> String? {
        guard let components = location(of: capture.deletingLastPathComponent())?.components, !components.isEmpty else { return nil }
        return components.joined(separator: "/")
    }

    private func child(named name: String, of parent: URL) -> URL? {
        guard !name.hasPrefix("."), !Self.isCaptureExtension((name as NSString).pathExtension) else { return nil }
        let matches = FileStatus.names(in: parent.path).filter { Self.nameKey($0) == Self.nameKey(name) }
        guard let match = matches.first(where: { $0 == name }) ?? matches.first else { return nil }
        let url = parent.appendingPathComponent(match, isDirectory: true)
        return isRealDirectory(url) ? url : nil
    }

    private func directories(forFolder folder: String) -> [URL] {
        let components = folder.components(separatedBy: "/")
        guard components.count <= Self.maxFolderDepth else { return [] }
        return bases.filter(isRealDirectory).compactMap { base in
            components.reduce(base as URL?) { parent, name in parent.flatMap { child(named: name, of: $0) } }
        }
    }

    private func parents(of components: [String]) -> [URL] {
        components.count < 2 ? bases : directories(forFolder: components.dropLast().joined(separator: "/"))
    }

    private func ensureDirectory(_ components: [String], in base: URL, bundleID: String? = nil) throws -> URL {
        if !isRealDirectory(base) {
            try files.createDirectory(at: base, withIntermediateDirectories: true)
            guard isRealDirectory(base) else { throw LibraryError.missingFolder }
        }
        var url = base
        for (index, component) in components.enumerated() {
            if let existing = child(named: component, of: url) {
                url = existing
                continue
            }
            let twins = directories(forFolder: components[...index].joined(separator: "/"))
            let marker = twins.isEmpty
                ? FolderMarker(color: bundleID.flatMap(AppIcons.dominantColor), bundleID: index == 0 ? bundleID : nil)
                : twins.lazy.compactMap(readMarker).first ?? FolderMarker()
            url.appendPathComponent(twins.first?.lastPathComponent ?? component, isDirectory: true)
            try files.createDirectory(at: url, withIntermediateDirectories: false)
            markFolder(url, marker: marker)
        }
        return url
    }

    func capture(withID id: String) -> URL {
        let url = id.hasPrefix("/") ? URL(fileURLWithPath: id, isDirectory: true) : root.appendingPathComponent(id, isDirectory: true)
        let media = [Self.originalName, Self.economyName, Self.videoName, Self.webcamName, Self.exportVideoName, Self.exportGIFName]
        return media.contains(url.lastPathComponent) ? url.deletingLastPathComponent() : url
    }

    func isOwnedCapture(_ url: URL) -> Bool {
        guard Self.isExactCaptureExtension(url.pathExtension), !url.lastPathComponent.hasPrefix(".") else { return false }
        guard isRealDirectory(url), hasMedia(url) else { return false }
        return location(of: url.deletingLastPathComponent()) != nil
    }

    private func hasMedia(_ capture: URL) -> Bool {
        files.fileExists(atPath: (Self.isVideo(capture) ? Self.video(in: capture) : Self.original(in: capture)).path)
    }

    func scan(cache: ScanCache) -> LibrarySnapshot {
        var snapshot = LibrarySnapshot()
        var seen: [String: ScanCache.Entry] = [:]
        var indices: [String: Int] = [:]
        for base in bases where isRealDirectory(base) {
            scan(base, folder: nil, depth: 0, cache: cache, seen: &seen, indices: &indices, into: &snapshot)
        }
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
        indices: inout [String: Int],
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
                var path = folder.map { "\($0)/\(name)" } ?? name
                let marker = readMarker(url)
                if let index = indices[Self.nameKey(path)] {
                    path = snapshot.folders[index].path
                    snapshot.folders[index].marker.color = snapshot.folders[index].marker.color ?? marker?.color
                    snapshot.folders[index].marker.bundleID = snapshot.folders[index].marker.bundleID ?? marker?.bundleID
                } else {
                    indices[Self.nameKey(path)] = snapshot.folders.count
                    snapshot.folders.append(FolderInfo(path: path, marker: marker ?? FolderMarker()))
                }
                scan(url, folder: path, depth: depth + 1, cache: cache, seen: &seen, indices: &indices, into: &snapshot)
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
        let directory = try ensureDirectory([], in: base(video: isVideo))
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
        let name = L10n.tr(isVideo ? "library.recording_name" : "library.capture_name", formatter.string(from: metadata.createdAt))
        let destination = Self.uniqueURL(in: directory, base: name, ext: ext)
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
                guard hasMedia(staging), let directory = try? ensureDirectory([], in: base(video: Self.isVideo(staging))) else { continue }
                try? files.moveItem(at: staging, to: Self.uniqueURL(in: directory, base: L10n.tr("library.capture_name.recovered"), ext: staging.pathExtension))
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

    private func availableFolderName(_ raw: String, in parents: [URL], excluding current: String?) throws -> String {
        guard let base = Self.sanitizedFolderName(raw) else { throw LibraryError.invalidName }
        var taken = Set(parents.flatMap { FileStatus.names(in: $0.path) }.map(Self.nameKey))
        if let current {
            taken.remove(Self.nameKey(current))
        }
        var candidate = base
        var index = 2
        while taken.contains(Self.nameKey(candidate)) {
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
        for url in directories(forFolder: folder) where hasMarker(url) {
            var marker = readMarker(url) ?? FolderMarker()
            marker.color = color ?? marker.bundleID.flatMap(AppIcons.dominantColor)
            markFolder(url, marker: marker)
        }
    }

    func ensureFolder(_ destination: OrganizeDestination, video: Bool, created: inout [String]) throws -> String {
        var path: [String] = []
        for component in destination.components {
            if let existing = directories(forFolder: (path + [component]).joined(separator: "/")).first {
                path.append(existing.lastPathComponent)
                continue
            }
            path.append(try availableFolderName(component, in: parents(of: path + [component]), excluding: nil))
            _ = try ensureDirectory(path, in: base(video: video), bundleID: destination.bundleID)
            created.append(path.joined(separator: "/"))
        }
        return path.joined(separator: "/")
    }

    func organize(_ plan: OrganizePlan) -> (moved: [Relocation], created: [String]) {
        var created: [String] = []
        var moved: [Relocation] = []
        for move in plan.moves {
            guard let folder = try? ensureFolder(move.destination, video: Self.isVideo(move.capture), created: &created) else { continue }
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

    func createFolder(named raw: String, video: Bool = false) throws -> String {
        let name = try availableFolderName(raw, in: bases, excluding: nil)
        _ = try ensureDirectory([name], in: base(video: video))
        return name
    }

    func renameFolder(_ folder: String, to raw: String) throws -> (name: String, relocations: [Relocation]) {
        let sources = directories(forFolder: folder)
        guard let current = sources.first?.lastPathComponent else { throw LibraryError.missingFolder }
        let components = folder.components(separatedBy: "/")
        let name = try availableFolderName(raw, in: parents(of: components), excluding: current)
        var relocations: [Relocation] = []
        for source in sources where source.lastPathComponent != name {
            let destination = source.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true)
            guard rename(source.path, destination.path) == 0 else {
                relocations.reversed().forEach { _ = rename($0.destination.path, $0.origin.path) }
                throw CocoaError(.fileWriteUnknown)
            }
            relocations.append(Relocation(origin: source, destination: destination))
        }
        return ((components.dropLast() + [name]).joined(separator: "/"), relocations)
    }

    func moveCapture(_ capture: URL, toFolder folder: String?, byUser: Bool = true) throws -> Relocation? {
        guard isOwnedCapture(capture) else { throw LibraryError.notOwned }
        if let folder, directories(forFolder: folder).isEmpty { throw LibraryError.missingFolder }
        let target = try ensureDirectory(folder?.components(separatedBy: "/") ?? [], in: base(video: Self.isVideo(capture)))
        let source = capture.deletingLastPathComponent()
        guard !samePath(source, target) else { return nil }
        let destination = Self.uniqueURL(in: target, base: capture.deletingPathExtension().lastPathComponent, ext: capture.pathExtension)
        do {
            try files.moveItem(at: capture, to: destination)
        } catch {
            removeEmptyMirror(target)
            throw error
        }
        removeEmptyMirror(source)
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

    func trashExport(_ file: ExportedFile) throws -> Relocation {
        guard ExportLibrary.contains(file) else { throw LibraryError.notOwned }
        var move = try trash(file.url)
        move.exportIdentity = file.identity
        ExportLibrary.forget(file)
        return move
    }

    func trashCapture(_ capture: URL) throws -> Relocation {
        guard isOwnedCapture(capture) else { throw LibraryError.notOwned }
        let relocation = try trash(capture)
        removeEmptyMirror(capture.deletingLastPathComponent())
        return relocation
    }

    private func isEmptyFolder(_ url: URL) -> Bool {
        guard hasMarker(url), let contents = try? files.contentsOfDirectory(atPath: url.path) else { return false }
        return contents.allSatisfy(Self.folderClutter.contains)
    }

    func removeEmptyMirror(_ directory: URL) {
        guard let components = location(of: directory)?.components, !components.isEmpty, isEmptyFolder(directory) else { return }
        let twins = directories(forFolder: components.joined(separator: "/")).filter { !samePath($0, directory) }
        guard twins.contains(where: hasMarker) else { return }
        let marker = readMarker(directory) ?? FolderMarker()
        Self.folderClutter.forEach { unlink(directory.appendingPathComponent($0).path) }
        guard rmdir(directory.path) == 0 else {
            markFolder(directory, marker: marker)
            return
        }
        removeEmptyMirror(directory.deletingLastPathComponent())
    }

    func trashFolderIfEmpty(_ folder: String) -> [Relocation] {
        let urls = directories(forFolder: folder)
        guard urls.allSatisfy(isEmptyFolder) else { return [] }
        return urls.compactMap { try? trash($0) }
    }

    func trashEmptyAppFolders() -> [Relocation] {
        bases.filter(isRealDirectory).flatMap { base in
            FileStatus.names(in: base.path).flatMap { name -> [Relocation] in
                let url = base.appendingPathComponent(name, isDirectory: true)
                guard !name.hasPrefix("."), !Self.isCaptureExtension(url.pathExtension), isRealDirectory(url) else { return [] }
                return readMarker(url)?.bundleID != nil && isEmptyFolder(url) ? trashFolderIfEmpty(name) : []
            }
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
        if let identity = relocation.exportIdentity {
            let origin = relocation.origin
            let parent = origin.deletingLastPathComponent()
            guard ExportedFile(relocation.destination)?.identity == identity,
                  parent.resolvingSymlinksInPath().path == parent.path else { throw LibraryError.notOwned }
            let target = Self.uniqueURL(in: parent, base: origin.deletingPathExtension().lastPathComponent, ext: origin.pathExtension)
            try files.moveItem(at: relocation.destination, to: target)
            ExportLibrary.register(target)
            return Relocation(origin: relocation.destination, destination: target)
        }
        guard let location = location(of: relocation.origin.deletingLastPathComponent()) else { throw LibraryError.notOwned }
        let parent = try ensureDirectory(location.components, in: location.base)
        var target = parent.appendingPathComponent(relocation.origin.lastPathComponent, isDirectory: true)
        if (try? target.checkResourceIsReachable()) == true {
            target = Self.uniqueURL(in: parent, base: target.deletingPathExtension().lastPathComponent, ext: target.pathExtension)
        }
        try files.moveItem(at: relocation.destination, to: target)
        removeEmptyMirror(relocation.destination.deletingLastPathComponent())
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
