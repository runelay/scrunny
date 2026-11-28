import Foundation

enum SymbolicHotKeys {
    static let entryKey = "30"
    private static let domain = "com.apple.symbolichotkeys" as CFString
    private static let preference = "AppleSymbolicHotKeys" as CFString
    private static let backupKey = "systemShortcutBackup"
    private static let backupAbsentKey = "systemShortcutBackupAbsent"

    static func read() -> NSDictionary? {
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let value = CFPreferencesCopyValue(preference, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return value as? NSDictionary
    }

    static func isEnabled(in dictionary: NSDictionary?) -> Bool {
        guard
            let entry = dictionary?[entryKey] as? NSDictionary,
            let enabled = entry["enabled"] as? NSNumber
        else { return true }
        return enabled.boolValue
    }

    static var isSystemShortcutEnabled: Bool {
        isEnabled(in: read())
    }

    static func replacingEnabled(_ enabled: Bool, in dictionary: NSDictionary) -> NSDictionary? {
        let entry: NSMutableDictionary
        if let existing = dictionary[entryKey] {
            guard let existing = existing as? NSDictionary else { return nil }
            entry = NSMutableDictionary(dictionary: existing)
        } else {
            entry = ["value": ["parameters": [52, 21, 1_179_648], "type": "standard"] as NSDictionary]
        }
        entry["enabled"] = NSNumber(value: enabled)
        return replacingEntry(entry, in: dictionary)
    }

    static func replacingEntry(_ entry: NSDictionary?, in dictionary: NSDictionary) -> NSDictionary {
        let updated = NSMutableDictionary(dictionary: dictionary)
        if let entry {
            updated[entryKey] = entry
        } else {
            updated.removeObject(forKey: entryKey)
        }
        return updated
    }

    static func sameOtherEntries(_ a: NSDictionary, _ b: NSDictionary) -> Bool {
        replacingEntry(nil, in: a).isEqual(to: replacingEntry(nil, in: b) as? [AnyHashable: Any] ?? [:])
    }

    static func disableSystemShortcut() -> Bool {
        guard let current = read(), current.count > 0 else { return false }
        guard isEnabled(in: current) else { return true }
        guard let updated = replacingEnabled(false, in: current) else { return false }
        guard saveBackup(of: current) else { return false }
        return write(updated, replacing: current, expectingEnabled: false)
    }

    static func restoreSystemShortcut() -> Bool {
        guard let current = read(), current.count > 0 else { return false }
        let defaults = UserDefaults.standard
        let updated: NSDictionary?
        if defaults.bool(forKey: backupAbsentKey) {
            updated = replacingEntry(nil, in: current)
        } else if
            let data = defaults.data(forKey: backupKey),
            let entry = try? PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary
        {
            updated = replacingEntry(entry, in: current)
        } else {
            updated = replacingEnabled(true, in: current)
        }
        guard let updated, write(updated, replacing: current, expectingEnabled: isEnabled(in: updated)) else { return false }
        defaults.removeObject(forKey: backupKey)
        defaults.removeObject(forKey: backupAbsentKey)
        return true
    }

    private static func saveBackup(of dictionary: NSDictionary) -> Bool {
        let defaults = UserDefaults.standard
        guard let entry = dictionary[entryKey] else {
            defaults.removeObject(forKey: backupKey)
            defaults.set(true, forKey: backupAbsentKey)
            return true
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: entry, format: .binary, options: 0) else { return false }
        defaults.set(data, forKey: backupKey)
        defaults.set(false, forKey: backupAbsentKey)
        return defaults.data(forKey: backupKey) == data
    }

    private static func write(_ updated: NSDictionary, replacing current: NSDictionary, expectingEnabled: Bool) -> Bool {
        guard updated.count > 0, abs(updated.count - current.count) <= 1, sameOtherEntries(updated, current) else { return false }
        CFPreferencesSetValue(preference, updated, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { return false }
        let process = Process()
        process.executableURL = URL(
            fileURLWithPath: "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"
        )
        process.arguments = ["-u"]
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return false
        }
        guard let reread = read() else { return false }
        return process.terminationStatus == 0 && sameOtherEntries(reread, current) && isEnabled(in: reread) == expectingEnabled
    }
}
