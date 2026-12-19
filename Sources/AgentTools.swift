import AppKit

struct AgentError: Error {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}

private final class Box<Value>: @unchecked Sendable {
    var value: Value?
}

enum AgentTools {
    private static let scanCache = ScanCache()
    private static let scanLock = NSLock()
    private static let backfillLimit = 40
    private static let defaultImageSize = 1568

    private static var disk: LibraryDisk { .standard }

    static func call(_ name: String, arguments: [String: Any]) -> [String: Any] {
        do {
            let args = Arguments(values: arguments)
            switch name {
            case "take_screenshot": return try takeScreenshot(args)
            case "list_screenshots": return try listScreenshots(args)
            case "search_screenshots": return try searchScreenshots(args)
            case "get_screenshot": return try getScreenshot(args)
            case "rename_screenshot": return try renameScreenshot(args)
            case "move_screenshots": return try moveScreenshots(args)
            case "list_folders": return listFolders()
            case "create_folder": return try createFolder(args)
            case "delete_screenshots": return try deleteScreenshots(args)
            case "organize_library": return organizeLibrary()
            case "copy_screenshot": return try copyScreenshot(args)
            case "share_screenshot" where Cloud.isAvailable: return try shareScreenshot(args)
            case "list_recording_targets": return try listRecordingTargets()
            case "start_recording": return try startRecording(args)
            case "stop_recording": return try stopRecording()
            case "recording_status": return try recordingStatus()
            case "pause_recording": return try pauseRecording(true)
            case "resume_recording": return try pauseRecording(false)
            case "open_recording": return try openRecording(args)
            case "get_recording": return try getRecording(args)
            case "edit_recording": return try editRecording(args)
            case "export_recording": return try exportRecording(args)
            case "get_recording_frame": return try getRecordingFrame(args)
            default: throw AgentError("Unknown tool \(name)")
            }
        } catch let error as AgentError {
            return failure(error.message)
        } catch {
            return failure(error.localizedDescription)
        }
    }

    static func failure(_ message: String) -> [String: Any] {
        ["content": [["type": "text", "text": message]], "isError": true]
    }

    private static func result(_ object: Any, image: CGImage? = nil) -> [String: Any] {
        result(object, images: image.map { [$0] } ?? [])
    }

    private static func result(_ object: Any, images: [CGImage]) -> [String: Any] {
        var content: [[String: Any]] = [["type": "text", "text": JSON.text(object)]]
        for image in images {
            guard let encoded = encode(image) else { continue }
            content.append(["type": "image", "data": encoded.data.base64EncodedString(), "mimeType": encoded.mime])
        }
        return ["content": content]
    }

    private struct Arguments {
        let values: [String: Any]

        func string(_ key: String) -> String? {
            guard let value = values[key] as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        func int(_ key: String) -> Int? {
            if let number = values[key] as? NSNumber { return number.intValue }
            if let text = values[key] as? String { return Int(text) }
            return nil
        }

        func double(_ key: String) -> Double? {
            if let number = values[key] as? NSNumber { return number.doubleValue }
            if let text = values[key] as? String { return Double(text) }
            return nil
        }

        func object(_ key: String) -> [String: Any]? {
            if let object = values[key] as? [String: Any] { return object }
            return string(key).flatMap { JSON.object(Data($0.utf8)) }
        }

        func bool(_ key: String) -> Bool {
            if let number = values[key] as? NSNumber { return number.boolValue }
            if let text = values[key] as? String { return text == "true" }
            return false
        }

        func strings(_ key: String) -> [String] {
            if let list = values[key] as? [String] { return list }
            if let single = values[key] as? String { return [single] }
            return []
        }

        func date(_ key: String) throws -> Date? {
            guard let text = string(key) else { return nil }
            guard let date = AgentTools.parseDate(text) else { throw AgentError("\(key) must be an ISO 8601 date, like 2026-11-29 or 2026-11-29T14:30:00Z") }
            return date
        }
    }

    private static func onMain<Value>(_ work: @MainActor () -> Value) -> Value {
        DispatchQueue.main.sync { MainActor.assumeIsolated { work() } }
    }

