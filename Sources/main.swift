import AppKit

MCPServer.runIfRequested()
SystemChecks.runCommandLineCheckIfRequested()

MainActor.assumeIsolated {
    Inspector.runIfRequested()
    let legacyAppIsRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Migration.legacyDomain).isEmpty
    if Migration.runIfNeeded(pictures: LibraryDisk.pictures, legacyAppIsRunning: legacyAppIsRunning) {
        LoginItem.adoptLegacyChoice()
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
