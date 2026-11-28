import Foundation
import ServiceManagement

enum LoginItem {
    private static let configuredKey = "loginItemConfigured"

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Scrunny: login item error \(error)")
        }
    }

    static func adoptLegacyChoice() {
        if UserDefaults.standard.bool(forKey: configuredKey) {
            setEnabled(true)
        }
    }

    static func configureOnFirstLaunch() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: configuredKey) else { return }
        setEnabled(true)
        defaults.set(true, forKey: configuredKey)
    }
}
