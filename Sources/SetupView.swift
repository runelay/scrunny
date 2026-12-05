import AppKit
import SwiftUI

struct SetupView: View {
    @ObservedObject var model: SetupModel
    @ObservedObject private var hotKey = HotKeyCenter.shared
    @ObservedObject private var health = SetupHealth.shared
    @ObservedObject private var library = Library.shared

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                stepView
                    .inspectFrame("setup.step")
                    .id(model.step)
                    .transition(.asymmetric(
                        insertion: .offset(x: 28).combined(with: .opacity),
                        removal: .offset(x: -28).combined(with: .opacity)
                    ))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !model.isRepair {
                HStack(spacing: 6) {
                    ForEach(SetupStep.allCases, id: \.rawValue) { step in
                        Capsule()
                            .fill(step.rawValue <= model.step.rawValue ? Theme.silver : Theme.controlActive)
                            .frame(width: step == model.step ? 18 : 6, height: 6)
                    }
                }
                .padding(.bottom, 22)
                .accessibilityLabel(L10n.tr("setup.progress", model.step.rawValue + 1, SetupStep.allCases.count))
            }
        }
        .padding(.horizontal, 44)
        .padding(.top, 36)
        .frame(width: SetupWindow.size.width, height: SetupWindow.size.height)
        .background(Theme.window)
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var stepView: some View {
        switch model.step {
        case .welcome: welcome
        case .screen: screen
        case .shortcut: shortcut
        case .test: test
        case .done: done
        }
    }

    private func page<Content: View>(_ symbol: String, _ title: String, _ detail: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 14) {
            Group {
                if symbol.isEmpty {
                    MarkView(size: 40)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(Theme.silverGradient)
                }
            }
            .frame(height: 46)
            Text(title)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            content().padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 400)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .transition(.opacity)
    }

    private var welcome: some View {
        page("", "Scrunny", L10n.tr("setup.welcome.detail")) {
            VStack(spacing: 18) {
                Button(L10n.tr("setup.welcome.start")) { model.advance(from: .welcome) }
                    .buttonStyle(PillButtonStyle(prominent: true))
                LoginToggle()
            }
        }
        .onAppear {
            if !Inspector.isActive {
                LoginItem.configureOnFirstLaunch()
            }
            health.refreshLocal()
        }
    }

    private var screen: some View {
        page(
            "rectangle.dashed.badge.record",
            L10n.tr("setup.screen.title"),
            L10n.tr("setup.screen.detail")
        ) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Button(L10n.tr("setup.screen.allow")) { model.requestScreenAccess() }
                        .buttonStyle(PillButtonStyle(prominent: true))
                    if model.isRepair || model.requestedScreenAccess {
                        Button(model.isRepair ? L10n.tr("setup.screen.relaunch") : L10n.tr("setup.screen.relaunch_continue")) { model.reopenAndContinue() }
                            .buttonStyle(PillButtonStyle())
                            .transition(.opacity)
                    }
                }
                if model.showsResetHelp {
                    note(L10n.tr("setup.screen.reset_note"))
                    Button(L10n.tr("setup.screen.reset")) { model.resetScreenAccess() }
                        .buttonStyle(PillButtonStyle())
                } else if model.requestedScreenAccess || model.isRepair {
                    Button(L10n.tr("setup.screen.not_working")) {
                        withAnimation(Theme.spring) { model.showsResetHelp = true }
                    }
                    .buttonStyle(ClickableButtonStyle())
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .task { await model.watchScreenAccess() }
    }

    private var shortcut: some View {
        page(
            "command",
            L10n.tr("setup.shortcut.title"),
            health.systemOwnsShortcut
                ? L10n.tr("setup.shortcut.detail_system")
                : L10n.tr("setup.shortcut.detail")
        ) {
            VStack(spacing: 12) {
                Button(L10n.tr("setup.shortcut.use_standard")) { model.takeSystemShortcut() }
                    .buttonStyle(PillButtonStyle(prominent: true))
                HStack(spacing: 8) {
                    note(L10n.tr("setup.shortcut.or_other"))
                    HotKeyRecorder { model.useRecorded($0) }
                }
                if let message = model.shortcutMessage {
                    note(message)
                }
            }
        }
        .task { await model.watchShortcut() }
    }

    @ViewBuilder
    private var test: some View {
        if let capture = model.testCapture {
            VStack(spacing: 14) {
                SetupPreview(capture: capture, frame: library.defaultFrame)
                    .frame(maxWidth: .infinity, maxHeight: 180)
                Text(L10n.tr("setup.test.pick_background"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                ScrollView(showsIndicators: false) {
                    BackgroundPicker(library: library, selectedID: library.defaultFrame.background.id) { style in
                        var frame = library.defaultFrame
                        frame.background = style
                        library.setDefaultFrame(frame)
                        if let url = capture.url {
                            library.applyBackground(style, to: [url])
                        }
                    }
                }
                .frame(height: 176)
                Button(L10n.tr("setup.test.continue")) { model.advance(from: .test) }
                    .buttonStyle(PillButtonStyle(prominent: true))
            }
            .transition(.scale(scale: 0.96).combined(with: .opacity))
        } else {
            page("hand.tap", L10n.tr("setup.test.title", hotKey.spec.label), L10n.tr("setup.test.detail")) {
                VStack(spacing: 12) {
                    if model.testStalled {
                        switch health.failingStep {
                        case .screen:
                            note(L10n.tr("setup.test.missing_screen"))
                            Button(L10n.tr("setup.screen.allow")) { model.go(to: .screen) }.buttonStyle(PillButtonStyle(prominent: true))
                        case .shortcut:
                            note(L10n.tr("setup.test.shortcut_missing", hotKey.spec.label))
                            Button(L10n.tr("setup.test.fix_shortcut")) { model.go(to: .shortcut) }.buttonStyle(PillButtonStyle(prominent: true))
                        default:
                            note(L10n.tr("setup.test.all_good"))
                            HotKeyRecorder { model.useRecorded($0) }
                            if let message = model.shortcutMessage {
                                note(message)
                            }
                        }
                    }
                    Button(L10n.tr("setup.test.skip")) { model.advance(from: .test) }
                        .buttonStyle(ClickableButtonStyle())
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .task { await model.watchTest() }
        }
    }

    private var done: some View {
        page("checkmark.circle", L10n.tr("setup.done.title"), L10n.tr("setup.done.detail")) {
            Button(L10n.tr("setup.done.open_library")) { model.finish() }
                .buttonStyle(PillButtonStyle(prominent: true))
        }
    }
}

struct SetupPreview: View {
    let capture: SetupModel.TestCapture
    let frame: FrameSettings

    var body: some View {
        if let image = rendered {
            Image(decorative: image, scale: 2)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        }
    }

    private var rendered: CGImage? {
        var metadata = capture.metadata
        metadata.frame = frame
        let scene = Scene(image: capture.image, imageSize: capture.imageSize, metadata: metadata)
        let scale = min(1, 900 / max(scene.canvasSize.width, scene.canvasSize.height, 1))
        return Renderer.renderImage(scene, scale: scale)
    }
}

struct SetupHelperView: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.tr("setup.helper.title"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                Text(L10n.tr("setup.helper.detail"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(12)
        .frame(width: 230, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.panel))
    }
}

final class SetupWindow: NSWindow, NSWindowDelegate {
    static let size = NSSize(width: 520, height: 560)

    let model: SetupModel
    var onClosed: (() -> Void)?
    private var helper: NSPanel?
    private var helperTimer: Timer?

    init(model: SetupModel) {
        self.model = model
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = L10n.tr("setup.window.title")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isRestorable = false
        backgroundColor = Theme.nsWindow
        delegate = self
        host(SetupView(model: model))
        contentMinSize = Self.size
        contentMaxSize = Self.size
        setContentSize(Self.size)
        center(size: frameRect(forContentRect: NSRect(origin: .zero, size: Self.size)).size, in: NSWindow.visibleFrameUnderMouse)
        model.onHelperNeeded = { [weak self] needed in
            needed ? self?.showHelper() : self?.hideHelper()
        }
    }

    func present() {
        center(size: frame.size, in: NSWindow.visibleFrameUnderMouse)
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showHelper() {
        if helper == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 230, height: 58),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.level = .floating
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            panel.ignoresMouseEvents = true
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .transient]
            let hosting = NSHostingView(rootView: SetupHelperView())
            panel.contentView = hosting
            panel.setContentSize(hosting.fittingSize)
            helper = panel
        }
        positionHelper()
        helper?.orderFrontRegardless()
        helperTimer?.invalidate()
        helperTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.positionHelper() }
        }
    }

    private func positionHelper() {
        guard let helper else { return }
        let size = helper.frame.size
        guard let settings = SystemChecks.settingsWindowFrame else {
            if let visible = NSScreen.main?.visibleFrame {
                helper.setFrameOrigin(NSPoint(x: visible.maxX - size.width - 20, y: visible.maxY - size.height - 20))
            }
            return
        }
        let screen = NSScreen.screens.first { $0.frame.intersects(settings) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? settings
        var x = settings.maxX + 12
        if x + size.width > visible.maxX {
            x = settings.minX - size.width - 12
        }
        if x < visible.minX {
            x = settings.maxX - size.width - 16
        }
        let y = min(max(settings.maxY - 140, visible.minY + 12), visible.maxY - size.height - 12)
        helper.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func hideHelper() {
        helperTimer?.invalidate()
        helperTimer = nil
        helper?.orderOut(nil)
    }

    func windowWillClose(_ notification: Notification) {
        hideHelper()
        contentView = NSView()
        DispatchQueue.main.async { [weak self] in self?.onClosed?() }
    }
}
