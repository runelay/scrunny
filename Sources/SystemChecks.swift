import AppKit

enum SystemChecks {
    static let screenAccessArgument = "--check-screen-access"
    static let bundleIdentifier = "com.andersonbr.scrunny"

    static func runCommandLineCheckIfRequested() {
        guard CommandLine.arguments.contains(screenAccessArgument) else { return }
        print(CGPreflightScreenCaptureAccess() ? "granted" : "denied")
        exit(0)
    }

    static var hasScreenAccessInProcess: Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func hasScreenAccessInFreshProcess() -> Bool {
        guard let executable = Bundle.main.executableURL else { return false }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = [screenAccessArgument]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return false
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "granted"
    }

    static func requestScreenAccess() {
        CGRequestScreenCaptureAccess()
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }

    static func resetScreenAccess(completion: @escaping @MainActor () -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "ScreenCapture", bundleIdentifier]
        process.terminationHandler = { _ in
            DispatchQueue.main.async { completion() }
        }
        do {
            try process.run()
        } catch {
            DispatchQueue.main.async { completion() }
        }
    }

    static var hasAccessibility: Bool {
        AXIsProcessTrusted()
    }

    static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) {
            open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        }
    }

    static func openPrivacySettings(_ pane: String) {
        open("x-apple.systempreferences:com.apple.preference.security?\(pane)")
    }

    static func openKeyboardSettings() {
        open("x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
    }

    private static func open(_ string: String) {
        if let url = URL(string: string) {
            NSWorkspace.shared.open(url)
        }
    }

    static var settingsWindowFrame: NSRect? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first else { return nil }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        for window in list {
            guard
                window[kCGWindowOwnerPID] as? pid_t == app.processIdentifier,
                window[kCGWindowLayer] as? Int == 0,
                let dictionary = window[kCGWindowBounds] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: dictionary),
                bounds.width > 300,
                let primary = NSScreen.screens.first
            else { continue }
            return NSRect(x: bounds.minX, y: primary.frame.maxY - bounds.maxY, width: bounds.width, height: bounds.height)
        }
        return nil
    }

    static func frontmostSource() -> CaptureSource {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return CaptureSource()
        }
        return CaptureSource(appBundleID: app.bundleIdentifier, appName: app.localizedName)
    }

    static func addingWindowUnderMouse(to source: CaptureSource) -> CaptureSource {
        guard let primary = NSScreen.screens.first else { return source }
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x, y: primary.frame.maxY - mouse.y)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        for window in list {
            guard
                window[kCGWindowLayer] as? Int == 0,
                let pid = window[kCGWindowOwnerPID] as? pid_t,
                pid != ProcessInfo.processInfo.processIdentifier,
                let dictionary = window[kCGWindowBounds] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: dictionary),
                bounds.contains(point)
            else { continue }
            var result = source
            let owner = NSRunningApplication(processIdentifier: pid)
            result.windowBundleID = owner?.bundleIdentifier
            result.windowAppName = owner?.localizedName
            result.windowTitle = window[kCGWindowName] as? String
            return result
        }
        return source
    }

    @MainActor
    static func relaunch(at bundle: URL = Bundle.main.bundleURL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.1; done; /usr/bin/open \"$2\"",
            "scrunny-relaunch",
            String(ProcessInfo.processInfo.processIdentifier),
            bundle.path
        ]
        do {
            try process.run()
            NSApp.terminate(nil)
        } catch {
            NSLog("Scrunny: relaunch failed \(error)")
        }
    }
}