    private static func onLibrary<Value>(_ work: @escaping () -> Value) -> Value {
        let box = Box<Value>()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                Library.shared.perform(work) { value in
                    box.value = value
                    done.signal()
                }
            }
        }
        done.wait()
        return box.value!
    }

    private static func relocated(_ relocations: [Relocation]) {
        guard !relocations.isEmpty else { return }
        onMain { Library.shared.onRelocated?(relocations) }
    }

    private static func snapshot(videos: Bool = false) -> LibrarySnapshot {
        scanLock.lock()
        defer { scanLock.unlock() }
        var snapshot = disk.scan(cache: scanCache)
        if !videos {
            snapshot.items.removeAll { $0.isVideo }
        }
        return snapshot
    }

    private static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return formatter.string(from: date)
    }

    static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime], [.withFullDate]] {
            formatter.formatOptions = options
            formatter.timeZone = options == [.withFullDate] ? .current : TimeZone(secondsFromGMT: 0)
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    private static func capture(_ id: String?, videos: Bool = false) throws -> URL {
        guard let id, !id.isEmpty else { throw AgentError("Missing id") }
        var url = id.hasPrefix("/") ? URL(fileURLWithPath: id, isDirectory: true) : disk.root.appendingPathComponent(id, isDirectory: true)
        if [LibraryDisk.originalName, LibraryDisk.economyName].contains(url.lastPathComponent) || (videos && url.lastPathComponent == LibraryDisk.videoName) {
            url = url.deletingLastPathComponent()
        }
        guard disk.isOwnedCapture(url), videos || !LibraryDisk.isVideo(url) else {
            throw AgentError("No screenshot with id \(id). Use list_screenshots or search_screenshots to get valid ids.")
        }
        return url
    }

    private static func folder(of capture: URL) -> String? {
        let root = disk.root.resolvingSymlinksInPath().standardizedFileURL.path
        let parent = capture.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
        guard parent.hasPrefix(root + "/") else { return nil }
        return String(parent.dropFirst(root.count + 1))
    }

    private static func appName(_ source: CaptureSource?) -> String? {
        source?.windowAppName ?? source?.appName
    }

    private static func describe(_ capture: URL) -> [String: Any] {
        let metadata = disk.readMetadata(at: capture)
        let original = LibraryDisk.original(in: capture)
        let size = ImageLoading.info(original)?.size ?? .zero
        let bytes = [original, LibraryDisk.metadata(in: capture), LibraryDisk.thumbnail(in: capture)].reduce(0) { total, url in
            total + ((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
        var info: [String: Any] = [
            "id": capture.path,
            "name": capture.deletingPathExtension().lastPathComponent,
            "path": original.path,
            "folder": folder(of: capture) ?? NSNull(),
            "app": appName(metadata?.source) ?? NSNull(),
            "width": Int(size.width),
            "height": Int(size.height),
            "size_bytes": bytes,
            "created_at": iso(metadata?.createdAt ?? Date())
        ]
        if let title = metadata?.source?.windowTitle {
            info["window_title"] = title
        }
        if metadata?.source?.origin == "agent" {
            info["source"] = "agent"
        }
        return info
    }

    private static func summary(_ item: CaptureItem) -> [String: Any] {
        [
            "id": item.id,
            "name": item.name,
            "folder": item.folder ?? NSNull(),
            "app": item.appName ?? NSNull(),
            "type": item.isVideo ? "video" : "screenshot",
            "created_at": iso(item.createdAt),
            "size_bytes": item.bytes
        ]
    }

    private static func newestFirst(_ items: [CaptureItem]) -> [CaptureItem] {
        items.sorted { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
    }

    private static func encode(_ image: CGImage) -> (data: Data, mime: String)? {
        let rep = NSBitmapImageRep(cgImage: image)
        if let png = rep.representation(using: .png, properties: [:]), png.count <= 1_200_000 {
            return (png, "image/png")
        }
        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else { return nil }
        return (jpeg, "image/jpeg")
    }

    private static func maxSize(_ args: Arguments) -> Int {
        min(max(args.int("max_size") ?? defaultImageSize, 64), 4096)
    }

    private static func framed(_ variant: String?) throws -> Bool {
        switch variant ?? "original" {
        case "original": return false
        case "framed": return true
        default: throw AgentError("variant must be \"original\" or \"framed\"")
        }
    }

    private static func image(_ capture: URL, framed: Bool, maxSize: Int) -> CGImage? {
        guard framed else { return ImageLoading.downsampled(LibraryDisk.original(in: capture), maxPixel: maxSize) }
        let frame = onMain { Library.shared.defaultFrame }
        guard let scene = disk.scene(for: capture, defaultFrame: frame, maxPixel: maxSize) else { return nil }
        let size = scene.canvasSize
        return Renderer.renderImage(scene, scale: min(1, CGFloat(maxSize) / max(size.width, size.height, 1)))
    }

    private static func copy(_ capture: URL, framed: Bool) -> Bool {
        let data: Data?
        if framed {
            let frame = onMain { Library.shared.defaultFrame }
            data = disk.scene(for: capture, defaultFrame: frame).flatMap(Renderer.renderPNG)
        } else {
            data = disk.originalPNG(in: capture)
        }
        guard let data else { return false }
        let tiff = Exporter.tiff(from: data)
        return onMain { Exporter.copyImage(data, tiff: tiff) }
    }

    private static func takeScreenshot(_ args: Arguments) throws -> [String: Any] {
        let target = args.string("target") ?? "screen"
        guard CGPreflightScreenCaptureAccess() else {
            throw AgentError("Scrunny has no Screen Recording permission. Ask the user to open Scrunny and allow it in System Settings > Privacy & Security > Screen Recording.")
        }
        var components: [String]?
        if let folder = args.string("folder") {
            let parts = Organizer.folderComponents(folder)
            guard !parts.isEmpty, folder.components(separatedBy: "/").filter({ !$0.isEmpty }).count <= LibraryDisk.maxFolderDepth else {
                throw AgentError("folder must be a path of at most \(LibraryDisk.maxFolderDepth) levels, like \"Safari/Design\"")
            }
            components = parts
        }
        var arguments: [String]
        var source = onMain { SystemChecks.frontmostSource() }
        switch target {
        case "screen":
            arguments = ["-x", "-D", "\(max(1, args.int("display") ?? 1))"]
        case "window":
            guard let app = args.string("app") else { throw AgentError("target \"window\" needs app (name or bundle id)") }
            let window = try onMain { Result { try findWindow(app) } }.get()
            arguments = ["-x", "-o", "-l", "\(window.id)"]
            source = CaptureSource(
                appBundleID: window.bundleID,
                appName: window.appName,
                windowBundleID: window.bundleID,
                windowAppName: window.appName,
                windowTitle: window.title
            )
        case "region":
            guard let x = args.int("x"), let y = args.int("y"), let width = args.int("width"), let height = args.int("height"), width > 0, height > 0 else {
                throw AgentError("target \"region\" needs x, y, width and height in points (top-left origin, global display coordinates)")
            }
            arguments = ["-x", "-R", "\(x),\(y),\(width),\(height)"]
        case "interactive":
            arguments = ["-i", "-x"]
        default:
            throw AgentError("target must be \"screen\", \"window\", \"region\" or \"interactive\"")
        }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("scrunny-agent-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = arguments + [temporary.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard let info = ImageLoading.info(temporary), min(info.size.width, info.size.height) >= 4 else {
            try? FileManager.default.removeItem(at: temporary)
            throw AgentError(target == "interactive" ? "The user cancelled the selection" : "screencapture returned no image. Check the display number or region.")
        }
        if target == "interactive" {
            let picked = source
            source = onMain { SystemChecks.addingWindowUnderMouse(to: picked) }
        }
        source.origin = "agent"
        let scale = info.dpiScale ?? onMain { NSScreen.main?.backingScaleFactor ?? 2 }
        let name = args.string("name")
        let box = Box<URL>()
        let done = DispatchSemaphore(value: 0)
        let pinnedSource = source
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                Library.shared.store(temporary: temporary, pixelScale: scale, source: pinnedSource, recognizesText: false) { url, _ in
                    box.value = url
                    done.signal()
                }
            }
        }
        done.wait()
        guard var stored = box.value else {
            try? FileManager.default.removeItem(at: temporary)
            throw AgentError("Could not save the screenshot in the library")
        }
        let start = stored
        if components != nil || name != nil {
            let disk = disk
            stored = onLibrary { () -> URL in
                var current = start
                if let components {
                    var created: [String] = []
                    if let path = try? disk.ensureFolder(OrganizeDestination(components: components, bundleID: nil), created: &created),
                       let relocation = try? disk.moveCapture(current, toFolder: path, byUser: true) {
                        current = relocation.destination
                    }
                }
                if let name, let relocation = try? disk.renameCapture(current, to: name) {
                    current = relocation.destination
                }
                return current
            }
        }
        TextRecognition.schedule(stored)
        let framed = args.bool("framed")
        var details = describe(stored)
        if args.bool("copy") {
            details["copied"] = copy(stored, framed: framed)
        }
        return result(details, image: image(stored, framed: framed, maxSize: maxSize(args)))
    }

    private static func findWindow(_ query: String) throws -> (id: CGWindowID, bundleID: String?, appName: String?, title: String?) {
        let running = NSWorkspace.shared.runningApplications
        var apps = running.filter {
            $0.bundleIdentifier?.caseInsensitiveCompare(query) == .orderedSame || $0.localizedName?.caseInsensitiveCompare(query) == .orderedSame
        }
        if apps.isEmpty {
            apps = running.filter { $0.activationPolicy == .regular && ($0.localizedName?.localizedCaseInsensitiveContains(query) ?? false) }
        }
        guard !apps.isEmpty else { throw AgentError("No running app matches \"\(query)\". Pass the app name as shown in the Dock or its bundle id.") }
        let byPID = Dictionary(apps.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        for window in list {
            guard
                window[kCGWindowLayer] as? Int == 0,
                let pid = window[kCGWindowOwnerPID] as? pid_t,
                let app = byPID[pid],
                let number = window[kCGWindowNumber] as? Int,
                (window[kCGWindowAlpha] as? Double ?? 1) > 0,
                let dictionary = window[kCGWindowBounds] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: dictionary),
                bounds.width >= 40, bounds.height >= 40
            else { continue }
            return (CGWindowID(number), app.bundleIdentifier, app.localizedName, window[kCGWindowName] as? String)
        }
        throw AgentError("\(apps[0].localizedName ?? query) has no visible window on screen. It may be minimized, hidden or on another Space.")
    }

    private static func listScreenshots(_ args: Arguments) throws -> [String: Any] {
        let since = try args.date("since")
        let until = try args.date("until")
        let folder = args.values["folder"] as? String
        let app = args.string("app")
        let query = args.string("query")
        let limit = min(max(args.int("limit") ?? 30, 1), 200)
        let offset = max(0, args.string("cursor").flatMap { Int($0) } ?? 0)
        let type = args.string("type") ?? "screenshot"
        guard ["screenshot", "video", "all"].contains(type) else { throw AgentError("type must be \"screenshot\", \"video\" or \"all\"") }
        let matches = newestFirst(snapshot(videos: type != "screenshot").items).filter { item in
            if type != "all", item.isVideo != (type == "video") { return false }
            if let folder {
                let path = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
                if path.isEmpty {
                    guard item.folder == nil else { return false }
                } else {
                    guard let own = item.folder, own.caseInsensitiveCompare(path) == .orderedSame || own.lowercased().hasPrefix(path.lowercased() + "/") else { return false }
                }
            }
            if let app, !(item.appName?.localizedCaseInsensitiveContains(app) ?? false), item.appBundleID?.caseInsensitiveCompare(app) != .orderedSame {
                return false
            }
            if let since, item.createdAt < since { return false }
            if let until, item.createdAt > until { return false }
            if let query, !item.name.localizedStandardContains(query) { return false }
            return true
        }
        let page = matches.dropFirst(offset).prefix(limit)
        let items: [[String: Any]] = page.map { item in
            var entry = summary(item)
            entry["has_text"] = !(disk.readMetadata(at: item.url)?.text ?? "").isEmpty
            return entry
        }
        let next = offset + page.count
        return result([
            "items": items,
            "total": matches.count,
            "next_cursor": next < matches.count ? String(next) as Any : NSNull()
        ])
    }

    private static func searchScreenshots(_ args: Arguments) throws -> [String: Any] {
        guard let needle = args.string("text") else { throw AgentError("Missing text") }
        let limit = min(max(args.int("limit") ?? 20, 1), 100)
        let items = newestFirst(snapshot().items)
        var texts = items.map { disk.readMetadata(at: $0.url)?.text }
        let missing = texts.indices.filter { texts[$0] == nil }
        let batch = Array(missing.prefix(backfillLimit))
        if !batch.isEmpty {
            let lock = NSLock()
            let disk = disk
            DispatchQueue.global(qos: .utility).sync {
                DispatchQueue.concurrentPerform(iterations: batch.count) { index in
                    let position = batch[index]
                    let text = TextRecognition.recognizeAndStore(items[position].url, disk: disk)
                    lock.lock()
                    texts[position] = text
                    lock.unlock()
                }
            }
        }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let words = needle.split(whereSeparator: \.isWhitespace).map(String.init)
        var found: [[String: Any]] = []
        for (index, item) in items.enumerated() {
            let text = texts[index] ?? ""
            let haystack = item.name + "\n" + text
            let phrase = text.range(of: needle, options: options)
            guard phrase != nil || item.name.range(of: needle, options: options) != nil
                || words.allSatisfy({ haystack.range(of: $0, options: options) != nil }) else { continue }
            var entry = summary(item)
            let anchor = phrase ?? words.lazy.compactMap { text.range(of: $0, options: options) }.first
            entry["snippet"] = anchor.map { snippet(text, around: $0) } ?? item.name
            found.append(entry)
            if found.count == limit { break }
        }
        return result([
            "items": found,
            "ocr_pending": missing.count - batch.count
        ])
    }

    private static func snippet(_ text: String, around range: Range<String.Index>) -> String {
        let start = text.index(range.lowerBound, offsetBy: -60, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: 60, limitedBy: text.endIndex) ?? text.endIndex
        let body = text[start..<end].components(separatedBy: .newlines).joined(separator: " ")
        return (start > text.startIndex ? "…" : "") + body + (end < text.endIndex ? "…" : "")
    }

    private static func getScreenshot(_ args: Arguments) throws -> [String: Any] {
        let url = try capture(args.string("id"))
        let framed = try framed(args.string("variant"))
        var info = describe(url)
        let metadata = disk.readMetadata(at: url)
        info["text"] = metadata?.text ?? NSNull()
        info["annotations"] = metadata?.annotations.count ?? 0
        info["notes"] = (metadata?.annotations ?? []).filter { $0.kind == .step && !$0.note.isEmpty }.map {
            ["number": Int($0.text) ?? 0, "x": Int($0.start.x.rounded()), "y": Int($0.start.y.rounded()), "comment": $0.note] as [String: Any]
        }
        info["variant"] = framed ? "framed" : "original"
        guard let picture = image(url, framed: framed, maxSize: maxSize(args)) else { throw AgentError("Could not read the image") }
        return result(info, image: picture)
    }

    private static func renameScreenshot(_ args: Arguments) throws -> [String: Any] {
        let url = try capture(args.string("id"), videos: true)
        guard let name = args.string("name") else { throw AgentError("Missing name") }
        let disk = disk
        let outcome = onLibrary { Result { try disk.renameCapture(url, to: name) } }
        guard case .success(let relocation) = outcome else { throw AgentError("Invalid name \"\(name)\"") }
        if let relocation {
            relocated([relocation])
        }
        let current = relocation?.destination ?? url
        return result(["previous_id": url.path, "id": current.path, "name": current.deletingPathExtension().lastPathComponent])
    }

    private static func moveScreenshots(_ args: Arguments) throws -> [String: Any] {
        let ids = args.strings("ids")
        guard !ids.isEmpty else { throw AgentError("Missing ids") }
        guard let raw = args.values["folder"] as? String else { throw AgentError("Missing folder. Use \"\" to move out of every folder.") }
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        var components: [String]?
        if !trimmed.isEmpty {
            let parts = Organizer.folderComponents(trimmed)
            guard !parts.isEmpty, trimmed.components(separatedBy: "/").count <= LibraryDisk.maxFolderDepth else {
                throw AgentError("folder must be a path of at most \(LibraryDisk.maxFolderDepth) levels, like \"Safari/Design\"")
            }
            components = parts
        }
        var failed: [[String: Any]] = []
        var urls: [URL] = []
        for id in ids {
            do { urls.append(try capture(id, videos: true)) } catch let error as AgentError { failed.append(["id": id, "error": error.message]) }
        }
        let disk = disk
        let outcome = onLibrary { () -> (folder: String?, created: [String], moved: [Relocation], errors: [URL]) in
            var created: [String] = []
            var folder: String?
            if let components {
                guard let path = try? disk.ensureFolder(OrganizeDestination(components: components, bundleID: nil), created: &created) else {
                    return (nil, [], [], urls)
                }
                folder = path
            }
            var moved: [Relocation] = []
            var errors: [URL] = []
            for url in urls {
                do {
                    if let relocation = try disk.moveCapture(url, toFolder: folder) {
                        moved.append(relocation)
                    }
                } catch {
                    errors.append(url)
                }
            }
            return (folder, created, moved, errors)
        }
        relocated(outcome.moved)
        failed += outcome.errors.map { ["id": $0.path, "error": "Could not move"] }
        return result([
            "folder": outcome.folder.map { $0 as Any } ?? NSNull(),
            "created_folders": outcome.created,
            "moved": outcome.moved.map { ["previous_id": $0.origin.path, "id": $0.destination.path] },
            "failed": failed
        ])
    }

    private static func listFolders() -> [String: Any] {
        let snapshot = snapshot()
        var counts: [String: Int] = [:]
        var totals: [String: Int] = [:]
        var unfiled = 0
        for item in snapshot.items {
            guard let folder = item.folder else {
                unfiled += 1
                continue
            }
            counts[folder, default: 0] += 1
            var path = folder
            while !path.isEmpty {
                totals[path, default: 0] += 1
                path = path.contains("/") ? (path as NSString).deletingLastPathComponent : ""
            }
        }
        func nodes(under parent: String?) -> [[String: Any]] {
            snapshot.folders.filter { $0.parent == parent }.map { folder in
                [
                    "name": folder.name,
                    "path": folder.path,
                    "count": counts[folder.path] ?? 0,
                    "total": totals[folder.path] ?? 0,
                    "children": nodes(under: folder.path)
                ]
            }
        }
        return result([
            "total": snapshot.items.count,
            "unfiled": unfiled,
            "max_depth": LibraryDisk.maxFolderDepth,
            "folders": nodes(under: nil)
        ])
    }

    private static func createFolder(_ args: Arguments) throws -> [String: Any] {
        guard let name = args.string("name"), let leaf = LibraryDisk.sanitizedFolderName(name) else { throw AgentError("Missing or invalid name") }
        let parent = args.string("parent")?.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let parents = parent.map { $0.isEmpty ? [] : $0.components(separatedBy: "/") } ?? []
        let components = parents.compactMap(LibraryDisk.sanitizedFolderName) + [leaf]
        guard parents.count + 1 <= LibraryDisk.maxFolderDepth, components.count == parents.count + 1 else {
            throw AgentError("Folders nest at most \(LibraryDisk.maxFolderDepth) levels, like \"Safari/Design\"")
        }
        let disk = disk
        let outcome = onLibrary { () -> (path: String?, created: [String]) in
            var created: [String] = []
            let path = try? disk.ensureFolder(OrganizeDestination(components: components, bundleID: nil), created: &created)
            return (path, created)
        }
        guard let path = outcome.path else { throw AgentError("Could not create the folder") }
        return result(["path": path, "created": outcome.created.contains(path)])
    }

    private static func deleteScreenshots(_ args: Arguments) throws -> [String: Any] {
        let ids = args.strings("ids")
        guard !ids.isEmpty else { throw AgentError("Missing ids") }
        var failed: [[String: Any]] = []
        var urls: [URL] = []
        for id in ids {
            do { urls.append(try capture(id, videos: true)) } catch let error as AgentError { failed.append(["id": id, "error": error.message]) }
        }
        let box = Box<[URL: URL]>()
        let done = DispatchSemaphore(value: 0)
        if urls.isEmpty {
            done.signal()
        } else {
            let pending = urls
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    Library.shared.onWillRemove?(pending)
                    NSWorkspace.shared.recycle(pending) { trashed, _ in
                        box.value = trashed
                        done.signal()
                    }
                }
            }
        }
        done.wait()
        onMain { Library.shared.rescan() }
        let trashed = box.value ?? [:]
        let paths = Dictionary(trashed.map { ($0.key.standardizedFileURL.path, $0.value.path) }, uniquingKeysWith: { first, _ in first })
        var removed: [[String: Any]] = []
        for url in urls {
            if let destination = paths[url.standardizedFileURL.path] {
                removed.append(["id": url.path, "trash_path": destination])
            } else {
                failed.append(["id": url.path, "error": "Could not move to the Trash"])
            }
        }
        return result(["trashed": removed, "failed": failed])
    }

    private static func organizeLibrary() -> [String: Any] {
        let rules = onMain { Library.shared.rules }
        let captures = snapshot().items.filter { $0.folder == nil }.map(\.url)
        let disk = disk
        let outcome = onLibrary { disk.organize(disk.organizePlan(for: captures, rules: rules)) }
        relocated(outcome.moved)
        return result([
            "moved": outcome.moved.count,
            "created_folders": outcome.created,
            "moves": outcome.moved.map { ["previous_id": $0.origin.path, "id": $0.destination.path, "folder": folder(of: $0.destination) ?? NSNull()] as [String: Any] }
        ])
    }

    private static func copyScreenshot(_ args: Arguments) throws -> [String: Any] {
        let url = try capture(args.string("id"))
        let framed = try framed(args.string("variant") ?? "framed")
        guard copy(url, framed: framed) else { throw AgentError("Could not copy to the clipboard") }
        return result(["id": url.path, "copied": true, "variant": framed ? "framed" : "original"])
    }

    private static func shareScreenshot(_ args: Arguments) throws -> [String: Any] {
        guard let id = args.string("id") else { throw AgentError("Missing id") }
        var url = id.hasPrefix("/") ? URL(fileURLWithPath: id, isDirectory: true) : disk.root.appendingPathComponent(id, isDirectory: true)
        if [LibraryDisk.originalName, LibraryDisk.economyName, LibraryDisk.videoName].contains(url.lastPathComponent) {
            url = url.deletingLastPathComponent()
        }
        guard disk.isOwnedCapture(url) else {
            throw AgentError("No screenshot or recording with id \(id). Use list_screenshots or search_screenshots to get valid ids.")
        }
        guard onMain({ Cloud.shared.isConnected }) else {
            throw AgentError("Scrunny Cloud is not connected. Ask the user to open Scrunny Settings > Cloud, connect an account and pick a plan.")
        }
        let capture = url
        let outcome: Result<CloudLink, Error> = blocking {
            do {
                return .success(try await Cloud.shared.link(for: capture))
            } catch {
                return .failure(error)
            }
        }
        switch outcome {
        case .success(let link):
            return result(["id": capture.path, "shareUrl": link.shareUrl])
        case .failure(let error as CloudError) where error.needsPlan:
            throw AgentError("\(error.localizedDescription) Plans: \(CloudAPI.baseURL.appendingPathComponent("cloud").absoluteString)")
        case .failure(let error):
            throw AgentError(error.localizedDescription)
        }
    }

    private static func blocking<Value>(_ work: @escaping @Sendable () async -> Value) -> Value {
        let box = Box<Value>()
        let done = DispatchSemaphore(value: 0)
        Task {
            box.value = await work()
            done.signal()
        }
        done.wait()
        return box.value!
    }

    private static func requireRecordingAccess() throws {
        guard onMain({ License.shared.isPro }) else { throw AgentError("Screen recording requires Scrunny Pro") }
        guard CGPreflightScreenCaptureAccess() else {
            throw AgentError("Scrunny has no Screen Recording permission. Ask the user to open Scrunny and allow it in System Settings > Privacy & Security > Screen Recording.")
        }
    }

    private static func listRecordingTargets() throws -> [String: Any] {
        let windows = blocking { await RecordingSelection.candidates() }
        let displays: [[String: Any]] = onMain {
            NSScreen.screens.compactMap { screen in
                screen.displayID.map { ["id": Int($0), "name": screen.localizedName, "width": Int(screen.frame.width), "height": Int(screen.frame.height), "main": screen == NSScreen.screens.first] }
            }
        }
        return result([
            "displays": displays,
            "windows": windows.map { ["id": Int($0.id), "app": $0.source.windowAppName ?? NSNull(), "title": $0.source.windowTitle ?? NSNull(), "width": Int($0.rect.width), "height": Int($0.rect.height)] as [String: Any] }
        ])
    }

    @MainActor
    private static func recordingPick(_ args: Arguments) async throws -> RecordingPick {
        guard let primary = NSScreen.screens.first else { throw AgentError("No display found") }
        if let id = args.int("window") {
            guard let window = await RecordingSelection.candidates().first(where: { Int($0.id) == id }) else {
                throw AgentError("No on-screen window with id \(id). Use list_recording_targets.")
            }
            let center = NSPoint(x: window.rect.midX, y: window.rect.midY)
            let host = NSScreen.screens.first { $0.frame.contains(center) } ?? primary
            return RecordingPick(mode: .window, screen: host, rect: window.rect, windowID: window.id, source: window.source)
        }
        if let area = args.values["area"] as? [String: Any] {
            let box = Arguments(values: area)
            guard let x = box.int("x"), let y = box.int("y"), let width = box.int("width"), let height = box.int("height"), width > 0, height > 0 else {
                throw AgentError("area needs x, y, width and height in points (top-left origin, global display coordinates)")
            }
            let rect = NSRect(x: x, y: Int(primary.frame.maxY) - y - height, width: width, height: height)
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let host = NSScreen.screens.first { $0.frame.contains(center) } ?? primary
            return RecordingPick(mode: .area, screen: host, rect: rect, windowID: nil, source: nil)
        }
        guard let id = args.int("display") else { return .display(primary) }
        guard let screen = NSScreen.screens.first(where: { Int($0.displayID ?? 0) == id }) else {
            throw AgentError("No display with id \(id). Use list_recording_targets.")
        }
        return .display(screen)
    }

    private static func startRecording(_ args: Arguments) throws -> [String: Any] {
        try requireRecordingAccess()
        let seconds = args.int("duration_seconds")
        if let seconds, seconds < 1 { throw AgentError("duration_seconds must be at least 1") }
        let countdown = args.values["countdown"] == nil ? false : args.bool("countdown")
        let outcome: Result<[String: Any], AgentError> = blocking { @MainActor in
            let controller = RecordingController.shared
            guard controller.phase == .idle else { return .failure(AgentError("A recording is already in progress or being set up")) }
            let preferences = RecordingPreferences.shared
            let previous = (preferences.microphone, preferences.systemAudio, preferences.webcam)
            preferences.microphone = args.bool("mic")
            preferences.systemAudio = args.bool("system_audio")
            preferences.webcam = args.bool("webcam")
            defer { (preferences.microphone, preferences.systemAudio, preferences.webcam) = previous }
            do {
                let pick = try await recordingPick(args)
                guard await controller.start(pick, countdown: countdown) else { return .failure(AgentError("Could not start the recording. Check the Screen Recording permission and the target.")) }
            } catch let error as AgentError {
                return .failure(error)
            } catch {
                return .failure(AgentError(error.localizedDescription))
            }
            guard let seconds else { return .success(["status": "started"]) }
            try? await Task.sleep(for: .seconds(seconds))
            return await finishRecording()
        }
        return try result(outcome.get())
    }

    @MainActor
    private static func finishRecording() async -> Result<[String: Any], AgentError> {
        guard let stored = await RecordingController.shared.stop() else { return .failure(AgentError("No recording in progress, or it could not be saved")) }
        let video = LibraryDisk.video(in: stored)
        return .success([
            "id": stored.path,
            "path": video.path,
            "duration": await VideoFiles.duration(video) ?? NSNull(),
            "folder": folder(of: stored) ?? NSNull()
        ])
    }

    private static func stopRecording() throws -> [String: Any] {
        let outcome = blocking { @MainActor in await finishRecording() }
        return try result(outcome.get())
    }

    private static func recordingStatus() throws -> [String: Any] {
        let state = onMain { (RecordingController.shared.isRecording, RecordingController.shared.elapsed, RecordingController.shared.isPaused) }
        return result(["recording": state.0, "elapsed": state.0 ? state.1 : 0, "paused": state.0 && state.2])
    }

    private static func pauseRecording(_ paused: Bool) throws -> [String: Any] {
        let state: (recording: Bool, paused: Bool, elapsed: TimeInterval) = onMain {
            let controller = RecordingController.shared
            if controller.isRecording, controller.isPaused != paused {
                controller.togglePause()
            }
            return (controller.isRecording, controller.isPaused, controller.elapsed)
        }
        guard state.recording else { throw AgentError("No recording in progress") }
        return result(["recording": true, "paused": state.paused, "elapsed": state.elapsed])
    }

    private static func openRecording(_ args: Arguments) throws -> [String: Any] {
        let url = try recording(args.string("id"))
        onMain { RecordingEditorWindow.show(capture: url) }
        return result(["id": url.path, "opened": true])
    }

    private static func recording(_ id: String?) throws -> URL {
        guard let id, !id.isEmpty else { throw AgentError("Missing id") }
        var url = id.hasPrefix("/") ? URL(fileURLWithPath: id, isDirectory: true) : disk.root.appendingPathComponent(id, isDirectory: true)
        if !LibraryDisk.isVideo(url) {
            url = url.deletingLastPathComponent()
        }
        guard LibraryDisk.isVideo(url), disk.isOwnedCapture(url) else {
            throw AgentError("No recording with id \(id). Use list_screenshots with type \"video\" to get valid ids.")
        }
        guard onMain({ License.shared.isPro }) else { throw AgentError("Editing recordings requires Scrunny Pro") }
        return url
    }

    private static func onRecording<Value>(_ work: @escaping @MainActor @Sendable () async throws -> Value) throws -> Value {
        let outcome: Result<Value, Error> = blocking { @MainActor in
            do {
                return .success(try await work())
            } catch {
                return .failure(error)
            }
        }
        return try outcome.get()
    }

    private static func getRecording(_ args: Arguments) throws -> [String: Any] {
        let url = try recording(args.string("id"))
        let transcribe = args.bool("transcribe")
        return result(try onRecording { try await RecordingAgent.describe(url, transcribe: transcribe) })
    }

    private static func editRecording(_ args: Arguments) throws -> [String: Any] {
        let url = try recording(args.string("id"))
        guard let changes = args.object("changes"), !changes.isEmpty else {
            throw AgentError("changes must be an object with the project fields to change")
        }
        return result(try onRecording { try await RecordingAgent.edit(url, changes: changes) })
    }

    private static func exportRecording(_ args: Arguments) throws -> [String: Any] {
        let url = try recording(args.string("id"))
        return result(try onRecording { try await RecordingAgent.export(url) })
    }

    private static func getRecordingFrame(_ args: Arguments) throws -> [String: Any] {
        let url = try recording(args.string("id"))
        var times = (args.values["times"] as? [NSNumber])?.map(\.doubleValue)
        if let time = args.double("time") {
            times = [time] + (times ?? [])
        }
        let count = min(max(args.int("count") ?? 6, 1), 12)
        if let times, times.count > 12 { throw AgentError("Ask for at most 12 frames per call") }
        let many = (times?.count ?? count) > 1
        let size = args.int("max_size") == nil && many ? 768 : maxSize(args)
        let frames = try onRecording { try await RecordingAgent.frames(url, times: times, count: count, maxSize: size) }
        return result(["id": url.path, "frames": frames.map(\.info)], images: frames.map(\.image))
    }
}
