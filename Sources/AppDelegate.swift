import AppKit
import Carbon

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem?
    private let capture = ScreenCapture()
    private var editors: [EditorWindow] = []
    private var captureMenuItem: NSMenuItem?
    private var recordMenuItem: NSMenuItem?
    private var recordingTimer: Timer?
    private var updateMenuItem: NSMenuItem?
    private var aboutWindow: AboutWindow?
    private var libraryWindow: LibraryWindow?
    private var hiddenForRecording: [NSWindow] = []
    private var setupWindow: SetupWindow?
    private let library = Library.shared
    private var terminationSignal: DispatchSourceSignal?
    private let quickPreview = QuickPreview()
    private var languageObserver: NSObjectProtocol?
    private var isReady = false
    private var pendingProjects: [URL] = []

    private var launchedAsLoginItem: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let isLoginLaunch = launchedAsLoginItem || AgentServer.launchedByAgent
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        terminationSignal = source
        setupMainMenu()
        setupStatusItem()
        languageObserver = NotificationCenter.default.addObserver(forName: L10n.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.setupMainMenu()
                self?.refreshStatusItem()
            }
        }
        _ = License.shared
        connectLibrary()
        library.start()
        AgentServer.shared.start()
        HotKeyCenter.shared.action = { [weak self] in self?.startCapture(fromHotKey: true) }
        HotKeyCenter.shared.register()
        connectRecorder()
        UpdateCenter.shared.onWillInstall = { [weak self] in
            self?.editors.forEach { $0.persist() }
            self?.library.flush()
        }
        UpdateCenter.shared.start()
        isReady = true
        defer { openProjects([]) }
        guard SetupModel.isCompleted else {
            showSetup(at: SetupModel.persistedStep, isRepair: false)
            return
        }
        Task {
            await SetupHealth.shared.refresh()
            if let failing = SetupHealth.shared.failingStep {
                showSetup(at: failing, isRepair: true)
            } else if !isLoginLaunch && libraryWindow == nil {
                showLibrary()
                CrashReporter.offer()
            }
        }
    }

    private func openProjects(_ urls: [URL]) {
        pendingProjects += urls
        guard isReady, !pendingProjects.isEmpty else { return }
        let projects = pendingProjects
        pendingProjects = []
        showLibrary()
        library.openProjects(projects)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        openProjects(urls.filter { $0.isFileURL && (LibraryDisk.isVideo($0) || ProjectFile.isProject($0)) })
        urls.filter { !$0.isFileURL }.forEach {
            License.shared.handle($0)
            if Cloud.isAvailable {
                Cloud.shared.handle($0)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let setupWindow {
            setupWindow.present()
        } else {
            showLibrary()
        }
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard libraryWindow != nil else { return }
        Task { await SetupHealth.shared.refresh() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AgentServer.shared.stop()
        editors.forEach { $0.persist() }
        RecordingEditorWindow.persistAll()
        library.flush()
    }

    private func connectLibrary() {
        library.onRecord = { [weak self] in self?.recordFromMenu() }
        library.onOpen = { [weak self] items in
            for item in items {
                if item.isVideo {
                    RecordingEditorWindow.show(capture: item.url)
                } else {
                    self?.openEditor(capture: item.url)
                }
            }
        }
        library.onWillRemove = { [weak self] urls in
            let paths = Set(urls.map(\.path))
            RecordingEditorWindow.close(capturesAt: paths)
            self?.editors.filter { paths.contains($0.model.captureURL?.path ?? "") }.forEach { $0.close() }
        }
        library.onRelocated = { [weak self] relocations in
            RecordingEditorWindow.relocate(relocations)
            self?.editors.forEach { editor in
                guard let path = editor.model.captureURL?.path else { return }
                for relocation in relocations {
                    if path == relocation.origin.path {
                        editor.model.captureURL = relocation.destination
                    } else if path.hasPrefix(relocation.origin.path + "/") {
                        let rest = String(path.dropFirst(relocation.origin.path.count + 1))
                        editor.model.captureURL = relocation.destination.appendingPathComponent(rest, isDirectory: true)
                    }
                }
            }
        }
        library.onBackgroundChanged = { [weak self] urls, background in
            let paths = Set(urls.map(\.path))
            self?.editors.filter { paths.contains($0.model.captureURL?.path ?? "") }.forEach { $0.model.background = background }
        }
    }

    @objc private func showLibrary() {
        if libraryWindow == nil {
            libraryWindow = LibraryWindow(library: library) { [weak self] step in
                self?.showSetup(at: step, isRepair: true)
            }
            libraryWindow?.delegate = self
            library.activate()
        }
        if let libraryWindow {
            Presence.shared.track(libraryWindow)
            libraryWindow.present()
        }
    }

    @objc private func showSettings() {
        SettingsWindowController.shared.show(library: library)
    }

    @objc private func showAbout() {
        if aboutWindow == nil {
            let window = AboutWindow()
            window.delegate = self
            aboutWindow = window
        }
        if let aboutWindow {
            Presence.shared.track(aboutWindow)
            aboutWindow.present()
        }
    }

    @objc private func checkForUpdates() {
        showAbout()
        Task { await UpdateCenter.shared.check(manual: true) }
    }

    @objc private func redoSetup() {
        SetupModel.isCompleted = false
        showSetup(at: .welcome, isRepair: false)
    }

    private func showSetup(at step: SetupStep, isRepair: Bool) {
        if let existing = setupWindow {
            existing.onClosed = nil
            existing.close()
            Presence.shared.untrack(existing)
        }
        let model = SetupModel(step: step, isRepair: isRepair)
        let window = SetupWindow(model: model)
        model.onFinish = { [weak self, weak window] in
            window?.close()
            self?.showLibrary()
        }
        window.onClosed = { [weak self, weak window] in
            if self?.setupWindow === window {
                self?.setupWindow = nil
            }
            if let window {
                Presence.shared.untrack(window)
            }
            self?.releaseCachesIfIdle()
        }
        setupWindow = window
        Presence.shared.track(window)
        window.present()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = ScrunnyMark.menuBarImage
            button.toolTip = "Scrunny"
        }
        item.menu = makeStatusMenu()
        statusItem = item
    }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        let updateItem = NSMenuItem(title: "", action: #selector(showAbout), keyEquivalent: "")
        updateItem.target = self
        updateItem.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)
        updateItem.isHidden = true
        menu.addItem(updateItem)
        updateMenuItem = updateItem
        let captureItem = NSMenuItem(title: L10n.tr("menu.capture"), action: #selector(captureFromMenu), keyEquivalent: "")
        captureItem.target = self
        menu.addItem(captureItem)
        captureMenuItem = captureItem
        let recordItem = NSMenuItem(title: L10n.tr("menu.record"), action: #selector(recordFromMenu), keyEquivalent: "")
        recordItem.target = self
        menu.addItem(recordItem)
        recordMenuItem = recordItem
        let libraryItem = NSMenuItem(title: L10n.tr("menu.open_library"), action: #selector(showLibrary), keyEquivalent: "")
        libraryItem.target = self
        menu.addItem(libraryItem)
        let settingsItem = NSMenuItem(title: L10n.tr("menu.settings"), action: #selector(showSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        let aboutItem = NSMenuItem(title: L10n.tr("menu.about"), action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)
        let checkItem = NSMenuItem(title: L10n.tr("menu.check_updates"), action: #selector(checkForUpdates), keyEquivalent: "")
        checkItem.target = self
        menu.addItem(checkItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: L10n.tr("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let save = menu.items.first(where: { $0.action == #selector(EditorWindow.moldSave(_:)) }) else { return }
        save.title = L10n.tr(RecordingEditorWindow.isEditingVideo ? "video.project.save" : "menu.save_to_desktop")
    }

    func menuWillOpen(_ menu: NSMenu) {
        let available = UpdateCenter.shared.available
        updateMenuItem?.title = available.map { L10n.tr("menu.update_to", $0.version) } ?? ""
        updateMenuItem?.isHidden = available == nil
        captureMenuItem?.title = L10n.tr("menu.capture_with_shortcut", HotKeyCenter.shared.spec.label)
        recordMenuItem?.title = HotKeyCenter.recording.isRegistered
            ? L10n.tr("menu.record_with_shortcut", HotKeyCenter.recording.spec.label)
            : L10n.tr("menu.record")
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Scrunny")
        let aboutItem = NSMenuItem(title: L10n.tr("menu.about"), action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        let checkItem = NSMenuItem(title: L10n.tr("menu.check_updates"), action: #selector(checkForUpdates), keyEquivalent: "")
        checkItem.target = self
        appMenu.addItem(checkItem)
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(title: L10n.tr("menu.settings"), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        let redoItem = NSMenuItem(title: L10n.tr("menu.redo_setup"), action: #selector(redoSetup), keyEquivalent: "")
        redoItem.target = self
        appMenu.addItem(redoItem)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: L10n.tr("menu.hide"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(NSMenuItem(title: L10n.tr("menu.quit_app"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: L10n.tr("menu.file"))
        let libraryItem = NSMenuItem(title: L10n.tr("menu.open_library"), action: #selector(showLibrary), keyEquivalent: "0")
        libraryItem.target = self
        fileMenu.delegate = self
        fileMenu.addItem(libraryItem)
        let fileRecordItem = NSMenuItem(title: L10n.tr("menu.record"), action: #selector(recordFromMenu), keyEquivalent: "")
        fileRecordItem.target = self
        fileMenu.addItem(fileRecordItem)
        fileMenu.addItem(NSMenuItem(title: L10n.tr("menu.save_to_desktop"), action: #selector(EditorWindow.moldSave(_:)), keyEquivalent: "s"))
        fileMenu.addItem(NSMenuItem(title: L10n.tr("menu.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: L10n.tr("menu.edit"))
        editMenu.addItem(NSMenuItem(title: L10n.tr("menu.undo"), action: #selector(EditorWindow.moldUndo(_:)), keyEquivalent: "z"))
        let redo = NSMenuItem(title: L10n.tr("menu.redo"), action: #selector(EditorWindow.moldRedo(_:)), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: L10n.tr("menu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: L10n.tr("menu.copy"), action: #selector(EditorWindow.moldCopy(_:)), keyEquivalent: "c"))
        let copyForAgent = NSMenuItem(title: L10n.tr("editor.copy_agent"), action: #selector(EditorWindow.moldCopyForAgent(_:)), keyEquivalent: "c")
        copyForAgent.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(copyForAgent)
        editMenu.addItem(NSMenuItem(title: L10n.tr("menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: L10n.tr("menu.select_all"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenu.addItem(NSMenuItem(title: L10n.tr("menu.find"), action: #selector(LibraryWindow.moldFind(_:)), keyEquivalent: "k"))
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func captureFromMenu() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.startCapture(fromHotKey: false)
        }
    }

    private func ensureScreenAccess() async -> Bool {
        await SetupHealth.shared.refreshScreen()
        guard SetupHealth.shared.screenAccess else {
            if let setupWindow, !setupWindow.model.isRepair {
                setupWindow.model.go(to: .screen)
                setupWindow.present()
            } else {
                showSetup(at: .screen, isRepair: true)
            }
            return false
        }
        return true
    }

    private func startCapture(fromHotKey: Bool) {
        if RecordingController.shared.phase != .idle { return }
        quickPreview.dismiss(animated: false)
        let frontmost = SystemChecks.frontmostSource()
        Task { [self] in
            guard await ensureScreenAccess() else { return }
            let hidden = [libraryWindow, setupWindow].compactMap { $0 }.filter { $0.isVisible }
            guard !capture.isRunning else { return }
            setHidden(true, windows: hidden)
            if !hidden.isEmpty {
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
            capture.start { [weak self] url in
                guard let self else { return }
                let source = url == nil ? frontmost : SystemChecks.addingWindowUnderMouse(to: frontmost)
                setHidden(false, windows: hidden)
                if let url {
                    receiveCapture(url, source: source, fromHotKey: fromHotKey)
                }
            }
        }
    }

    @objc private func recordFromMenu() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.toggleRecording()
        }
    }

    private func toggleRecording() {
        let controller = RecordingController.shared
        guard controller.phase == .idle else {
            controller.toggle()
            return
        }
        guard License.shared.isPro else {
            License.shared.presentUpgrade()
            return
        }
        guard !capture.isRunning else { return }
        quickPreview.dismiss(animated: false)
        Task { [self] in
            guard await ensureScreenAccess() else { return }
            hiddenForRecording = NSApp.windows.filter { $0.isVisible && $0.level == .normal && !($0 is NSPanel) }
            setHidden(true, windows: hiddenForRecording)
            controller.toggle()
        }
    }

    private func connectRecorder() {
        let controller = RecordingController.shared
        HotKeyCenter.recording.action = { [weak self] in self?.toggleRecording() }
        HotKeyCenter.recording.register()
        controller.onPhaseChange = { [weak self] phase in
            self?.refreshStatusItem()
            if phase == .idle, let self {
                setHidden(false, windows: hiddenForRecording)
                hiddenForRecording = []
            }
            if phase == .stopping {
                self?.quickPreview.showPendingRecording(on: NSWindow.visibleFrameUnderMouse)
            }
        }
        controller.onStored = { [weak self] url in
            guard let self else { return }
            quickPreview.showRecording(url, defaultFrame: library.defaultFrame, on: NSWindow.visibleFrameUnderMouse)
        }
        controller.library = library
        controller.onLibrary = { [weak self] in
            self?.library.filter = .videos
            self?.showLibrary()
        }
        controller.onFailure = { [weak self] message in
            self?.quickPreview.cancelPendingRecording()
            NSSound.beep()
            self?.library.showToast(message)
        }
    }

    @objc private func stopRecordingFromStatus() {
        RecordingController.shared.toggle()
    }

    private var recordingStartedAt: Date? {
        guard RecordingController.shared.isRecording else { return nil }
        return RecordingController.shared.startedAt ?? Date()
    }

    private func refreshStatusItem() {
        guard let statusItem, let button = statusItem.button else { return }
        guard recordingStartedAt != nil else {
            recordingTimer?.invalidate()
            recordingTimer = nil
            statusItem.length = NSStatusItem.squareLength
            button.image = ScrunnyMark.menuBarImage
            button.title = ""
            button.imagePosition = .imageOnly
            button.action = nil
            button.target = nil
            button.toolTip = "Scrunny"
            statusItem.menu = makeStatusMenu()
            return
        }
        statusItem.menu = nil
        statusItem.length = NSStatusItem.variableLength
        button.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: L10n.tr("menu.stop_recording"))
        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(stopRecordingFromStatus)
        button.toolTip = L10n.tr("menu.stop_recording")
        let update = { [weak button] in
            button?.attributedTitle = NSAttributedString(
                string: " " + Format.duration(RecordingController.shared.elapsed),
                attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)]
            )
        }
        update()
        guard recordingTimer == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { update() }
        }
        RunLoop.main.add(timer, forMode: .common)
        recordingTimer = timer
    }

    private func setHidden(_ hidden: Bool, windows: [NSWindow]) {
        for window in windows {
            window.alphaValue = hidden ? 0 : 1
            window.ignoresMouseEvents = hidden
        }
    }

    private func receiveCapture(_ temporary: URL, source origin: CaptureSource, fromHotKey: Bool) {
        guard let info = ImageLoading.info(temporary), min(info.size.width, info.size.height) >= 4 else {
            try? FileManager.default.removeItem(at: temporary)
            return
        }
        let visible = NSWindow.visibleFrameUnderMouse
        library.store(temporary: temporary, pixelScale: info.dpiScale ?? screenScale, source: origin) { [weak self] url, metadata in
            guard let self else { return }
            let source = url.map(LibraryDisk.original) ?? temporary
            if fromHotKey, let model = setupWindow?.model, model.step == .test,
               let preview = ImageLoading.downsampled(source, maxPixel: 900) {
                model.receive(SetupModel.TestCapture(image: preview, imageSize: info.size, metadata: metadata, url: url))
                setupWindow?.present()
                return
            }
            guard let url, library.afterCapture == .preview else {
                let editor = presentEditor(source: source, metadata: metadata, capture: url)
                if url == nil {
                    editor?.model.showToast(L10n.tr("menu.toast.store_failed"))
                }
                return
            }
            copyAndPreview(capture: url, on: visible)
        }
    }

    private func copyAndPreview(capture url: URL, on visible: NSRect) {
        let disk = LibraryDisk.standard
        let frame = library.defaultFrame
        let copiesOriginal = library.copiesOriginal
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var framed: Data?
            var thumbnail: CGImage?
            DispatchQueue.concurrentPerform(iterations: 2) { step in
                autoreleasepool {
                    if step == 0 {
                        framed = disk.scene(for: url, defaultFrame: frame).flatMap(Renderer.renderPNG)
                    } else {
                        thumbnail = disk.freshThumbnail(for: url) ?? disk.renderThumbnail(for: url, defaultFrame: frame)
                    }
                }
            }
            guard let framed, let thumbnail else { return }
            let copied = copiesOriginal ? (disk.originalPNG(in: url) ?? framed) : framed
            DispatchQueue.main.async {
                guard let self else { return }
                let isCopied = Exporter.copyImage(copied)
                let name = url.deletingPathExtension().lastPathComponent
                let model = QuickPreviewModel(thumbnail: thumbnail, framed: framed, name: name, capture: url)
                model.status = isCopied ? L10n.tr("menu.preview.copied") : L10n.tr("menu.preview.copy_failed")
                model.onEdit = { [weak self] in
                    self?.quickPreview.dismiss(animated: true)
                    self?.openEditor(capture: url)
                }
                guard !self.capture.isRunning else { return }
                self.quickPreview.show(model, on: visible)
            }
        }
    }

    private func openEditor(capture url: URL) {
        if let existing = editors.first(where: { $0.model.captureURL?.path == url.path }) {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let metadata = LibraryDisk.standard.metadataOrDefault(at: url, defaultFrame: library.defaultFrame)
        if presentEditor(source: LibraryDisk.original(in: url), metadata: metadata, capture: url) == nil {
            library.showToast(L10n.tr("menu.toast.open_failed"))
        }
    }

    @discardableResult
    private func presentEditor(source: URL, metadata: CaptureMetadata, capture: URL?) -> EditorWindow? {
        guard let model = EditorModel(source: source, metadata: metadata, captureURL: capture) else { return nil }
        let window = EditorWindow(model: model)
        window.delegate = self
        editors.append(window)
        Presence.shared.track(window)
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            window.previousApp = front
        }
        window.present()
        return window
    }

    private func releaseCachesIfIdle() {
        if editors.isEmpty, libraryWindow == nil, setupWindow == nil {
            BackgroundImages.clearCache()
        }
    }

    private var screenScale: CGFloat {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        return screen?.backingScaleFactor ?? 2
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if let editor = window as? EditorWindow {
            editor.persist()
            if let temporary = editor.model.temporaryURL {
                try? FileManager.default.removeItem(at: temporary)
            }
            if NSApp.isActive, let previous = editor.previousApp, !previous.isTerminated {
                if #available(macOS 14.0, *) {
                    NSApp.yieldActivation(to: previous)
                }
                previous.activate()
            }
        }
        if window === libraryWindow {
            library.deactivate()
            libraryWindow = nil
        }
        if window === aboutWindow {
            aboutWindow = nil
        }
        Presence.shared.untrack(window)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            window.contentView = NSView()
            editors.removeAll { $0 === window }
            releaseCachesIfIdle()
        }
    }
}
