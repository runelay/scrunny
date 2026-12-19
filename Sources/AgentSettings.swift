import AppKit
import SwiftUI

enum Agent: String, CaseIterable {
    case claude, codex, cursor

    var brand: Brand {
        switch self {
        case .claude: return .claude
        case .codex: return .openai
        case .cursor: return .cursor
        }
    }

    var arguments: [String] {
        switch self {
        case .claude: return ["mcp", "add", "--scope", "user", "scrunny", "--", MCPServer.executable, MCPServer.argument]
        case .codex, .cursor: return ["mcp", "add", "scrunny", "--", MCPServer.executable, MCPServer.argument]
        }
    }

    func tr(_ key: String) -> String { L10n.tr("agents.\(rawValue).\(key)") }
}

@MainActor
final class AgentConnector: ObservableObject {
    @Published private(set) var running: Agent?
    @Published private(set) var output: String?

    private static let home = FileManager.default.homeDirectoryForCurrentUser.path
    private static let paths = ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/.claude/local"]
    private static let cursorInstall: URL? = {
        let config = JSON.data(["command": MCPServer.executable, "args": [MCPServer.argument]]).base64EncodedString()
        guard let encoded = config.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: "cursor://anysphere.cursor-deeplink/mcp/install?name=scrunny&config=\(encoded)")
    }()

    private let executables: [Agent: URL] = Dictionary(uniqueKeysWithValues: [Agent.claude, .codex].compactMap { agent in
        paths.map { "\($0)/\(agent.rawValue)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
            .map { (agent, URL(fileURLWithPath: $0)) }
    })

    func isAvailable(_ agent: Agent) -> Bool {
        guard agent == .cursor else { return executables[agent] != nil }
        return Self.cursorInstall.flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) } != nil
    }

    func connect(_ agent: Agent) {
        guard running == nil else { return }
        output = nil
        if agent == .cursor {
            guard let url = Self.cursorInstall else { return }
            output = NSWorkspace.shared.open(url) ? agent.tr("done") : agent.tr("missing")
            return
        }
        guard let executable = executables[agent] else { return }
        running = agent
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = agent.arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = (Self.paths + ["/usr/bin", "/bin"]).joined(separator: ":")
        process.environment = environment
        process.standardOutput = pipe
        process.standardError = pipe
        process.terminationHandler = { [weak self] finished in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let status = finished.terminationStatus
            DispatchQueue.main.async { self?.finish(agent, status: status, text: text) }
        }
        do {
            try process.run()
        } catch {
            running = nil
            output = L10n.tr("agents.connect.launchfailed", agent.rawValue, error.localizedDescription)
        }
    }

    private func finish(_ agent: Agent, status: Int32, text: String) {
        running = nil
        if status == 0 {
            output = agent.tr("done")
        } else if text.localizedCaseInsensitiveContains("already exists") {
            output = agent.tr("already")
        } else {
            output = text.isEmpty ? L10n.tr("agents.connect.failed", Int(status)) : text
        }
    }
}

struct AgentSettings: View {
    @StateObject private var connector = AgentConnector()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L10n.tr("agents.intro"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            SettingsGroup(footer: connector.output) {
                ForEach(Agent.allCases, id: \.self) { agent in
                    let available = connector.isAvailable(agent)
                    SettingsRow(agent.tr("title"), detail: available ? L10n.tr("agents.detail") : agent.tr("missing"), logo: agent.brand) {
                        Button { connector.connect(agent) } label: {
                            HStack(spacing: 6) {
                                BrandLogo(brand: agent.brand, size: 14)
                                Text(connector.running == agent ? L10n.tr("agents.connect.running") : agent.tr("action"))
                            }
                        }
                        .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                        .disabled(!available || connector.running != nil)
                    }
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
