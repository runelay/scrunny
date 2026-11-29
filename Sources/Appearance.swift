import AppKit
import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L10n.tr("appearance.system")
        case .light: return L10n.tr("appearance.light")
        case .dark: return L10n.tr("appearance.dark")
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor
final class AppPreferences: ObservableObject {
    static let shared = AppPreferences()

    private enum Keys {
        static let appearance = "appearanceMode"
        static let dock = "showsInDock"
    }

    @Published var appearance: AppearanceMode {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: Keys.appearance)
            applyAppearance()
        }
    }

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: AppLanguage.storageKey)
            L10n.apply(language)
        }
    }

    @Published var showsInDock: Bool {
        didSet {
            UserDefaults.standard.set(showsInDock, forKey: Keys.dock)
            Presence.shared.update()
        }
    }

    private init() {
        let defaults = UserDefaults.standard
        appearance = AppearanceMode(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        showsInDock = defaults.bool(forKey: Keys.dock)
        language = AppLanguage.stored
    }

    func applyAppearance() {
        NSApp.appearance = appearance.appearance
    }
}

@MainActor
final class Presence {
    static let shared = Presence()

    private var windows: [ObjectIdentifier: NSWindow] = [:]
    private var pending = false

    func track(_ window: NSWindow) {
        windows[ObjectIdentifier(window)] = window
        apply(.regular)
    }

    func untrack(_ window: NSWindow) {
        windows[ObjectIdentifier(window)] = nil
        update()
    }

    func update() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            pending = false
            apply(AppPreferences.shared.showsInDock || !windows.isEmpty ? .regular : .accessory)
        }
    }

    var initialPolicy: NSApplication.ActivationPolicy {
        AppPreferences.shared.showsInDock ? .regular : .accessory
    }

    private func apply(_ policy: NSApplication.ActivationPolicy) {
        guard !Inspector.isActive, NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
    }
}
