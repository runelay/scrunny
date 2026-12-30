import Foundation

@main
struct ProjectsMigrationCheck {
    private static let files = FileManager.default
    private enum Failure: Error { case mismatch(String) }

    static func main() {
        do {
            try check()
            print("projects migration checks passed")
        } catch {
            print("Projects migration check failed: \(error)")
            exit(1)
        }
    }

    private static func check() throws {
        let root = files.temporaryDirectory.appendingPathComponent("scrunny-migration-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: root) }
        let old = root.appendingPathComponent("Scrunny", isDirectory: true)
        let new = root.appendingPathComponent("Scrunny Projects", isDirectory: true)
        let migration = ProjectsMigration(source: old, destination: new)

        try migration.run()
        try verify([:], at: new)
        try files.removeItem(at: new)

        var expected = [
            "Design/Web/Clip.scrunnyrec/screen.mp4": "recording",
            "Design/Web/Clip.scrunnyrec/project.json": "edits",
            "Design/Web/.scrunny-folder": "folder metadata",
            ".scrunny/settings.json": "settings",
            ".scrunny/backgrounds/blue.png": "background"
        ]
        try write(expected, to: old)
        try migration.run()
        try verify(expected, at: new)
        guard !files.fileExists(atPath: old.path) else { throw Failure.mismatch("old library after move") }

        let exports = ["Demo.mp4": "video export", "Demo.scrunny": "project export", "Shot.scrunny/original.png": "existing"]
        try write(exports, to: new)
        try write([
            "Demo.scrunny/original.png": "screenshot",
            "Shot.scrunny/original.png": "incoming",
            "Shot.scrunny/.meta.json": "annotations",
            ".scrunny/backgrounds/red.png": "second background"
        ], to: old)
        expected.merge(exports) { _, value in value }
        expected["Demo 2.scrunny/original.png"] = "screenshot"
        expected["Shot 2.scrunny/original.png"] = "incoming"
        expected["Shot 2.scrunny/.meta.json"] = "annotations"
        expected[".scrunny/backgrounds/red.png"] = "second background"
        for _ in 0..<2 {
            try migration.run()
            try verify(expected, at: new)
            guard !files.fileExists(atPath: old.path) else { throw Failure.mismatch("old library after merge") }
        }

        let blocked = [".scrunny/settings.json": "different settings", "Other.scrunny/original.png": "unchanged"]
        try write(blocked, to: old)
        try expectRefusal(migration)
        try verify(blocked, at: old)
        try verify(expected, at: new)

        let target = root.appendingPathComponent("Target", isDirectory: true)
        let link = root.appendingPathComponent("Link", isDirectory: true)
        let untouched = ["Outside.scrunny/original.png": "untouched"]
        try write(untouched, to: target)
        try files.createSymbolicLink(atPath: link.path, withDestinationPath: target.path)
        try expectRefusal(ProjectsMigration(source: link, destination: new))
        try expectRefusal(ProjectsMigration(source: old, destination: link))
        guard try files.destinationOfSymbolicLink(atPath: link.path) == target.path else { throw Failure.mismatch("root link") }
        try verify(untouched, at: target)
        try verify(blocked, at: old)
        try verify(expected, at: new)

        try checkRecordingFolders(in: root.appendingPathComponent("RecordingFolders"))
        try checkLayout(in: root.appendingPathComponent("Layout", isDirectory: true))
        try checkUpgrade(in: root.appendingPathComponent("Upgrade", isDirectory: true))
        try checkReservedNames(in: root.appendingPathComponent("Reserved", isDirectory: true))
        try checkRefusals(in: root.appendingPathComponent("Refusals", isDirectory: true))
        try checkExports(in: root.appendingPathComponent("Exports", isDirectory: true))
    }

    private static func checkRecordingFolders(in library: URL) throws {
        try write([
            "Videos/Device Hub/.scrunny-folder": "app",
            "Videos/Device Hub/Take.scrunnyrec/screen.mp4": "original",
            "Videos/Device Hub/Take.scrunnyrec/project.json": "edits",
            "Videos/Device Hub/Take.scrunnyrec/export.mp4": "cache",
            "Videos/Pen/Work/Clip.scrunnyrec/screen.mp4": "nested",
            "Videos/Take.mp4": "new export",
            "Models/Take.mp4": "previous export",
            "Models/Other.GIF": "gif",
            "Models/notes.txt": "notes",
            "Models/Device Hub/Take.scrunnyrec/screen.mp4": "existing"
        ], to: library)
        let migration = ProjectsMigration(source: nil, destination: library, exports: library.appendingPathComponent("Videos"))
        try expect(!migration.isOrganized(), "pending recording move")
        for _ in 0..<2 {
            try expect(migration.organize(), "recording migration")
            try expect(migration.isOrganized(), "finished recording move")
            try verify([
                "Models/Device Hub/.scrunny-folder": "app",
                "Models/Device Hub/Take 2.scrunnyrec/screen.mp4": "original",
                "Models/Device Hub/Take 2.scrunnyrec/project.json": "edits",
                "Models/Device Hub/Take 2.scrunnyrec/export.mp4": "cache",
                "Models/Pen/Work/Clip.scrunnyrec/screen.mp4": "nested",
                "Videos/Take.mp4": "new export",
                "Videos/Take 2.mp4": "previous export",
                "Videos/Other.GIF": "gif",
                "Models/notes.txt": "notes",
                "Models/Device Hub/Take.scrunnyrec/screen.mp4": "existing"
            ], at: library)
        }
    }

    private static func checkLayout(in root: URL) throws {
        let library = root.appendingPathComponent("Scrunny Projects", isDirectory: true)
        let exports = library.appendingPathComponent("Exports", isDirectory: true)
        let custom = library.appendingPathComponent("Client", isDirectory: true)
        let outside = root.appendingPathComponent("Outside", isDirectory: true)
        try write([
            "Shot.scrunny/original.png": "root shot",
            "Old.moldura/original.png": "legacy shot",
            "Clip.scrunnyrec/screen.mp4": "root clip",
            "Clip.scrunnyrec/project.json": "edits",
            ".scrunny/settings.json": "settings",
            ".scrunny/backgrounds/blue.png": "background",
            "Safari/.scrunny-folder": "blue",
            "Safari/.DS_Store": "finder",
            "Safari/Page.scrunny/original.png": "page",
            "Safari/Demo.scrunnyrec/screen.mp4": "demo",
            "Safari/GitHub/.scrunny-folder": "gray",
            "Safari/GitHub/PR.scrunnyrec/screen.mp4": "pull request",
            "Empty/.scrunny-folder": "red",
            "Mixed/.scrunny-folder": "green",
            "Mixed/Shot.scrunny/original.png": "mixed shot",
            "Mixed/notes.txt": "notes",
            "Personal/video.mp4": "personal",
            "Personal/A/B/Deep.scrunny/original.png": "too deep",
            "Client/.scrunny-folder": "client",
            "Client/Brief.scrunny/original.png": "brief",
            "Pictures/Shot.scrunny/original.png": "new shot",
            "Pictures/Safari/Page.scrunny/original.png": "new page",
            "Pictures/Safari/.scrunny-folder": "purple",
            "Pictures/Stray.scrunnyrec/screen.mp4": "stray",
            "Clip.mp4": "clip export",
            "Clip 2.gif": "clip gif",
            "Gravação 2026-12-20 10.11.12.mp4": "dated export",
            "Project.scrunny": "project copy",
            "Holiday.mp4": "holiday",
            "readme.txt": "readme",
            "Exports/Clip.mp4": "existing export",
            "Exports/Finder.scrunny/original.png": "finder shot",
            "Exports/Finder.scrunnyrec/screen.mp4": "finder clip",
            "Exports/Backup/Copy.scrunny/original.png": "backup",
            "Exports/Acme/.scrunny-folder": "acme",
            "Exports/Acme/Ad.scrunnyrec/screen.mp4": "ad",
            "Exports/Acme/ad.mp4": "ad export",
            "Exports/Sent.scrunny": "sent copy",
            "Exports/Plain/notes.txt": "plain"
        ], to: library)
        try write(["Far.scrunny/original.png": "outside"], to: outside)
        let links = ["Linked", "Linked.scrunny", "Linked.mp4", "Exports/Linked", "Exports/Linked.scrunny"]
        for name in links {
            try files.createSymbolicLink(at: library.appendingPathComponent(name), withDestinationURL: outside)
        }
        let empty = ["Exports/Cliente", "Vendor", "Personal/Drafts", "Pictures/Loose"].map {
            library.appendingPathComponent($0, isDirectory: true)
        }
        for folder in empty { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        var expected = [
            "Pictures/Shot.scrunny/original.png": "new shot",
            "Pictures/Shot 2.scrunny/original.png": "root shot",
            "Pictures/Old.moldura/original.png": "legacy shot",
            "Models/Clip.scrunnyrec/screen.mp4": "root clip",
            "Models/Clip.scrunnyrec/project.json": "edits",
            "Models/Stray.scrunnyrec/screen.mp4": "stray",
            ".scrunny/settings.json": "settings",
            ".scrunny/backgrounds/blue.png": "background",
            "Pictures/Safari/.scrunny-folder": "purple",
            "Pictures/Safari/Page.scrunny/original.png": "new page",
            "Pictures/Safari/Page 2.scrunny/original.png": "page",
            "Models/Safari/.scrunny-folder": "blue",
            "Models/Safari/Demo.scrunnyrec/screen.mp4": "demo",
            "Models/Safari/GitHub/.scrunny-folder": "gray",
            "Models/Safari/GitHub/PR.scrunnyrec/screen.mp4": "pull request",
            "Pictures/Empty/.scrunny-folder": "red",
            "Pictures/Mixed/.scrunny-folder": "green",
            "Pictures/Mixed/Shot.scrunny/original.png": "mixed shot",
            "Mixed/notes.txt": "notes",
            "Personal/video.mp4": "personal",
            "Personal/A/B/Deep.scrunny/original.png": "too deep",
            "Pictures/Client/.scrunny-folder": "client",
            "Pictures/Client/Brief.scrunny/original.png": "brief",
            "Exports/Clip.mp4": "existing export",
            "Pictures/Exports/Finder.scrunny/original.png": "finder shot",
            "Models/Exports/Finder.scrunnyrec/screen.mp4": "finder clip",
            "Pictures/Exports/Backup/Copy.scrunny/original.png": "backup",
            "Models/Exports/Acme/.scrunny-folder": "acme",
            "Models/Exports/Acme/Ad.scrunnyrec/screen.mp4": "ad",
            "Exports/Acme/ad.mp4": "ad export",
            "Exports/Sent.scrunny": "sent copy",
            "Exports/Plain/notes.txt": "plain",
            "Exports/Clip 2.mp4": "clip export",
            "Exports/Clip 2.gif": "clip gif",
            "Exports/Gravação 2026-12-20 10.11.12.mp4": "dated export",
            "Exports/Project.scrunny": "project copy",
            "Holiday.mp4": "holiday",
            "readme.txt": "readme"
        ]
        let migration = ProjectsMigration(source: nil, destination: library, exports: exports, customExports: custom)
        try expect(!migration.isOrganized(), "pending layout")
        for _ in 0..<3 {
            try expect(migration.organize(), "finished exports")
            let conflicts = library.appendingPathComponent(".scrunny/conflicts", isDirectory: true)
            let ids = try files.contentsOfDirectory(atPath: conflicts.path)
            try expect(ids.count == 1, "conflicting markers")
            expected[".scrunny/conflicts/\(ids[0])/Safari/.scrunny-folder"] = "blue"
            try verify(expected, at: library)
            let pictures = try files.contentsOfDirectory(atPath: library.appendingPathComponent("Pictures/Safari").path)
            try expect(Set(pictures) == [".scrunny-folder", "Page.scrunny", "Page 2.scrunny"], "folder that can be trashed")
            try expect(migration.isOrganized(), "finished layout")
            for folder in empty { try expect(exists(folder), "unmarked folder \(folder.lastPathComponent)") }
            try expect(!exists(library.appendingPathComponent("Safari")), "emptied app folder")
            try expect(!exists(library.appendingPathComponent("Empty")), "emptied manual folder")
            try expect(!exists(library.appendingPathComponent("Pictures/Safari/GitHub")), "folder without screenshots")
            try expect(exists(custom), "custom export folder")
            for name in links {
                let target = try files.destinationOfSymbolicLink(atPath: library.appendingPathComponent(name).path)
                try expect(target == outside.path, "link \(name)")
            }
        }
        try verify(["Far.scrunny/original.png": "outside"], at: outside)

        try write(["Later.scrunny/original.png": "later", "Later/.scrunny-folder": "later"], to: library)
        try migration.prepareRoots()
        try verify(expected.merging([
            "Later.scrunny/original.png": "later", "Later/.scrunny-folder": "later"
        ]) { value, _ in value }, at: library)
    }

    private static func checkUpgrade(in root: URL) throws {
        let old = root.appendingPathComponent("Scrunny", isDirectory: true)
        let library = root.appendingPathComponent("Scrunny Projects", isDirectory: true)
        try write([
            "Mail/.scrunny-folder": "mail",
            "Mail/Inbox.scrunny/original.png": "inbox",
            "Mail/Reply.scrunnyrec/screen.mp4": "reply",
            ".scrunny/settings.json": "settings"
        ], to: old)
        let migration = ProjectsMigration(source: old, destination: library)
        for _ in 0..<2 {
            try migration.run()
            try migration.organize()
            try expect(!exists(old), "old library after upgrade")
            try expect(!exists(library.appendingPathComponent("Mail")), "app folder after upgrade")
            try verify([
                "Pictures/Mail/.scrunny-folder": "mail",
                "Pictures/Mail/Inbox.scrunny/original.png": "inbox",
                "Models/Mail/.scrunny-folder": "mail",
                "Models/Mail/Reply.scrunnyrec/screen.mp4": "reply",
                ".scrunny/settings.json": "settings"
            ], at: library)
        }
    }

    private static func checkReservedNames(in library: URL) throws {
        try write([
            "Pictures/.scrunny-folder": "manual",
            "Pictures/Web/Clip.scrunnyrec/screen.mp4": "clip",
            "Pictures/Shot.scrunny/original.png": "shot",
            ".scrunny-legacy-Videos/.scrunny-folder": "interrupted",
            ".scrunny-legacy-Videos/Take.scrunnyrec/screen.mp4": "take"
        ], to: library)
        let migration = ProjectsMigration(source: nil, destination: library)
        try expect(!migration.isOrganized(), "pending reserved names")
        for _ in 0..<2 {
            try migration.organize()
            try verify([
                "Pictures/Pictures/.scrunny-folder": "manual",
                "Pictures/Pictures/Shot.scrunny/original.png": "shot",
                "Models/Pictures/.scrunny-folder": "manual",
                "Models/Pictures/Web/Clip.scrunnyrec/screen.mp4": "clip",
                "Models/Videos/.scrunny-folder": "interrupted",
                "Models/Videos/Take.scrunnyrec/screen.mp4": "take"
            ], at: library)
            try expect(migration.isOrganized(), "finished reserved names")
        }
    }

    private static func checkRefusals(in root: URL) throws {
        let library = root.appendingPathComponent("Library", isDirectory: true)
        let outside = root.appendingPathComponent("Outside", isDirectory: true)
        let link = root.appendingPathComponent("Link", isDirectory: true)
        let entries = [
            "A.scrunny/original.png": "first",
            "App/.scrunny-folder": "app",
            "App/B.scrunny/original.png": "second",
            "App/C.scrunnyrec/screen.mp4": "third"
        ]
        try write(entries, to: library)
        try write(["keep.txt": "keep"], to: outside)
        try files.createSymbolicLink(at: link, withDestinationURL: library)
        try expectRefusal { try ProjectsMigration(source: nil, destination: link).organize() }
        try expectRefusal { _ = try ProjectsMigration(source: nil, destination: link).isOrganized() }

        let videos = library.appendingPathComponent("Videos", isDirectory: true)
        let migration = ProjectsMigration(source: nil, destination: library)
        try files.createSymbolicLink(at: videos, withDestinationURL: outside)
        try expectRefusal { try migration.organize() }
        try expectRefusal { _ = try migration.isOrganized() }
        try expectRefusal { try migration.prepareRoots() }
        try verify(entries, at: library)
        try verify(["keep.txt": "keep"], at: outside)
        try files.removeItem(at: videos)

        let app = library.appendingPathComponent("App", isDirectory: true)
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: app.path)
        defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: app.path) }
        try expectRefusal { try migration.organize() }
        try expectRefusal { _ = try migration.isOrganized() }
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: app.path)
        try verify(entries, at: library)

        let locked = library.appendingPathComponent("App/C.scrunnyrec")
        try files.setAttributes([.immutable: true], ofItemAtPath: locked.path)
        defer { try? files.setAttributes([.immutable: false], ofItemAtPath: locked.path) }
        try expectRefusal { try migration.organize() }
        try verify(entries, at: library)
        try expect(!exists(videos), "layout after rollback")
        try files.setAttributes([.immutable: false], ofItemAtPath: locked.path)
        try migration.organize()
        try expect(migration.isOrganized(), "layout after retry")
    }

    private static func checkExports(in root: URL) throws {
        let library = root.appendingPathComponent("Library", isDirectory: true)
        let entries = ["Project.scrunny": "project copy"]
        try write(entries, to: library)
        try write(["blocker": "file"], to: root)
        let link = root.appendingPathComponent("Link", isDirectory: true)
        try files.createSymbolicLink(at: link, withDestinationURL: root)
        let blocked = root.appendingPathComponent("blocker/Exports", isDirectory: true)
        for (folder, isComplete) in [(nil, true), (library, true), (link, false), (blocked, false)] {
            let migration = ProjectsMigration(source: nil, destination: library, exports: folder)
            try expect(migration.organize() == isComplete, "export result")
            try verify(entries, at: library)
        }
        let videos = library.appendingPathComponent(ProjectLayout.videos, isDirectory: true)
        let migration = ProjectsMigration(source: nil, destination: library, exports: videos)
        try migration.organize()
        try migration.organize()
        try verify(["Videos/Project.scrunny": "project copy"], at: library)
    }

    private static func expect(_ condition: Bool, _ detail: String) throws {
        guard condition else { throw Failure.mismatch(detail) }
    }

    private static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    private static func expectRefusal(_ action: () throws -> Void) throws {
        do { try action() } catch { return }
        throw Failure.mismatch("unsafe layout succeeded")
    }

    private static func expectRefusal(_ migration: ProjectsMigration) throws {
        do { try migration.run() } catch { return }
        throw Failure.mismatch("unsafe move succeeded")
    }

    private static func write(_ entries: [String: String], to folder: URL) throws {
        for (name, value) in entries {
            let url = folder.appendingPathComponent(name)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(value.utf8).write(to: url, options: .withoutOverwriting)
        }
    }

    private static func verify(_ entries: [String: String], at folder: URL) throws {
        var actual: [String: String] = [:]
        for name in try files.subpathsOfDirectory(atPath: folder.path) {
            let url = folder.appendingPathComponent(name)
            if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                actual[name] = try String(contentsOf: url, encoding: .utf8)
            }
        }
        guard actual == entries else { throw Failure.mismatch("\(folder.lastPathComponent): \(actual)") }
    }
}
