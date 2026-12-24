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
    @State private var expanded: Agent?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L10n.tr("agents.intro"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Agent.allCases, id: \.self) { card($0) }
                }
                .fixedSize(horizontal: false, vertical: true)
                if let output = connector.output {
                    Text(output)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.dimText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                        .transition(.opacity)
                }
            }
            .animation(Theme.spring, value: connector.output)
            SettingsGroup(title: L10n.tr("agents.manual.title")) {
                snippet(.claude, location: L10n.tr("agents.manual.terminal"), text: MCPServer.claudeCommand)
                SettingsSeparator()
                snippet(.codex, location: "~/.codex/config.toml", text: MCPServer.codexSnippet)
                SettingsSeparator()
                snippet(.cursor, location: "~/.cursor/mcp.json", text: MCPServer.configSnippet)
            }
        }
    }

    private func snippet(_ agent: Agent, location: String, text: String) -> some View {
        SnippetBox(brand: agent.brand, title: agent.tr("title"), location: location, text: text, isExpanded: expanded == agent) {
            withAnimation(Theme.spring) { expanded = expanded == agent ? nil : agent }
        }
    }

    private func card(_ agent: Agent) -> some View {
        let available = connector.isAvailable(agent)
        return VStack(spacing: 8) {
            BrandLogo(brand: agent.brand, size: 28)
                .opacity(available ? 1 : 0.4)
                .padding(.top, 4)
            Text(agent.tr("title"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            Spacer(minLength: 0)
            if available {
                Button(L10n.tr(connector.running == agent ? "agents.connect.running" : "agents.connect")) { connector.connect(agent) }
                    .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                    .disabled(connector.running != nil)
                    .accessibilityLabel(agent.tr("action"))
            } else {
                Text(L10n.tr("agents.missing"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.dimText)
                    .frame(height: 28)
                    .help(agent.tr("missing"))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.fill))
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
    let isExpanded: Bool
    let onToggle: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onToggle) {
                    HStack(spacing: 10) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.secondaryText)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .frame(width: 10)
                        BrandLogo(brand: brand, size: 16)
                        Text(title)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.primaryText)
                        Text(location)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.dimText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                }
                .buttonStyle(ClickableButtonStyle())
                .accessibilityValue(L10n.tr(isExpanded ? "agents.manual.expanded" : "agents.manual.collapsed"))
                Button(copied ? L10n.tr("common.copied") : L10n.tr("common.copy")) {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(text, forType: .string)
                    withAnimation(Theme.spring) { copied = true }
                }
                .buttonStyle(PillButtonStyle(height: 24, fontSize: 11))
                .fixedSize()
            }
            .frame(height: 44)
            if isExpanded {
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
                .padding(.bottom, 14)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 14)
        .clipped()
    }
}
