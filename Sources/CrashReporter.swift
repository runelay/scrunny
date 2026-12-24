import AppKit

struct CrashReport: Sendable {
    let version: String
    let system: String
    let text: String

    private struct Header: Decodable {
        let app_version: String?
        let os_version: String?
        let bundleID: String?
    }

    init?(contents: String, bundleID: String?) {
        let parts = contents.split(separator: "\n", maxSplits: 1)
        guard
            parts.count == 2,
            let header = try? JSONDecoder().decode(Header.self, from: Data(parts[0].utf8)), header.bundleID == bundleID,
            let body = try? JSONSerialization.jsonObject(with: Data(parts[1].utf8)) as? [String: Any]
        else { return nil }
        version = header.app_version.flatMap { $0.isEmpty ? nil : $0 } ?? "unknown"
        system = header.os_version ?? "macOS"
        let images = body["usedImages"] as? [[String: Any]] ?? []
        let threads = body["threads"] as? [[String: Any]] ?? []
        let exception = body["exception"] as? [String: Any]
        let termination = body["termination"] as? [String: Any]
        var lines = [
            "Scrunny \(version), \(system), \(body["modelCode"] as? String ?? "Mac"), \(body["cpuType"] as? String ?? "")",
            "Exception: \(exception?["type"] as? String ?? "?") \(exception?["signal"] as? String ?? "") \(exception?["subtype"] as? String ?? "")",
            "Reason: \(termination?["indicator"] as? String ?? "?")"
        ]
        for (library, messages) in (body["asi"] as? [String: [String]] ?? [:]).sorted(by: { $0.key < $1.key }) {
            lines += messages.map { "\(library): \($0)" }
        }
        let stack = { (title: String, frames: [[String: Any]]) -> [String] in
            guard !frames.isEmpty else { return [] }
            return ["", title] + frames.prefix(60).enumerated().map { index, frame in
                let image = (frame["imageIndex"] as? Int).flatMap { images.indices.contains($0) ? images[$0]["name"] as? String : nil } ?? "?"
                let symbol = (frame["symbol"] as? String).map { " \($0) + \(frame["symbolLocation"] as? Int ?? 0)" } ?? ""
                return "\(index) \(image) + \(frame["imageOffset"] as? Int ?? 0)\(symbol)"
            }
        }
        lines += stack("Last exception:", body["lastExceptionBacktrace"] as? [[String: Any]] ?? [])
        if let index = body["faultingThread"] as? Int, threads.indices.contains(index) {
            lines += stack("Thread \(index):", threads[index]["frames"] as? [[String: Any]] ?? [])
        }
        if let app = images.first(where: { $0["name"] as? String == "Scrunny" }) {
            lines += ["", "Binary: \(app["arch"] as? String ?? "?") \(app["uuid"] as? String ?? "?")"]
        }
        text = String(lines.joined(separator: "\n").replacingOccurrences(of: NSHomeDirectory(), with: "~").prefix(30_000))
    }

    static func latest(since date: Date, in folder: URL) -> CrashReport? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files
            .filter { $0.pathExtension == "ips" && $0.lastPathComponent.hasPrefix("Scrunny-") }
            .compactMap { file in
                (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { (file, $0) }
            }
            .filter { $0.1 > date }
            .sorted { $0.1 > $1.1 }
            .lazy
            .compactMap { file, _ in (try? String(contentsOf: file, encoding: .utf8)).flatMap { CrashReport(contents: $0, bundleID: Bundle.main.bundleIdentifier) } }
            .first
    }
}

@MainActor
enum CrashReporter {
    private static let key = "lastCrashCheck"
    private static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports", isDirectory: true)

    static func offer() {
        let last = UserDefaults.standard.object(forKey: key) as? Date
        UserDefaults.standard.set(Date(), forKey: key)
        guard let last else { return }
        let folder = folder
        Task {
            guard let report = await Task.detached(operation: { CrashReport.latest(since: last, in: folder) }).value, ask(report) else { return }
            do {
                try await send(report)
            } catch {
                let alert = NSAlert()
                alert.messageText = L10n.tr("crash.failed")
                alert.informativeText = L10n.tr("crash.failed.detail")
                alert.runModal()
            }
        }
    }

    private static func ask(_ report: CrashReport) -> Bool {
        let alert = NSAlert()
        alert.messageText = L10n.tr("crash.title")
        alert.informativeText = L10n.tr("crash.message")
        alert.addButton(withTitle: L10n.tr("crash.send"))
        alert.addButton(withTitle: L10n.tr("crash.skip")).keyEquivalent = "\u{1b}"
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 420, height: 160)
        scroll.borderType = .lineBorder
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
            view.string = report.text
        }
        alert.accessoryView = scroll
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func send(_ report: CrashReport) async throws {
        var request = URLRequest(url: CloudAPI.baseURL.appendingPathComponent("api/reports"))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["version": report.version, "system": report.system, "report": report.text])
        let (_, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 204 else { throw URLError(.badServerResponse) }
    }
}
