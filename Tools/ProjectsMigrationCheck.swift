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
