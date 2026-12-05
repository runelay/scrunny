import AppKit

enum Exporter {
    static func tiff(from png: Data) -> Data? {
        NSBitmapImageRep(data: png)?.tiffRepresentation(using: .lzw, factor: 0)
    }

    @discardableResult
    static func copyImage(_ png: Data, tiff prepared: Data? = nil, text: String? = nil) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if let tiff = prepared ?? tiff(from: png) {
            item.setData(tiff, forType: .tiff)
        }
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

    static func saveToDesktop(_ png: Data, name: String) -> URL? {
        write(png, to: LibraryDisk.uniqueURL(in: desktop, base: name, ext: "png"))
    }

    static func copyToDesktop(_ file: URL, name: String) -> URL? {
        let destination = LibraryDisk.uniqueURL(in: desktop, base: name, ext: file.pathExtension)
        do {
            try FileManager.default.copyItem(at: file, to: destination)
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
