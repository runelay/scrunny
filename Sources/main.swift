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
        return
    }
    let migration = Migration(pictures: LibraryDisk.pictures)
    let source = migration.root
    let hasLegacy = !Migration.isComplete && mayExist(migration.legacyRoot)
    let hasLibrary = hasLegacy || mayExist(source)
    let legacyAppIsRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Migration.legacyDomain).isEmpty
    if hasLibrary {
        let otherInstance = NSRunningApplication.runningApplications(withBundleIdentifier: SystemChecks.bundleIdentifier)
            .contains { $0.processIdentifier != getpid() && !$0.isTerminated }
        if otherInstance || (legacyAppIsRunning && !Migration.isComplete)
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
    try ProjectsMigration(source: source, destination: destination).run()
    relocateExports?()
    if Migration.isComplete {
        defaults.set(true, forKey: doneKey)
    }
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
