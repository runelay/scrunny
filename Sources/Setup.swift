import AppKit
import SwiftUI

enum SetupStep: Int, CaseIterable {
    case welcome, screen, shortcut, test, done
}

@MainActor
final class SetupHealth: ObservableObject {
    static let shared = SetupHealth()

    @Published private(set) var screenAccess = true
    @Published private(set) var shortcutReady = true
    @Published private(set) var loginEnabled = false

    var failingStep: SetupStep? {
        if !screenAccess { return .screen }
        if !shortcutReady { return .shortcut }
        return nil
    }

    var systemOwnsShortcut: Bool {
        HotKeyCenter.shared.spec == HotKeyConfig.standard && SymbolicHotKeys.isSystemShortcutEnabled
    }

    func refreshLocal() {
        let ready = HotKeyCenter.shared.isRegistered && !systemOwnsShortcut
        if ready != shortcutReady { shortcutReady = ready }
        let login = LoginItem.isEnabled
        if login != loginEnabled { loginEnabled = login }
    }

    func refresh() async {
        refreshLocal()
        await refreshScreen()
    }

    func refreshScreen() async {
        var granted = SystemChecks.hasScreenAccessInProcess
        if !granted {
            granted = await Task.detached(priority: .userInitiated) { SystemChecks.hasScreenAccessInFreshProcess() }.value
        }
        if granted != screenAccess { screenAccess = granted }
    }

    func setLogin(_ enabled: Bool) {
        LoginItem.setEnabled(enabled)
        refreshLocal()
    }
}

@MainActor
final class SetupModel: ObservableObject {
    private enum Keys {
        static let step = "setupStep"
        static let completed = "setupCompleted"
    }

    struct TestCapture {
        let image: CGImage
        let imageSize: CGSize
        let metadata: CaptureMetadata
        let url: URL?
    }

    static var isCompleted: Bool {
        get { UserDefaults.standard.bool(forKey: Keys.completed) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.completed) }
    }

    static var persistedStep: SetupStep {
        SetupStep(rawValue: UserDefaults.standard.integer(forKey: Keys.step)) ?? .welcome
    }

    @Published private(set) var step: SetupStep
    @Published var requestedScreenAccess = false
    @Published var showsResetHelp = false
    @Published var shortcutMessage: String?
    @Published var testStalled = false
    @Published var testCapture: TestCapture?

    let isRepair: Bool
    var onFinish: (() -> Void)?
    var onHelperNeeded: ((Bool) -> Void)?

    init(step: SetupStep, isRepair: Bool) {
        self.step = step
        self.isRepair = isRepair
    }

    func go(to next: SetupStep) {
        if !isRepair, !Inspector.isActive {
            UserDefaults.standard.set(next.rawValue, forKey: Keys.step)
        }
        onHelperNeeded?(false)
        testStalled = false
        shortcutMessage = nil
        withAnimation(Theme.spring) { step = next }
    }

    func advance(from current: SetupStep) {
        guard step == current else { return }
        if isRepair {
            if let failing = SetupHealth.shared.failingStep, failing != current {
                go(to: failing)
            } else {
                finish()
            }
            return
        }
        go(to: SetupStep(rawValue: current.rawValue + 1) ?? .done)
    }

    func finish() {
        onHelperNeeded?(false)
        if !isRepair {
            SetupModel.isCompleted = true
            UserDefaults.standard.set(SetupStep.welcome.rawValue, forKey: Keys.step)
        }
        onFinish?()
    }

    func requestScreenAccess() {
        withAnimation(Theme.spring) { requestedScreenAccess = true }
        SystemChecks.requestScreenAccess()
        onHelperNeeded?(true)
    }

    func resetScreenAccess() {
        SystemChecks.resetScreenAccess { [weak self] in
            self?.requestScreenAccess()
        }
    }

    func reopenAndContinue() {
        SystemChecks.relaunch()
    }

    func watchScreenAccess() async {
        guard !Inspector.isActive else { return }
        while !Task.isCancelled, step == .screen {
            await SetupHealth.shared.refresh()
            if SetupHealth.shared.screenAccess {
                let needsRelaunch = !SystemChecks.hasScreenAccessInProcess
                advance(from: .screen)
                if needsRelaunch {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    SystemChecks.relaunch()
                }
                return
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    func watchShortcut() async {
        guard !Inspector.isActive else { return }
        while !Task.isCancelled, step == .shortcut {
            SetupHealth.shared.refreshLocal()
            if SetupHealth.shared.shortcutReady {
                try? await Task.sleep(nanoseconds: 500_000_000)
                advance(from: .shortcut)
                return
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    func watchTest() async {
        guard !Inspector.isActive else { return }
        try? await Task.sleep(nanoseconds: 20_000_000_000)
        guard !Task.isCancelled, step == .test, testCapture == nil else { return }
        await SetupHealth.shared.refresh()
        withAnimation(Theme.spring) { testStalled = true }
    }

    func takeSystemShortcut() {
        shortcutMessage = ShortcutActions.useStandard()
    }

    func useRecorded(_ spec: HotKeySpec) {
        shortcutMessage = ShortcutActions.use(spec)
    }

    func receive(_ capture: TestCapture) {
        withAnimation(Theme.spring) {
            testStalled = false
            testCapture = capture
        }
    }
}

@MainActor
enum ShortcutActions {
    static func useStandard() -> String? {
        defer { SetupHealth.shared.refreshLocal() }
        guard SymbolicHotKeys.disableSystemShortcut() else {
            SystemChecks.openKeyboardSettings()
            return "Não consegui mudar sozinho. Em Atalhos de Teclado → Capturas de Tela, desmarque a opção com ⇧⌘4."
        }
        guard HotKeyCenter.shared.use(HotKeyConfig.standard) else {
            return "O macOS recusou o ⌘⇧4. Escolha outro atalho."
        }
        return nil
    }

    static func use(_ spec: HotKeySpec) -> String? {
        defer { SetupHealth.shared.refreshLocal() }
        if spec == HotKeyConfig.standard, SymbolicHotKeys.isSystemShortcutEnabled {
            return "O macOS ainda usa o ⌘⇧4. Escolha outro ou passe ele para o Scrunny."
        }
        return HotKeyCenter.shared.use(spec) ? nil : "Esse atalho já está em uso. Tente outro."
    }

    static func returnStandardToSystem() -> String? {
        defer { SetupHealth.shared.refreshLocal() }
        guard SymbolicHotKeys.restoreSystemShortcut() else {
            SystemChecks.openKeyboardSettings()
            return "Não consegui devolver sozinho. Em Atalhos de Teclado → Capturas de Tela, marque a opção com ⇧⌘4."
        }
        guard HotKeyCenter.shared.spec == HotKeyConfig.standard else { return nil }
        return HotKeyCenter.shared.use(HotKeyConfig.alternative) ? nil : "Escolha outro atalho para o Scrunny."
    }
}
