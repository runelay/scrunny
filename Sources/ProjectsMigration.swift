import Foundation

struct ProjectsMigration {
    let source: URL?
    let destination: URL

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
            if !failures.isEmpty {
                throw CocoaError(.fileWriteUnknown, userInfo: [
                    NSFilePathErrorKey: source.path, NSUnderlyingErrorKey: error, NSMultipleUnderlyingErrorsKey: failures
                ])
            }
            throw error
        }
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
