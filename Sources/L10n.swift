import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case automatic
    case portuguese = "pt-BR"
    case english = "en"

    var id: String { rawValue }

    var flag: String? {
        switch self {
        case .automatic: return nil
        case .portuguese: return "🇧🇷"
        case .english: return "🇺🇸"
        }
    }

    var name: String {
        switch self {
        case .automatic: return L10n.tr("language.automatic")
        case .portuguese: return "Português (Brasil)"
        case .english: return "English"
        }
    }

    var label: String {
        flag.map { "\($0) \(name)" } ?? name
    }

    var resolved: AppLanguage {
        guard self == .automatic else { return self }
        return Locale.preferredLanguages.first?.lowercased().hasPrefix("pt") == true ? .portuguese : .english
    }

    static let storageKey = "appLanguage"

    static var stored: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .automatic
    }
}

enum L10n {
    static let didChange = Notification.Name("ScrunnyLanguageDidChange")

    nonisolated(unsafe) private(set) static var language: AppLanguage = initialLanguage
    nonisolated(unsafe) private(set) static var locale = makeLocale(initialLanguage)
    nonisolated(unsafe) private static var bundle = makeBundle(initialLanguage)
    private static let fallback = makeBundle(.english)
    private static let missing = "\u{1}"

    private static var initialLanguage: AppLanguage {
        #if DEMO
        return .portuguese
        #else
        return AppLanguage.stored.resolved
        #endif
    }

    static var isPortuguese: Bool { language == .portuguese }

    static func apply(_ preference: AppLanguage) {
        #if DEMO
        let next = AppLanguage.portuguese
        #else
        let next = preference.resolved
        #endif
        guard next != language else { return }
        language = next
        locale = makeLocale(next)
        bundle = makeBundle(next)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static func tr(_ key: String, _ arguments: CVarArg...) -> String {
        let format = lookup(key)
        return arguments.isEmpty ? format : String(format: format, locale: locale, arguments: arguments)
    }

    private static func lookup(_ key: String) -> String {
        for candidate in [bundle, fallback] {
            if let value = candidate?.localizedString(forKey: key, value: missing, table: nil), value != missing {
                return value
            }
        }
        return key
    }

    private static func makeLocale(_ language: AppLanguage) -> Locale {
        if language == .portuguese { return Locale(identifier: "pt_BR") }
        let current = Locale.current
        return current.identifier.lowercased().hasPrefix("en") ? current : Locale(identifier: "en_US")
    }

    private static func makeBundle(_ language: AppLanguage) -> Bundle? {
        if let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"), let found = Bundle(path: path) {
            return found
        }
        let local = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/\(language.rawValue).lproj")
        return Bundle(path: local.path)
    }
}

struct LocalizedRoot<Content: View>: View {
    @ObservedObject private var preferences = AppPreferences.shared
    let content: Content

    var body: some View {
        content
            .id(L10n.language)
            .environment(\.locale, L10n.locale)
    }
}

extension View {
    func localizedRoot() -> some View {
        LocalizedRoot(content: self)
    }
}
