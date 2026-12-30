import Foundation

@main
struct LibraryDiskCheck {
    private static let files = FileManager.default
    private struct Mismatch: Error { let label: String }

    @MainActor
    static func main() {
        do {
            try check()
            try checkExports()
            print("library disk checks passed")
        } catch {
            print("Library disk check failed: \(error)")
            exit(1)
        }
    }

    private static func expect(_ condition: Bool, _ label: String) throws {
        guard condition else { throw Mismatch(label: label) }
    }

    @MainActor
    private static func checkExports() throws {
        let real = { (url: URL) in url.resolvingSymlinksInPath().standardizedFileURL.path }
        guard CommandLine.arguments.count > 1 else { throw Mismatch(label: "missing temporary home") }
        let home = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try expect(real(LibraryDisk.projectsRoot.deletingLastPathComponent()) == real(home), "temporary home")
        let videos = home.appendingPathComponent("Scrunny Projects/Videos", isDirectory: true)
        try expect(real(Exporter.recordingsFolder) == real(videos) && files.fileExists(atPath: videos.path), "default export folder")

        let chosen = home.appendingPathComponent("Chosen", isDirectory: true)
        let clip = home.appendingPathComponent("clip.mp4")
        try files.createDirectory(at: chosen, withIntermediateDirectories: true)
        try Data("video".utf8).write(to: clip)
        func prefer(_ folder: URL) {
            UserDefaults.standard.setVolatileDomain([Exporter.recordingsFolderKey: folder.path], forName: UserDefaults.argumentDomain)
        }
        prefer(chosen)
        try expect(real(Exporter.recordingsFolder) == real(chosen), "chosen export folder")
        try expect(Exporter.copyToRecordings(clip, name: "Clip").map { real($0.deletingLastPathComponent()) } == real(chosen), "export to chosen folder")
        prefer(home.appendingPathComponent("Missing", isDirectory: true))
        try expect(Exporter.copyToRecordings(clip, name: "Clip").map { real($0.deletingLastPathComponent()) } == real(videos), "export fallback")
        let project = home.appendingPathComponent("Scrunny Projects/Models/Take.scrunnyrec", isDirectory: true)
        try files.createDirectory(at: project, withIntermediateDirectories: true)
        let internalVideo = project.appendingPathComponent("export.mp4")
        let other = chosen.appendingPathComponent("Personal.mp4")
        let gif = videos.appendingPathComponent("Preview.GIF")
        let external = chosen.appendingPathComponent("Clip.mp4")
        let saved = videos.appendingPathComponent("Clip.mp4")
        for url in [internalVideo, other, gif, videos.appendingPathComponent("Take.scrunny")] {
            try Data("sample".utf8).write(to: url)
        }
        try files.createSymbolicLink(at: videos.appendingPathComponent("Linked.mp4"), withDestinationURL: internalVideo)
        ExportLibrary.register(internalVideo)
        let exports = try ExportLibrary.scan()
        try expect(Set(exports.map { real($0.url) }) == Set([gif, saved, external].map(real)), "export scope")
        let gifs = try ExportLibrary.scan(type: "gif")
        let movies = try ExportLibrary.scan(type: "mp4", sort: .oldest)
        let largest = try ExportLibrary.scan(sort: .largest)
        try expect(gifs.count == 1 && real(gifs[0].url) == real(gif), "GIF filter")
        try expect(movies.count == 2 && movies[0].modified <= movies[1].modified, "MP4 oldest")
        try expect(largest.first?.url == gifs.first?.url, "largest export")
        try expect(ExportLibrary.cleanupTargets(gifs, before: .distantPast).isEmpty, "cleanup cutoff")
        try expect(ExportLibrary.cleanupTargets(gifs, before: nil) == gifs, "cleanup only shown exports")
        let matches = try ExportLibrary.scan(query: "pre gif")
        try expect(matches.count == 1 && real(matches[0].url) == real(gif), "export filename search")
        guard let unrelated = ExportedFile(other) else { throw Mismatch(label: "missing fixture") }
        try expect(!ExportLibrary.contains(unrelated), "untracked custom file excluded")
        guard let item = exports.first(where: { real($0.url) == real(external) }),
              let stale = exports.first(where: { real($0.url) == real(saved) }) else {
            throw Mismatch(label: "missing export")
        }
        let disk = LibraryDisk.standard
        try Data("replacement".utf8).write(to: saved, options: .atomic)
        try expect((try? disk.trashExport(stale)) == nil && files.fileExists(atPath: saved.path), "replaced export")
        let removed = try disk.trashExport(item)
        try expect(!files.fileExists(atPath: external.path) && files.fileExists(atPath: internalVideo.path), "trash export only")
        try Data("new export".utf8).write(to: external)
        let restored = try disk.restore(removed)
        let restoredBytes = try Data(contentsOf: restored.destination)
        let newBytes = try Data(contentsOf: external)
        try expect(restoredBytes == Data("video".utf8) && newBytes == Data("new export".utf8), "undo avoids overwrite")
        let updated = try ExportLibrary.scan()
        try expect(updated.contains { real($0.url) == real(restored.destination) }, "restored export listed")
        try expect(!updated.contains { real($0.url) == real(external) }, "unrelated replacement excluded")
    }

