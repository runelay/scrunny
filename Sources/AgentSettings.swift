import AppKit
import SwiftUI

@MainActor
final class ClaudeConnector: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var output: String?
    @Published private(set) var succeeded = false

    let executable: URL? = ClaudeConnector.findClaude()

    private static func findClaude() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
            home.appendingPathComponent(".local/bin/claude").path,
            home.appendingPathComponent(".claude/local/claude").path
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    func connect() {
        guard let executable, !isRunning else { return }
        isRunning = true
        output = nil
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = ["mcp", "add", "--scope", "user", "scrunny", "--", MCPServer.executable, MCPServer.argument]
        var environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        environment["PATH"] = ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/.claude/local", "/usr/bin", "/bin"].joined(separator: ":")
        process.environment = environment
        process.standardOutput = pipe
        process.standardError = pipe
        process.terminationHandler = { [weak self] finished in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let status = finished.terminationStatus
            DispatchQueue.main.async { self?.finish(status: status, text: text) }
        }
        do {
            try process.run()
        } catch {
            isRunning = false
            output = L10n.tr("agents.connect.launchfailed", error.localizedDescription)
        }
    }

    private func finish(status: Int32, text: String) {
        isRunning = false
        succeeded = status == 0
        if status == 0 {
            output = L10n.tr("agents.connect.done")
        } else if text.localizedCaseInsensitiveContains("already exists") {
            succeeded = true
            output = L10n.tr("agents.connect.already")
        } else {
            output = text.isEmpty ? L10n.tr("agents.connect.failed", Int(status)) : text
        }
    }
}

struct AgentSettings: View {
    @StateObject private var connector = ClaudeConnector()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L10n.tr("agents.intro"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            SettingsGroup(footer: footer) {
                SettingsRow(L10n.tr("agents.claude.title"), detail: L10n.tr("agents.claude.detail"), logo: .claude) {
                    Button(action: connector.connect) {
                        HStack(spacing: 6) {
                            BrandLogo(brand: .claude, size: 14)
                            Text(connector.isRunning ? L10n.tr("agents.connect.running") : L10n.tr("agents.connect.action"))
                        }
                    }
                        .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                        .disabled(connector.executable == nil || connector.isRunning)
                }
            }
            .animation(Theme.spring, value: connector.output)
            SettingsGroup(title: L10n.tr("agents.manual.title")) {
                VStack(alignment: .leading, spacing: 14) {
                    SnippetBox(brand: .claude, title: "Claude Code", location: L10n.tr("agents.manual.terminal"), text: MCPServer.claudeCommand)
                    SnippetBox(brand: .cursor, title: "Cursor", location: "~/.cursor/mcp.json", text: MCPServer.configSnippet)
                    SnippetBox(brand: .openai, title: "Codex", location: "~/.codex/config.toml", text: MCPServer.codexSnippet)
                }
                .padding(14)
            }
        }
    }

    private var footer: String? {
        connector.output ?? (connector.executable == nil ? L10n.tr("agents.claude.missing") : nil)
    }
}

enum Brand: String {
    case claude, cursor, openai

    var isTemplate: Bool { self != .claude }

    @MainActor private static var cache: [Brand: NSImage] = [:]

    @MainActor var image: NSImage? {
        if let cached = Self.cache[self] { return cached }
        guard let url = Bundle.main.url(forResource: rawValue, withExtension: "pdf", subdirectory: "Logos"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = isTemplate
        Self.cache[self] = image
        return image
    }
}

struct BrandLogo: View {
    let brand: Brand
    var size: CGFloat = 16

    var body: some View {
        if let image = brand.image {
            Image(nsImage: image)
                .renderingMode(brand.isTemplate ? .template : .original)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(Theme.primaryText)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

struct SnippetBox: View {
    let brand: Brand
    let title: String
    let location: String
    let text: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                BrandLogo(brand: brand, size: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.primaryText)
                    Text(location)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.dimText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                Button(copied ? L10n.tr("common.copied") : L10n.tr("common.copy")) {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(text, forType: .string)
                    withAnimation(Theme.spring) { copied = true }
                }
                .buttonStyle(PillButtonStyle(height: 24, fontSize: 11))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.primaryText)
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
        }
    }
}
