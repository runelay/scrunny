import AppKit
import CryptoKit
import Foundation
import Security

struct LicensePayload: Decodable, Equatable {
    let v: Int
    let id: String
    let email: String
    let product: String
    let issued: String
    let seats: Int
}

enum LicenseError: LocalizedError, Equatable {
    case malformed
    case invalidSignature
    case wrongProduct
    case unsupportedVersion
    case storageFailed

    var errorDescription: String? {
        switch self {
        case .malformed: return L10n.tr("license.error.malformed")
        case .invalidSignature: return L10n.tr("license.error.signature")
        case .wrongProduct: return L10n.tr("license.error.product")
        case .unsupportedVersion: return L10n.tr("license.error.version")
        case .storageFailed: return L10n.tr("license.error.storage")
        }
    }
}

enum LicenseKey {
    static let prefix = "SCRUNNY-"
    static let product = "scrunny-pro"
    static let version = 1
    static let publicKey = "jX+XOfWS+M5Ltk2rDTSfLWUrVBqVVXFmeG//INcIg3M="

    private struct Header: Decodable {
        let v: Int
        let product: String
    }

    static func normalized(_ key: String) -> String {
        key.components(separatedBy: .whitespacesAndNewlines).joined()
    }

    static func verify(_ key: String) throws -> LicensePayload {
        let text = normalized(key)
        guard text.hasPrefix(prefix) else { throw LicenseError.malformed }
        let parts = text.dropFirst(prefix.count).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, let payload = decode(parts[0]), let signature = decode(parts[1]), signature.count == 64 else {
            throw LicenseError.malformed
        }
        guard
            let raw = Data(base64Encoded: publicKey),
            let verifier = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
            verifier.isValidSignature(signature, for: payload)
        else { throw LicenseError.invalidSignature }
        guard let header = try? JSONDecoder().decode(Header.self, from: payload) else { throw LicenseError.malformed }
        guard header.v == version else { throw LicenseError.unsupportedVersion }
        guard header.product == product else { throw LicenseError.wrongProduct }
        guard let license = try? JSONDecoder().decode(LicensePayload.self, from: payload) else { throw LicenseError.malformed }
        return license
    }

    private static func decode<S: StringProtocol>(_ text: S) -> Data? {
        guard !text.isEmpty else { return nil }
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64)
    }
}

enum LicenseStore {
    private static let service = "com.andersonbr.scrunny.license"
    private static let account = "scrunny-pro"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    static func load() -> String? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrLabel as String] = "Scrunny Pro"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func remove() {
        SecItemDelete(query as CFDictionary)
    }
}

enum Currency: String, CaseIterable, Identifiable {
    case brl
    case usd

    static var local: Currency { Locale.current.region?.identifier == "BR" ? .brl : .usd }

    var id: String { rawValue }
    var symbol: String { self == .brl ? "R$" : "US$" }
    var price: String { self == .brl ? "R$ 49,90" : "US$ 12" }
    var checkoutURL: URL { URL(string: "https://pay.runelay.com/scrunny/buy?currency=\(rawValue)")! }
}

@MainActor
final class License: ObservableObject {
    static let shared = License()
    static var price: String { Currency.local.price }
    static let urlScheme = "scrunny"

    @Published private(set) var isPro = false
    @Published private(set) var email: String?

    private var upgradeWindow: UpgradeWindow?

    static var isOverridden: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["SCRUNNY_PRO"] == "1"
        #else
        return false
        #endif
    }

    private init() {
        reload()
    }

    func reload() {
        let payload = LicenseStore.load().flatMap { try? LicenseKey.verify($0) }
        email = payload?.email
        isPro = payload != nil || Self.isOverridden
    }

    func activate(key: String) throws {
        let payload = try LicenseKey.verify(key)
        guard LicenseStore.save(LicenseKey.normalized(key)) else { throw LicenseError.storageFailed }
        email = payload.email
        isPro = true
    }

    func deactivate() {
        LicenseStore.remove()
        email = nil
        isPro = Self.isOverridden
    }

    @discardableResult
    func requirePro() -> Bool {
        if !isPro {
            presentUpgrade()
        }
        return isPro
    }

    func presentUpgrade() {
        let window = upgradeWindow ?? UpgradeWindow { [weak self] in self?.upgradeWindow = nil }
        upgradeWindow = window
        window.present()
    }

    func buy(_ currency: Currency = .local) {
        NSWorkspace.shared.open(currency.checkoutURL)
    }

    func handle(_ url: URL) {
        guard
            url.scheme?.lowercased() == Self.urlScheme,
            url.host?.lowercased() == "activate",
            let key = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "key" })?.value
        else { return }
        presentUpgrade()
        upgradeWindow?.form.submit(key)
    }
}