    private static func check() throws {
        let work = files.temporaryDirectory.appendingPathComponent("scrunny-disk-\(UUID().uuidString)", isDirectory: true)
        defer { try? files.removeItem(at: work) }
        try files.createDirectory(at: work, withIntermediateDirectories: false)
        let root = work.appendingPathComponent("Library", isDirectory: true)
        let disk = LibraryDisk(root: root)
        let pictures = root.appendingPathComponent(ProjectLayout.pictures, isDirectory: true)
        let videos = root.appendingPathComponent(ProjectLayout.models, isDirectory: true)
        func exists(_ base: URL, _ path: String) -> Bool { files.fileExists(atPath: base.appendingPathComponent(path).path) }
        func store(video: Bool) throws -> URL {
            let source = CaptureSource(appBundleID: "test.app", appName: "Demo")
            let metadata = CaptureMetadata(createdAt: Date(), pixelScale: 2, frame: .fallback, annotations: [], source: source)
            let temporary = work.appendingPathComponent("\(UUID().uuidString).\(video ? "scrunnyrec" : "png")")
            if video { try files.createDirectory(at: temporary, withIntermediateDirectories: true) }
            try Data("media".utf8).write(to: video ? LibraryDisk.video(in: temporary) : temporary)
            return try disk.storeCapture(from: temporary, metadata: metadata)
        }
        func scan() -> LibrarySnapshot { disk.scan(cache: ScanCache()) }

        let image = try store(video: false)
        try expect(disk.folder(of: image) == nil && image.path.hasPrefix(pictures.path), "image base")
        try expect(files.fileExists(atPath: videos.path) && scan().folders.isEmpty, "both bases, no folders")
        let clip = try store(video: true)
        try expect(clip.path.hasPrefix(videos.path), "recording base")

        let first = disk.organize(disk.organizePlan(for: [image], rules: []))
        try expect(first.created == ["Demo"] && exists(pictures, "Demo") && !exists(videos, "Demo"), "image folder")
        let second = disk.organize(disk.organizePlan(for: [clip], rules: []))
        try expect(second.created.isEmpty && exists(videos, "Demo"), "recording mirror")
        try expect(scan().folders.map(\.path) == ["Demo"] && scan().items.allSatisfy { $0.folder == "Demo" }, "single logical folder")

        disk.setFolderColor(0x123456, folder: "Demo")
        try files.removeItem(at: pictures.appendingPathComponent("Demo/\(LibraryDisk.folderMarker)"))
        try expect(scan().folders.first?.marker == FolderMarker(color: 0x123456, bundleID: "test.app"), "merged marker")
        disk.setFolderColor(0x654321, folder: "Demo")
        try files.copyItem(at: videos.appendingPathComponent("Demo/\(LibraryDisk.folderMarker)"), to: pictures.appendingPathComponent("Demo/\(LibraryDisk.folderMarker)"))

        let renamed = try disk.renameFolder("Demo", to: "Work")
        try expect(renamed.relocations.count == 2 && exists(pictures, "Work") && exists(videos, "Work"), "rename both")
        let filedClip = second.moved[0].destination.lastPathComponent
        let filedImage = first.moved[0].destination.lastPathComponent
        func accepts(_ id: String) -> Bool { disk.isOwnedCapture(disk.capture(withID: id)) }
        let clipID = "\(ProjectLayout.models)/Work/\(filedClip)"
        let imageID = "\(ProjectLayout.pictures)/Work/\(filedImage)"
        for id in [clipID, imageID, "\(clipID)/screen.mp4", "\(imageID)/original.png"] {
            try expect(accepts(id) && accepts(root.appendingPathComponent(id).path), "current id \(id)")
        }
        for id in ["Work/\(filedClip)", "Work/\(filedImage)", "Work/\(filedImage)/original.png", "\(imageID)/unknown.png"] {
            try expect(!accepts(id) && !accepts(root.appendingPathComponent(id).path), "invalid id \(id)")
        }
        let shot = try disk.renameCapture(try store(video: false), to: "Shot")!.destination
        let migrated = try disk.renameCapture(try store(video: false), to: "Shot")!.destination
        try expect(migrated.lastPathComponent == "Shot 2.scrunny" && accepts(shot.path) && accepts(migrated.path), "colliding captures")
        try expect(!accepts("Shot.scrunny") && !accepts(root.appendingPathComponent("Shot.scrunny").path), "colliding previous id")

        let out = try disk.moveCapture(videos.appendingPathComponent("Work/\(filedClip)", isDirectory: true), toFolder: nil)!
        try expect(!exists(videos, "Work") && exists(pictures, "Work"), "empty mirror removed")
        var back = try disk.restore(out)
        try expect(disk.folder(of: back.destination) == "Work" && scan().folders.first?.marker.color == 0x654321, "undo keeps color")
        try expect(disk.trashFolderIfEmpty("Work").isEmpty, "non-empty folder kept")

        let inner = videos.appendingPathComponent("Work/\(LibraryDisk.folderMarker)")
        try files.removeItem(at: inner)
        try files.createDirectory(at: inner, withIntermediateDirectories: false)
        try Data("keep".utf8).write(to: inner.appendingPathComponent("file"))
        let away = try disk.moveCapture(back.destination, toFolder: nil)!
        try expect(files.fileExists(atPath: inner.appendingPathComponent("file").path), "directory named like a marker kept")
        back = try disk.restore(away)
        try files.removeItem(at: inner)
        try files.copyItem(at: pictures.appendingPathComponent("Work/\(LibraryDisk.folderMarker)"), to: inner)

        var created: [String] = []
        let nested = try disk.ensureFolder(OrganizeDestination(components: ["work", "Site"], bundleID: nil), video: true, created: &created)
        try expect(nested == "Work/Site" && created == ["Work/Site"] && !exists(pictures, "Work/Site"), "nested folder")
        try expect((try? disk.moveCapture(back.destination, toFolder: "Work/Site/Deep")) == nil, "depth limit")
        try expect((try? disk.moveCapture(back.destination, toFolder: "Missing")) == nil && !exists(videos, "Missing"), "missing folder")

        try files.createSymbolicLink(at: pictures.appendingPathComponent("Link"), withDestinationURL: pictures.appendingPathComponent("Work"))
        try expect(!disk.isOwnedCapture(pictures.appendingPathComponent("Link/\(filedImage)", isDirectory: true)), "symbolic link scope")
        try expect(!scan().folders.contains { $0.path == "Link" }, "symbolic link scan")
        let outside = work.appendingPathComponent("Outside", isDirectory: true)
        try files.moveItem(at: videos, to: outside)
        try files.createSymbolicLink(at: videos, withDestinationURL: outside)
        try expect(!disk.isOwnedCapture(videos.appendingPathComponent("Work/\(filedClip)", isDirectory: true)), "linked base scope")
        try expect((try? store(video: true)) == nil && scan().items.allSatisfy { !$0.isVideo }, "linked base refused")
        try expect(disk.trashFolderIfEmpty("").isEmpty && files.fileExists(atPath: pictures.path), "bases protected")
    }
}
