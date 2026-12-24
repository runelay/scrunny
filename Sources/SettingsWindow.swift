import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, capture, recording, library, agents, license, cloud, updates, about

    static var visible: [SettingsSection] {
        allCases.filter { ($0 != .cloud || Cloud.isAvailable) && ($0 != .recording || RecordingSettingsPane.isAvailable) }
    }

    var id: String { rawValue }

    var title: String { L10n.tr("settings.section.\(rawValue)") }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .capture: return "camera.viewfinder"
        case .recording: return "record.circle"
        case .library: return "photo.on.rectangle.angled"
        case .agents: return "sparkles"
        case .license: return "checkmark.seal"
        case .cloud: return "icloud"
        case .updates: return "arrow.triangle.2.circlepath"
        case .about: return "info.circle"
        }
    }
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var section: SettingsSection = .general
    @Published var shortcutMessage: String?
    @Published var recordingShortcutMessage: String?
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    static let contentSize = NSSize(width: 720, height: 520)
    static let barHeight: CGFloat = 52

    let model = SettingsModel()
    private(set) var window: NSWindow?
    private var lightObservers: [NSObjectProtocol] = []
    private var languageObserver: NSObjectProtocol?

    func show(library: Library) {
        let window = self.window ?? makeWindow(library: library)
        if !window.isVisible {
            model.shortcutMessage = nil
            window.center(size: window.frameRect(forContentRect: NSRect(origin: .zero, size: Self.contentSize)).size, in: NSWindow.visibleFrameUnderMouse)
        }
        Presence.shared.track(window)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeWindow(library: Library) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.contentSize),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.tr("settings.window.title")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.backgroundColor = Theme.nsWindow
        window.delegate = self
        window.host(SettingsView(library: library, model: model))
        window.setContentSize(Self.contentSize)
        lightObservers = window.keepTrafficLightsCentered(inBarOfHeight: Self.barHeight, leading: 20)
        languageObserver = NotificationCenter.default.addObserver(forName: L10n.didChange, object: nil, queue: .main) { [weak window] _ in
            MainActor.assumeIsolated { window?.title = L10n.tr("settings.window.title") }
        }
        self.window = window
        return window
    }

    func windowWillClose(_ notification: Notification) {
        guard let window, (notification.object as? NSWindow) === window else { return }
        Presence.shared.untrack(window)
    }
}

struct SettingsView: View {
    @ObservedObject var library: Library
    @ObservedObject var model: SettingsModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Theme.hairline).frame(width: 1)
            pane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsSection.visible) { section in
                SettingsSidebarRow(section: section, isSelected: model.section == section) {
                    withAnimation(Theme.spring) { model.section = section }
                }
            }
            Spacer(minLength: 0)
            SettingsSidebarFooter(model: model)
        }
        .padding(.horizontal, 10)
        .padding(.top, SettingsWindowController.barHeight + 4)
        .frame(width: 184)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.sidebar)
    }

    private var pane: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.section.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: SettingsWindowController.barHeight)
            ScrollView(showsIndicators: false) {
                content
                    .padding(.horizontal, 28)
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(model.section)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.content)
    }

    @ViewBuilder
    private var content: some View {
        switch model.section {
        case .general: GeneralSettings()
        case .capture: CaptureSettings(library: library, model: model)
        case .recording: RecordingSettingsPane()
        case .library: LibrarySettingsPane(library: library)
        case .agents: AgentSettings()
        case .license: LicenseSettings()
        case .cloud: CloudSettings()
        case .updates: UpdateSettings()
        case .about: AboutSettings()
        }
    }
}

struct SettingsSidebarRow: View {
    let section: SettingsSection
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: section.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isSelected ? Theme.primaryText : Theme.secondaryText)
                    .frame(width: 18)
                Text(section.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .fill(isSelected ? Theme.rowActive : (isHovered ? Theme.hover : Color.clear))
            )
        }
        .buttonStyle(ClickableButtonStyle())
        .onHover { isHovered = $0 }
        .animation(Theme.spring, value: isHovered)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct SettingsSidebarFooter: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var updates = UpdateCenter.shared

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)
            if let release = updates.available {
                Button(L10n.tr("menu.update_to", release.version)) {
                    withAnimation(Theme.spring) { model.section = .updates }
                }
                .buttonStyle(PillButtonStyle(prominent: true, height: 24, fontSize: 11))
                .fixedSize()
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            } else {
                Text(L10n.tr("settings.sidebar.version", UpdateCenter.currentVersion))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 4)
        }
        .padding(.leading, 10)
        .padding(.bottom, 16)
        .animation(Theme.spring, value: updates.available)
    }
}

struct SettingsGroup<Content: View>: View {
    let title: String?
    let footer: String?
    let content: Content

