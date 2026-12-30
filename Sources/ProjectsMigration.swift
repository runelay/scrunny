import Foundation

enum ProjectLayout {
    static let pictures = "Pictures"
    static let models = "Models"
    static let videos = "Videos"
}

struct ProjectsMigration {
    let source: URL?
    let destination: URL
    var exports: URL?
    var customExports: URL?

    private static let support = [".scrunny", ".moldura"]
    private static let assets = ["backgrounds", "stickers"]
    private enum Scope { case library, support, assets, incoming }

    func run() throws {
        let old = try source.flatMap { try library(at: $0) }
        let new = try library(at: destination)
        guard let source, let old else {
            if new == nil {
                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
                guard try library(at: destination) != nil else { throw failure(ENOENT, destination) }
            }
            return
        }
        if let new, old.st_dev == new.st_dev, old.st_ino == new.st_ino { return }
        guard !destination.path.hasPrefix(source.path + "/"), !source.path.hasPrefix(destination.path + "/") else {
            throw failure(EINVAL, destination)
        }
        guard new != nil else {
            try rename(source, to: destination)
            return
        }

        var journal = Journal()
        do {
            try merge(source, into: destination, scope: .library, journal: &journal)
            for folder in journal.empty {
                guard rmdir(folder.path) == 0 else { throw failure(errno, folder) }
                journal.removed += 1
            }
        } catch {
            var failures: [NSError] = []
            for folder in journal.empty.prefix(journal.removed).reversed() {
                do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) }
                catch { failures.append(error as NSError) }
            }
            for move in journal.moves.reversed() {
                do { try rename(move.to, to: move.from) }
                catch { failures.append(error as NSError) }
            }
            guard failures.isEmpty else { throw incompleteRollback(error, failures, at: source) }
            throw error
        }
    }

    func isOrganized() throws -> Bool {
        guard try library(at: destination) != nil else { throw failure(ENOENT, destination) }
        for kind in Self.roots {
            guard try directory(at: layout(kind)) != nil else { continue }
            if try hasMarker(layout(kind)) { return false }
            guard try kinds(inside: scan(layout(kind), depth: 0), home: kind).subtracting([kind]).isEmpty else { return false }
        }
        for kind in Self.roots where try status(staging(kind)) != nil { return false }
        return try kinds(inside: scan(destination, depth: 0), home: nil).isEmpty
    }

    func prepareRoots() throws {
        guard try library(at: destination) != nil else { throw failure(ENOENT, destination) }
        for kind in Self.roots where try directory(at: layout(kind)) == nil {
            try FileManager.default.createDirectory(at: layout(kind), withIntermediateDirectories: false)
        }
    }

    @discardableResult
    func organize() throws -> Bool {
        guard try library(at: destination) != nil else { throw failure(ENOENT, destination) }
        for kind in Self.roots { _ = try directory(at: layout(kind)) }
        let preserved = Set([exports, customExports].compactMap { $0.flatMap(identity) })
        var changes = Changes()
        do {
            try prepareLayout(&changes)
            try relocateVideoExports(&changes)
            let targets = Dictionary(uniqueKeysWithValues: Self.kinds.map { ($0, layout($0)) })
            for home in [nil] + Self.roots.map(Optional.some) {
                let folder = try scan(home.map(layout) ?? destination, depth: 0)
                try distribute(folder, home: home, targets: targets, changes: &changes)
            }
        } catch {
            var failures: [NSError] = []
            for undo in changes.undo.reversed() {
                do { try undo() } catch { failures.append(error as NSError) }
            }
            guard failures.isEmpty else { throw incompleteRollback(error, failures, at: destination) }
            throw error
        }
        changes.duplicates.forEach { unlink($0.path) }
        for folder in changes.vacated where !(identity(folder).map(preserved.contains) ?? true) {
            removeIfEmpty(folder)
        }
        return moveExports()
    }

    private static let kinds = [ProjectLayout.pictures, ProjectLayout.models]
    private static let roots = kinds + [ProjectLayout.videos]
    private static let markers = [".scrunny-folder", ".moldura-folder"]
    private static let recordingName = #"^(Recording|Gravação) \d{4}-\d{2}-\d{2} \d{2}\.\d{2}\.\d{2}( \d+)?$"#

    private struct Identity: Hashable {
        let device: dev_t
        let inode: ino_t
    }

    private struct Folder {
        let url: URL
        var captures: [(url: URL, kind: String)] = []
        var markers: [URL] = []
        var children: [Folder] = []
    }

    private struct Changes {
        var undo: [() throws -> Void] = []
        var duplicates: [URL] = []
        var vacated: [URL] = []
    }

    private func layout(_ kind: String) -> URL { destination.appendingPathComponent(kind, isDirectory: true) }
    private func staging(_ kind: String) -> URL { destination.appendingPathComponent(".scrunny-legacy-" + kind, isDirectory: true) }

    private func identity(_ url: URL) -> Identity? {
        var info = stat()
        return stat(url.path, &info) == 0 ? Identity(device: info.st_dev, inode: info.st_ino) : nil
    }

    private func isType(_ type: mode_t, _ url: URL) throws -> Bool {
        try status(url).map { $0.st_mode & S_IFMT == type } ?? false
    }

    private func hasMarker(_ folder: URL) throws -> Bool {
        try Self.markers.contains { try isType(S_IFREG, folder.appendingPathComponent($0)) }
    }

    private func kind(ofCapture name: String) -> String? {
        switch (name as NSString).pathExtension {
        case "scrunny", "moldura": return ProjectLayout.pictures
        case "scrunnyrec": return ProjectLayout.models
        default: return nil
        }
    }

    private func scan(_ url: URL, depth: Int) throws -> Folder {
        var folder = Folder(url: url)
        let names = try FileManager.default.contentsOfDirectory(atPath: url.path)
        let reserved = depth == 0 && identity(url) == identity(destination) ? Self.roots.compactMap { identity(layout($0)) } : []
        for name in names.sorted() {
            let item = url.appendingPathComponent(name)
            if Self.markers.contains(name) {
                if try isType(S_IFREG, item) { folder.markers.append(item) }
                continue
            }
            guard !name.hasPrefix("."), try isType(S_IFDIR, item) else { continue }
            if let kind = kind(ofCapture: name) {
                folder.captures.append((item, kind))
            } else if kind(ofCapture: name.lowercased()) == nil, depth < 2, let id = identity(item), !reserved.contains(id) {
                folder.children.append(try scan(item, depth: depth + 1))
            }
        }
        return folder
    }

    private func kinds(inside folder: Folder, home: String?) -> Set<String> {
        folder.children.reduce(into: Set(folder.captures.map(\.kind))) { $0.formUnion(kinds(of: $1, home: home)) }
    }

    private func kinds(of folder: Folder, home: String?) -> Set<String> {
        let inside = kinds(inside: folder, home: home)
        guard inside.isEmpty else { return inside }
        if folder.markers.isEmpty { return [] }
        return [home == ProjectLayout.videos ? ProjectLayout.models : home ?? ProjectLayout.pictures]
    }

    private func prepareLayout(_ changes: inout Changes) throws {
        for kind in Self.roots {
            let root = layout(kind)
            let staged = staging(kind)
            if try directory(at: staged) == nil, try hasMarker(root) {
                try move(root, to: staged, changes: &changes)
            }
            if try directory(at: root) == nil { try create(root, changes: &changes) }
            if try directory(at: staged) != nil {
                try move(staged, to: vacant(kind, in: root), changes: &changes)
            }
        }
    }

    private func distribute(_ folder: Folder, home: String?, targets: [String: URL], changes: inout Changes) throws {
        for capture in folder.captures where capture.kind != home {
            guard let target = targets[capture.kind] else { continue }
            try move(capture.url, to: vacant(capture.url.lastPathComponent, in: target), changes: &changes)
        }
        for child in folder.children {
            let wanted = kinds(of: child, home: home)
            let away = Self.kinds.filter { wanted.contains($0) && $0 != home }
            guard !away.isEmpty else { continue }
            var next: [String: URL] = [:]
            for kind in away {
                guard let parent = targets[kind] else { continue }
                next[kind] = try subfolder(child.url.lastPathComponent, in: parent, changes: &changes)
            }
            try distribute(child, home: home, targets: next, changes: &changes)
            let leaves = home.map { !wanted.contains($0) } ?? true
            for marker in child.markers {
                try place(marker, in: away.compactMap { next[$0] }, leaves: leaves, changes: &changes)
            }
            if leaves { changes.vacated.append(child.url) }
        }
    }

    private func place(_ marker: URL, in folders: [URL], leaves: Bool, changes: inout Changes) throws {
        let name = marker.lastPathComponent
        for folder in leaves ? Array(folders.dropFirst()) : folders {
            let target = folder.appendingPathComponent(name)
            guard try status(target) == nil else { continue }
            try FileManager.default.copyItem(at: marker, to: target)
            changes.undo.append { try FileManager.default.removeItem(at: target) }
        }
        guard leaves, let first = folders.first else { return }
        let target = first.appendingPathComponent(name)
        if try isType(S_IFREG, target), FileManager.default.contentsEqual(atPath: marker.path, andPath: target.path) {
            changes.duplicates.append(marker)
        } else if try status(target) == nil {
            try move(marker, to: target, changes: &changes)
        } else {
            var folder = destination
            for component in [".scrunny", "conflicts", UUID().uuidString, first.lastPathComponent] {
                folder.appendPathComponent(component, isDirectory: true)
                if try directory(at: folder) == nil { try create(folder, changes: &changes) }
            }
            try move(marker, to: folder.appendingPathComponent(name), changes: &changes)
        }
    }

    private func subfolder(_ name: String, in parent: URL, changes: inout Changes) throws -> URL {
        let url = parent.appendingPathComponent(name, isDirectory: true)
        if try isType(S_IFDIR, url) { return url }
        let target = try vacant(name, in: parent)
        try create(target, changes: &changes)
        return target
    }

    private func vacant(_ name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name)
        return try status(url) == nil ? url : available(name, in: folder)
    }

    private func create(_ folder: URL, changes: inout Changes) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        changes.undo.append { guard rmdir(folder.path) == 0 else { throw failure(errno, folder) } }
    }

    private func move(_ item: URL, to target: URL, changes: inout Changes) throws {
        try rename(item, to: target)
        changes.undo.append { try rename(target, to: item) }
    }

    private func removeIfEmpty(_ folder: URL) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        if names == [".DS_Store"] { unlink(folder.appendingPathComponent(".DS_Store").path) }
        rmdir(folder.path)
    }

    private func relocateVideoExports(_ changes: inout Changes) throws {
        let models = layout(ProjectLayout.models)
        let videos = layout(ProjectLayout.videos)
        if let customExports, identity(customExports) == identity(models) { return }
        for name in try FileManager.default.contentsOfDirectory(atPath: models.path).sorted() {
            let file = models.appendingPathComponent(name)
            guard !name.hasPrefix("."), ["mp4", "gif"].contains(file.pathExtension.lowercased()),
                  try isType(S_IFREG, file) else { continue }
            try move(file, to: vacant(name, in: videos), changes: &changes)
        }
    }

    private func moveExports() -> Bool {
        guard let exports, identity(exports) != identity(destination) else { return true }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: destination.path) else { return false }
        let loose = names.filter { name in
            !name.hasPrefix(".") && ["mp4", "gif", "scrunny"].contains((name as NSString).pathExtension.lowercased())
                && (try? isType(S_IFREG, destination.appendingPathComponent(name))) == true
        }
        guard !loose.isEmpty else { return true }
        let recordings = Self.kinds.reduce(into: Set<String>()) { result, kind in
            if let folder = try? scan(layout(kind), depth: 0) { result.formUnion(recordingNames(in: folder)) }
        }
        let recognized = loose.filter { isExport($0, of: recordings) }.sorted()
        guard !recognized.isEmpty else { return true }
        try? FileManager.default.createDirectory(at: exports, withIntermediateDirectories: true)
        guard (try? directory(at: exports)) != nil else { return false }
        var isComplete = true
        for name in recognized {
            do { try rename(destination.appendingPathComponent(name), to: vacant(name, in: exports)) }
            catch { isComplete = false }
        }
        return isComplete
    }

    private func recordingNames(in folder: Folder) -> [String] {
        folder.captures.filter { $0.kind == ProjectLayout.models }.map { $0.url.deletingPathExtension().lastPathComponent }
            + folder.children.flatMap(recordingNames)
    }

    private func isExport(_ name: String, of recordings: Set<String>) -> Bool {
        let path = name as NSString
        if path.pathExtension.lowercased() == "scrunny" { return true }
        let base = path.deletingPathExtension.precomposedStringWithCanonicalMapping
        if base.range(of: Self.recordingName, options: .regularExpression) != nil { return true }
        let unnumbered = base.replacingOccurrences(of: #" \d+$"#, with: "", options: .regularExpression)
        return recordings.contains(base) || recordings.contains(unnumbered)
    }

    private func incompleteRollback(_ error: Error, _ failures: [NSError], at url: URL) -> Error {
        CocoaError(.fileWriteUnknown, userInfo: [
            NSFilePathErrorKey: url.path, NSUnderlyingErrorKey: error, NSMultipleUnderlyingErrorsKey: failures
        ])
    }

    private struct Journal {
        var moves: [(from: URL, to: URL)] = []
        var empty: [URL] = []
        var removed = 0
    }

    private func merge(_ from: URL, into to: URL, scope: Scope, journal: inout Journal) throws {
        for name in try FileManager.default.contentsOfDirectory(atPath: from.path) {
            let item = from.appendingPathComponent(name, isDirectory: false)
            var target = to.appendingPathComponent(name, isDirectory: false)
            if try status(target) != nil {
                if let child = childScope(name, in: scope) {
                    guard try directory(at: item) != nil, try directory(at: target) != nil else { throw failure(ENOENT, item) }
                    try merge(item, into: target, scope: child, journal: &journal)
                    continue
                }
                guard scope == .library || scope == .incoming || name == ".DS_Store" else {
                    throw failure(EEXIST, target)
                }
                target = try available(name, in: to)
            }
            try rename(item, to: target)
            journal.moves.append((item, target))
        }
        journal.empty.append(from)
    }

    private func childScope(_ name: String, in scope: Scope) -> Scope? {
        let key = name.lowercased()
        if scope == .library, Self.support.contains(key) { return .support }
        if scope == .support, Self.assets.contains(key) { return .assets }
        if scope == .support, key == "incoming" { return .incoming }
        return nil
    }

    private func available(_ name: String, in folder: URL) throws -> URL {
        let path = name as NSString
        let ext = path.pathExtension.isEmpty ? "" : "." + path.pathExtension
        var base = path.deletingPathExtension
        var index = 2
        while true {
            let suffix = " \(index)" + ext
            while !base.isEmpty, base.utf8.count + suffix.utf8.count > Int(NAME_MAX) { base.removeLast() }
            guard !base.isEmpty else { throw failure(ENAMETOOLONG, folder) }
            let url = folder.appendingPathComponent(base + suffix, isDirectory: false)
            if try status(url) == nil { return url }
            index += 1
        }
    }

    private func library(at root: URL) throws -> stat? {
        let parent = root.deletingLastPathComponent()
        if let info = try status(parent), info.st_mode & S_IFMT != S_IFDIR { throw failure(ENOTDIR, parent) }
        guard let info = try directory(at: root) else { return nil }
        for name in Self.support {
            let support = root.appendingPathComponent(name, isDirectory: true)
            guard try directory(at: support) != nil else { continue }
            for child in Self.assets + ["incoming"] {
                _ = try directory(at: support.appendingPathComponent(child, isDirectory: true))
            }
            let settings = support.appendingPathComponent("settings.json", isDirectory: false)
            if let file = try status(settings), file.st_mode & S_IFMT != S_IFREG { throw failure(EINVAL, settings) }
        }
        return info
    }

    private func directory(at url: URL) throws -> stat? {
        guard let info = try status(url) else { return nil }
        guard info.st_mode & S_IFMT == S_IFDIR else { throw failure(ENOTDIR, url) }
        guard access(url.path, R_OK | W_OK | X_OK) == 0 else { throw failure(errno, url) }
        return info
    }

    private func status(_ url: URL) throws -> stat? {
        var info = stat()
        if lstat(url.path, &info) == 0 { return info }
        if errno == ENOENT { return nil }
        throw failure(errno, url)
    }

    private func rename(_ item: URL, to target: URL) throws {
        guard renamex_np(item.path, target.path, UInt32(RENAME_EXCL)) == 0 else { throw failure(errno, target) }
    }

    private func failure(_ code: Int32, _ url: URL) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: url.path])
    }
}
