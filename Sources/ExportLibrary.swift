import Foundation

struct ExportedFile: Identifiable, Hashable {
    let url: URL
    let identity: String
    let modified: Date
    let bytes: Int64
    var id: URL { url }

    init?(_ url: URL) {
        guard url.isFileURL, !url.lastPathComponent.hasPrefix("."),
              ["mp4", "gif"].contains(url.pathExtension.lowercased()) else { return nil }
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        let resolved = url.resolvingSymlinksInPath()
        guard !resolved.deletingLastPathComponent().pathComponents.contains(where: {
            LibraryDisk.isCaptureExtension(($0 as NSString).pathExtension)
        }) else { return nil }
        self.url = resolved
        identity = "\(info.st_ino)-\(info.st_birthtimespec.tv_sec)-\(info.st_birthtimespec.tv_nsec)"
        modified = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9)
        bytes = info.st_size
    }
}

enum ExportLibrary {
    static let changed = Notification.Name("ScrunnyExportsChanged")
    private static let key = "externalRecordingExports"
    private static let lock = NSLock()

    private static var external: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func register(_ url: URL) {
        guard let file = ExportedFile(url) else { return }
        if file.url.deletingLastPathComponent().path != Exporter.defaultRecordingsFolder.resolvingSymlinksInPath().path {
            lock.withLock { external[file.url.path] = file.identity }
        }
        notify()
    }

    static func forget(_ file: ExportedFile) {
        lock.withLock {
            if external[file.url.path] == file.identity { external[file.url.path] = nil }
        }
        notify()
    }

    private static func notify() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
    }

    static func contains(_ file: ExportedFile) -> Bool {
        guard ExportedFile(file.url) == file else { return false }
        let folder = Exporter.defaultRecordingsFolder
        var info = stat()
        if lstat(folder.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
           file.url.deletingLastPathComponent().path == folder.resolvingSymlinksInPath().path { return true }
        return lock.withLock { external[file.url.path] == file.identity }
    }

    static func cleanupTargets(_ files: [ExportedFile], before: Date?) -> [ExportedFile] {
        guard let before else { return files }
        return files.filter { $0.modified < before }
    }

    static func scan(query: String = "", type: String = "", sort: SortOrder = .newest) throws -> [ExportedFile] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        func matches(_ url: URL) -> Bool {
            (type.isEmpty || url.pathExtension.lowercased() == type) && terms.allSatisfy { url.lastPathComponent.localizedStandardContains($0) }
        }
        let folder = Exporter.defaultRecordingsFolder
        var info = stat()
        var files: [URL: ExportedFile] = [:]
        if lstat(folder.path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFDIR else { throw LibraryError.notOwned }
            let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            for url in urls where matches(url) {
                if let file = ExportedFile(url) { files[file.url] = file }
            }
        } else if errno != ENOENT {
            throw POSIXError(.EACCES)
        }
        let registered = lock.withLock { external }
        for (path, identity) in registered {
            let url = URL(fileURLWithPath: path)
            if matches(url), let file = ExportedFile(url), file.identity == identity {
                files[file.url] = file
            }
        }
        let result = files.values
        switch sort {
        case .newest: return result.sorted { ($0.modified, $0.url.path) > ($1.modified, $1.url.path) }
        case .oldest: return result.sorted { ($0.modified, $0.url.path) < ($1.modified, $1.url.path) }
        case .largest: return result.sorted { ($0.bytes, $0.url.path) > ($1.bytes, $1.url.path) }
        }
    }
}