    init(title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.leading, 4)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.fill))
            if let footer {
                Text(footer)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.dimText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .transition(.opacity)
            }
        }
    }
}

struct SettingsRow<Control: View>: View {
    let title: String
    let detail: String?
    let symbol: String?
    let icon: NSImage?
    let control: Control

    init(_ title: String, detail: String? = nil, symbol: String? = nil, icon: NSImage? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.icon = icon
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 12) {
            if let symbol {
                SettingsIcon(symbol: symbol)
            } else if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.primaryText)
                if let detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.dimText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingsToggleRow: View {
    let title: String
    let detail: String?
    let symbol: String?
    @Binding var isOn: Bool

    init(_ title: String, detail: String? = nil, symbol: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        _isOn = isOn
    }

    var body: some View {
        SettingsRow(title, detail: detail, symbol: symbol) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(SwitchToggleStyle(showsLabel: false))
        }
    }
}

struct SettingsSeparator: View {
    var body: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: 1)
            .padding(.leading, 14)
    }
}

struct GeneralSettings: View {
    @ObservedObject private var health = SetupHealth.shared
    @ObservedObject private var preferences = AppPreferences.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup {
                VisualChoice(
                    title: L10n.tr("settings.general.appearance"),
                    options: AppearanceMode.allCases,
                    selection: preferences.appearance,
                    label: \.title,
                    onSelect: { preferences.appearance = $0 },
                    art: { AppearanceArt(mode: $0) }
                )
            }
            SettingsGroup {
                VisualChoice(
                    title: L10n.tr("settings.general.dock"),
                    detail: preferences.showsInDock ? nil : L10n.tr("settings.general.dock.help"),
                    options: [false, true],
                    selection: preferences.showsInDock,
                    label: { L10n.tr($0 ? "settings.general.dock.always" : "settings.general.dock.menubar") },
                    onSelect: { preferences.showsInDock = $0 },
                    art: { DockArt(showsApp: $0) }
                )
            }
            SettingsGroup {
                SettingsToggleRow(
                    L10n.tr("settings.general.login"),
                    symbol: "power",
                    isOn: Binding(get: { health.loginEnabled }, set: { health.setLogin($0) })
                )
                SettingsSeparator()
                SettingsRow(L10n.tr("settings.general.language"), symbol: "globe") {
                    Picker(L10n.tr("settings.general.language"), selection: $preferences.language) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.label).tag(language)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                    .clickableCursor()
                }
            }
        }
        .onAppear { health.refreshLocal() }
    }
}

struct CaptureSettings: View {
    @ObservedObject var library: Library
    @ObservedObject var model: SettingsModel
    @ObservedObject private var hotKey = HotKeyCenter.shared
    @ObservedObject private var health = SetupHealth.shared

    private var frame: Binding<FrameSettings> {
        Binding(get: { library.defaultFrame }, set: { library.setDefaultFrame($0) })
    }

    private var usesStandard: Bool { hotKey.spec == HotKeyConfig.standard && health.shortcutReady }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(footer: model.shortcutMessage) {
                SettingsRow(L10n.tr("settings.capture.shortcut"), detail: L10n.tr("settings.capture.shortcut.help"), symbol: "camera.viewfinder") {
                    HotKeyRecorder(showsKeys: true) { model.shortcutMessage = ShortcutActions.use($0) }
                }
                SettingsSeparator()
                SettingsRow(L10n.tr("settings.capture.system"), symbol: "command") {
                    if usesStandard {
                        Button(L10n.tr("settings.capture.return")) { model.shortcutMessage = ShortcutActions.returnStandardToSystem() }
                            .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                    } else {
                        Button(L10n.tr("settings.capture.use")) { model.shortcutMessage = ShortcutActions.useStandard() }
                            .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                    }
                }
            }
            .animation(Theme.spring, value: model.shortcutMessage)
            SettingsGroup(footer: model.recordingShortcutMessage) {
                RecordingShortcutRow(model: model)
            }
            .animation(Theme.spring, value: model.recordingShortcutMessage)
            SettingsGroup {
                VisualChoice(
                    title: L10n.tr("settings.capture.after"),
                    options: AfterCapture.allCases,
                    selection: library.afterCapture,
                    label: \.title,
                    onSelect: { library.afterCapture = $0 },
                    art: { AfterCaptureArt(option: $0) }
                )
                SettingsSeparator()
                VisualChoice(
                    title: L10n.tr("settings.capture.copy"),
                    options: [false, true],
                    selection: library.copiesOriginal,
                    label: { L10n.tr($0 ? "settings.capture.copy.plain" : "settings.capture.copy.framed") },
                    onSelect: { library.copiesOriginal = $0 },
                    art: { plain in
                        if plain {
                            MiniWindow().frame(width: 84, height: 48)
                        } else {
                            FramePreview(frame: FrameSettings(background: library.defaultFrame.background, padding: 40, cornerRadius: 16))
                                .frame(width: 96, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: Radius.xs, style: .continuous))
                        }
                    }
                )
            }
            SettingsGroup {
                SettingsToggleRow(
                    L10n.tr("settings.capture.economy"),
                    detail: library.economySavedBytes > 0
                        ? L10n.tr("settings.capture.economy.saved", Format.bytes(library.economySavedBytes))
                        : L10n.tr("settings.capture.economy.help"),
                    symbol: "arrow.down.right.and.arrow.up.left",
                    isOn: $library.economyMode
                )
            }
            SettingsGroup(title: L10n.tr("settings.capture.background"), footer: L10n.tr("settings.capture.background.help")) {
                VStack(alignment: .leading, spacing: 14) {
                    FramePreview(frame: library.defaultFrame)
                        .frame(height: 150)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    BackgroundPicker(library: library, selectedID: library.defaultFrame.background.id) { style in
                        frame.wrappedValue.background = style
                    }
                    FrameSliders(frame: frame)
                }
                .padding(14)
            }
        }
        .onAppear { health.refreshLocal() }
    }
}

