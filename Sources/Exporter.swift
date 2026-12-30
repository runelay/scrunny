import AppKit

private final class TIFFProvider: NSObject, NSPasteboardItemDataProvider {
    private static let lock = NSLock()
    private static var active: Set<TIFFProvider> = []
    private let done = DispatchGroup()
    private var tiff: Data?

    init(png: Data) {
        super.init()
        Self.lock.withLock { _ = Self.active.insert(self) }
        DispatchQueue.global(qos: .userInitiated).async(group: done) { [self] in tiff = Exporter.tiff(from: png) }
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        done.wait()
        if let tiff {
            item.setData(tiff, forType: type)
        }
    }

    func pasteboardFinishedWithDataProvider(_ pasteboard: NSPasteboard) {
        Self.lock.withLock { _ = Self.active.remove(self) }
    }
}

enum Exporter {
    static func tiff(from png: Data) -> Data? {
        NSBitmapImageRep(data: png)?.tiffRepresentation(using: .lzw, factor: 0)
    }

    @discardableResult
    static func copyImage(_ png: Data, text: String? = nil, to pasteboard: NSPasteboard = .general) -> Bool {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        item.setDataProvider(TIFFProvider(png: png), forTypes: [.tiff])
        if let text {
            item.setString(text, forType: .string)
        }
        return pasteboard.writeObjects([item])
    }

    @discardableResult
    static func copyFiles(_ urls: [URL]) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.writeObjects(urls.map { $0 as NSURL })
    }

    private static var desktop: URL {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
    }

    static let recordingsFolderKey = "recordingExportFolder"

    static var defaultRecordingsFolder: URL {
        LibraryDisk.projectsRoot.appendingPathComponent(ProjectLayout.videos, isDirectory: true)
    }

    static var recordingsFolder: URL {
        chosenRecordingsFolder ?? preparedDefaultFolder() ?? defaultRecordingsFolder
    }

    private static var chosenRecordingsFolder: URL? {
        let files = FileManager.default
        if let path = UserDefaults.standard.string(forKey: recordingsFolderKey), !path.isEmpty {
            var isDirectory: ObjCBool = false
            if files.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue, files.isWritableFile(atPath: path) {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return nil
    }

    private static func preparedDefaultFolder() -> URL? {
        let folder = defaultRecordingsFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var info = stat()
        guard lstat(folder.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        return folder
    }

    static func recordingsFolderRelocation(from source: URL, to destination: URL) -> (() -> Void)? {
        let defaults = UserDefaults.standard
        guard let path = defaults.string(forKey: recordingsFolderKey), path.hasPrefix("/") else { return nil }
        let folder = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        let root = source.standardizedFileURL
        if folder.path == root.path {
            return { defaults.removeObject(forKey: recordingsFolderKey) }
        }
        guard folder.pathComponents.starts(with: root.pathComponents),
              let reference = CFURLCreateFileReferenceURL(nil, folder as CFURL, nil)?.takeRetainedValue() else { return nil }
        return {
            guard let moved = CFURLCreateFilePathURL(nil, reference, nil)?.takeRetainedValue() else { return }
            let url = (moved as URL).standardizedFileURL
            guard url.pathComponents.starts(with: destination.standardizedFileURL.pathComponents) else { return }
            defaults.set(url.path, forKey: recordingsFolderKey)
        }
    }

    static func saveToDesktop(_ png: Data, name: String) -> URL? {
        write(png, to: LibraryDisk.uniqueURL(in: desktop, base: name, ext: "png"))
    }

    static func copyToDesktop(_ file: URL, name: String) -> URL? {
        copy(file, name: name, to: desktop)
    }

    static func copyToRecordings(_ file: URL, name: String) -> URL? {
        guard let folder = chosenRecordingsFolder ?? preparedDefaultFolder() else { return nil }
        return copy(file, name: name, to: folder)
    }

    private static func copy(_ file: URL, name: String, to folder: URL) -> URL? {
        let destination = LibraryDisk.uniqueURL(in: folder, base: name, ext: file.pathExtension)
        do {
            try FileManager.default.copyItem(at: file, to: destination)
            ExportLibrary.register(destination)
            return destination
        } catch {
            return nil
        }
    }

    private static var dragDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ScrunnyDrag", isDirectory: true)
    }

    static func purgeTemporaryFiles(olderThan age: TimeInterval) {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let entries = (try? FileManager.default.contentsOfDirectory(at: dragDirectory, includingPropertiesForKeys: keys)) ?? []
        for entry in entries {
            let date = (try? entry.resourceValues(forKeys: Set(keys)))?.contentModificationDate ?? .distantPast
            if Date().timeIntervalSince(date) >= age {
                try? FileManager.default.removeItem(at: entry)
            }
        }
    }

    static func temporaryFile(_ png: Data, name: String) -> URL? {
        purgeTemporaryFiles(olderThan: 3600)
        let folder = dragDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return write(png, to: folder.appendingPathComponent("\(name).png"))
    }

    static func namedFile(_ file: URL, name: String) -> URL? {
        purgeTemporaryFiles(olderThan: 3600)
        let folder = dragDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let destination = folder.appendingPathComponent("\(name).\(file.pathExtension)")
        let files = FileManager.default
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            do {
                try files.linkItem(at: file, to: destination)
            } catch {
                try files.copyItem(at: file, to: destination)
            }
            return destination
        } catch {
            return nil
        }
    }

    private static func write(_ data: Data, to url: URL) -> URL? {
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
