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