struct LibrarySettingsPane: View {
    @ObservedObject var library: Library

    private var root: URL { LibraryDisk.standard.root }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup {
                SettingsRow(L10n.tr("settings.library.location"), detail: (root.path as NSString).abbreviatingWithTildeInPath, icon: NSWorkspace.shared.icon(for: .folder)) {
                    Button(L10n.tr("settings.library.reveal")) { NSWorkspace.shared.activateFileViewerSelecting([root]) }
                        .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                }
            }
            SettingsGroup(title: L10n.tr("settings.library.organize"), footer: L10n.tr("settings.library.organize.help")) {
                VisualChoice(
                    title: L10n.tr("settings.library.new"),
                    options: [false, true],
                    selection: library.autoOrganize,
                    label: { L10n.tr($0 ? "settings.library.new.app" : "settings.library.new.together") },
                    onSelect: { library.setAutoOrganize($0) },
                    art: { OrganizeArt(byApp: $0) }
                )
                SettingsSeparator()
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.tr("settings.library.rules"))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.primaryText)
                    RulesEditor(library: library)
                }
                .padding(14)
            }
            SettingsGroup(title: L10n.tr("settings.library.cleanup"), footer: L10n.tr("settings.library.cleanup.help")) {
                SettingsRow(L10n.tr("settings.library.cleanup.row"), symbol: "trash") {
                    HStack(spacing: 6) {
                        Button(L10n.tr("settings.library.cleanup.days", 7)) { cleanup(7) }
                        Button(L10n.tr("settings.library.cleanup.days", 30)) { cleanup(30) }
                    }
                    .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                    .fixedSize()
                }
            }
        }
    }

    private func cleanup(_ days: Int) {
        NSApp.sendAction(Selector(("showLibrary")), to: NSApp.delegate, from: nil)
        library.flush()
        DispatchQueue.main.async { library.requestCleanup(olderThanDays: days) }
    }
}

struct AboutSettings: View {
    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 80, height: 80)
                .accessibilityHidden(true)
            Text("Scrunny")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .padding(.top, 10)
            Text(UpdateCenter.versionLabel)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(Theme.secondaryText)
                .textSelection(.enabled)
                .padding(.top, 4)
            Text(L10n.tr("about.tagline"))
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            HStack(spacing: 8) {
                AboutLink(title: L10n.tr("about.code"), symbol: "chevron.left.forwardslash.chevron.right", url: UpdateCenter.repository)
                AboutLink(title: L10n.tr("about.license"), symbol: "doc.text", url: UpdateCenter.license)
                AboutLink(title: L10n.tr("about.support"), symbol: "heart", url: UpdateCenter.sponsor)
            }
            .padding(.top, 18)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 36)
    }
}

struct RecordingShortcutRow: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var license = License.shared

    var body: some View {
        SettingsRow(
            L10n.tr("settings.capture.record_shortcut"),
            detail: L10n.tr(license.isPro ? "settings.capture.record_shortcut.help" : "settings.capture.record_shortcut.pro"),
            symbol: "record.circle"
        ) {
            HStack(spacing: 8) {
                if !license.isPro {
                    Button(L10n.tr("license.plan.pro")) { license.presentUpgrade() }
                        .buttonStyle(PillButtonStyle(prominent: true, height: 24, fontSize: 11))
                }
                HotKeyRecorder(center: .recording, showsKeys: true) { spec in
                    model.recordingShortcutMessage = HotKeyCenter.recording.use(spec) ? nil : L10n.tr("setup.shortcut.error.in_use")
                }
                .disabled(!license.isPro)
                .opacity(license.isPro ? 1 : 0.45)
            }
        }
    }
}
