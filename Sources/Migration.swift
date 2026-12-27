import Foundation

struct Migration {
    static let legacyDomain = "com.andersonbr.moldura"
    static let legacyRootName = "Moldura"
    static let legacyExtension = "moldura"
    static let legacyMarker = ".moldura-folder"
    static let legacySupportName = ".moldura"
    private static let doneKey = "migratedFromMoldura"
    private static let defaultsKey = "migratedMolduraDefaults"
    static var isComplete: Bool { UserDefaults.standard.bool(forKey: doneKey) }

    let pictures: URL
    var files: FileManager { .default }
    var legacyRoot: URL { pictures.appendingPathComponent(Self.legacyRootName, isDirectory: true) }
    var root: URL { pictures.appendingPathComponent(LibraryDisk.rootName, isDirectory: true) }

    static func runIfNeeded(pictures: URL, legacyAppIsRunning: Bool) -> Bool {
        let defaults = UserDefaults.standard
        guard !isComplete else { return false }
        var copiedLegacyDefaults = false
        if !defaults.bool(forKey: defaultsKey) {
            if let legacy = defaults.persistentDomain(forName: legacyDomain) {
                copyDefaults(from: legacy, into: defaults)
                copiedLegacyDefaults = true
            }
            defaults.set(true, forKey: defaultsKey)
        }
        if !legacyAppIsRunning, Migration(pictures: pictures).migrateLibrary() {
            defaults.set(true, forKey: doneKey)
        }
        defaults.synchronize()
        return copiedLegacyDefaults
    }

    static func copyDefaults(from legacy: [String: Any], into defaults: UserDefaults) {
        for (key, value) in legacy where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
    }

    func migrateLibrary() -> Bool {
        if isRealDirectory(legacyRoot), !exists(root) {
            guard move(legacyRoot, to: root) else { return false }
        }
        guard isRealDirectory(root) else { return !exists(legacyRoot) }
        var complete = merge(legacyRoot, into: root)
        if !merge(root.appendingPathComponent(Self.legacySupportName), into: root.appendingPathComponent(LibraryDisk.supportName)) {
            complete = false
        }
        if !migrateNames(in: root, depth: 0) {
            complete = false
        }
        return complete
    }

    private func migrateNames(in directory: URL, depth: Int) -> Bool {
        guard let names = try? files.contentsOfDirectory(atPath: directory.path) else { return false }
        var complete = true
        for name in names {
            let url = directory.appendingPathComponent(name)
            if name == Self.legacyMarker {
                let marker = directory.appendingPathComponent(LibraryDisk.folderMarker)
                if !exists(marker), !move(url, to: marker) {
                    complete = false
                }
                continue
            }
            guard !name.hasPrefix("."), isRealDirectory(url) else { continue }
            if url.pathExtension == Self.legacyExtension {
                let base = url.deletingPathExtension().lastPathComponent
                if !move(url, to: LibraryDisk.uniqueURL(in: directory, base: base, ext: LibraryDisk.captureExtension)) {
                    complete = false
                }
            } else if !LibraryDisk.isCaptureExtension(url.pathExtension), depth < LibraryDisk.maxFolderDepth {
                if !migrateNames(in: url, depth: depth + 1) {
                    complete = false
                }
            }
        }
        return complete
    }

    private func merge(_ source: URL, into destination: URL) -> Bool {
        guard isRealDirectory(source) else { return true }
        if !exists(destination) {
            return move(source, to: destination)
        }
        guard isRealDirectory(destination), let names = try? files.contentsOfDirectory(atPath: source.path) else { return false }
        var complete = true
        for name in names {
            let from = source.appendingPathComponent(name)
            let to = destination.appendingPathComponent(name)
            if !exists(to) {
                if !move(from, to: to) { complete = false }
            } else if LibraryDisk.isCaptureExtension(from.pathExtension) {
                let base = from.deletingPathExtension().lastPathComponent
                if !move(from, to: LibraryDisk.uniqueURL(in: destination, base: base, ext: from.pathExtension)) { complete = false }
            } else if isRealDirectory(from), isRealDirectory(to), !merge(from, into: to) {
                complete = false
            }
        }
        return complete
    }

    private func move(_ source: URL, to destination: URL) -> Bool {
        renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0
    }

    private func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    private func isRealDirectory(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }
}
