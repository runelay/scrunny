import AppKit

MCPServer.runIfRequested()
SystemChecks.runCommandLineCheckIfRequested()

@MainActor
private func stopLaunch(_ detail: String) -> Never {
    let application = NSApplication.shared
    application.setActivationPolicy(.regular)
    application.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = L10n.tr("library.projects.unavailable")
    alert.informativeText = detail
    alert.addButton(withTitle: L10n.tr("common.close"))
    alert.runModal()
    exit(EXIT_FAILURE)
}

@MainActor
private func otherInstanceIsRunning() -> Bool {
    NSRunningApplication.runningApplications(withBundleIdentifier: SystemChecks.bundleIdentifier)
        .contains { $0.processIdentifier != getpid() && !$0.isTerminated }
}

private let layoutKey = "organizedScrunnyProjects"

@MainActor
private func organizeLibrary(at root: URL) throws {
    let defaults = UserDefaults.standard
    let custom = defaults.string(forKey: Exporter.recordingsFolderKey)
        .flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
    let migration = ProjectsMigration(
        source: nil, destination: root, exports: Exporter.defaultRecordingsFolder, customExports: custom
    )
    if defaults.bool(forKey: layoutKey) {
        try migration.prepareRoots()
        return
    }
    if otherInstanceIsRunning() || AgentSocket.isServing(in: .standard) {
        guard try migration.isOrganized() else { stopLaunch(L10n.tr("library.projects.busy")) }
        try migration.prepareRoots()
        return
    }
    let relocateExports = Exporter.recordingsFolderRelocation(from: root, to: root)
    let isComplete = try migration.organize()
    relocateExports?()
    if isComplete {
        defaults.set(true, forKey: layoutKey)
    }
}

@MainActor
private func prepareLibrary() throws {
    func mayExist(_ url: URL) -> Bool {
        var status = stat()
        return lstat(url.path, &status) == 0 || errno != ENOENT
    }

    let destination = LibraryDisk.projectsRoot
    let doneKey = "migratedToScrunnyProjects"
    let defaults = UserDefaults.standard
    if defaults.bool(forKey: doneKey) {
        try ProjectsMigration(source: nil, destination: destination).run()
        try organizeLibrary(at: destination)
        return
    }
    let migration = Migration(pictures: LibraryDisk.pictures)
    let source = migration.root
    let hasLegacy = !Migration.isComplete && mayExist(migration.legacyRoot)
    let hasLibrary = hasLegacy || mayExist(source)
    let legacyAppIsRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Migration.legacyDomain).isEmpty
    if hasLibrary {
        if otherInstanceIsRunning() || (legacyAppIsRunning && !Migration.isComplete)
            || AgentSocket.isServing(in: LibraryDisk(root: source)) || AgentSocket.isServing(in: .standard) {
            stopLaunch(L10n.tr("library.projects.busy"))
        }
    }
    if Migration.runIfNeeded(pictures: migration.pictures, legacyAppIsRunning: legacyAppIsRunning) {
        LoginItem.adoptLegacyChoice()
    }
    if hasLibrary && !Migration.isComplete {
        stopLaunch(L10n.tr("library.projects.check_access"))
    }
    let relocateExports = hasLibrary ? Exporter.recordingsFolderRelocation(from: source, to: destination) : nil
    if hasLibrary {
        defaults.removeObject(forKey: layoutKey)
    }
    try ProjectsMigration(source: source, destination: destination).run()
    relocateExports?()
    if Migration.isComplete {
        defaults.set(true, forKey: doneKey)
    }
    try organizeLibrary(at: destination)
}

MainActor.assumeIsolated {
    Inspector.runIfRequested()
    do {
        try prepareLibrary()
    } catch {
        let path = (error as NSError).userInfo[NSFilePathErrorKey] as? String
        let detail = [path, error.localizedDescription].compactMap { $0 }.joined(separator: "\n")
        stopLaunch(L10n.tr("library.projects.check_access") + "\n\n" + detail)
    }
    UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 300])
    let application = NSApplication.shared
    let appDelegate = AppDelegate()
    application.delegate = appDelegate
    application.setActivationPolicy(Presence.shared.initialPolicy)
    AppPreferences.shared.applyAppearance()
    withExtendedLifetime(appDelegate) {
        application.run()
    }
}
