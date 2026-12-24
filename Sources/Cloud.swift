import AppKit
import CryptoKit
import Foundation
import Security

enum CloudJSON {
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self), let date = AgentTools.parseDate(text) {
                return date
            }
            if let number = try? container.decode(Double.self), number.isFinite {
                return Date(timeIntervalSince1970: number > 100_000_000_000 ? number / 1000 : number)
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unreadable date")
        }
        return decoder
    }

    static func body(_ object: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: object)
    }

    static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    static func int64<Key: CodingKey>(_ container: KeyedDecodingContainer<Key>, _ key: Key) -> Int64? {
        if let value = try? container.decode(Int64.self, forKey: key) { return value }
        if let value = try? container.decode(Double.self, forKey: key), value.isFinite { return Int64(value) }
        if let value = try? container.decode(String.self, forKey: key) { return Int64(value) }
        return nil
    }

    static func string<Key: CodingKey>(_ container: KeyedDecodingContainer<Key>, _ key: Key) -> String? {
        if let value = try? container.decode(String.self, forKey: key) { return value }
        if let value = try? container.decode(Int64.self, forKey: key) { return String(value) }
        return nil
    }

    static func errorFields(_ data: Data) -> (code: String?, message: String?) {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return (nil, nil) }
        return (object["error"] as? String, object["message"] as? String)
    }
}

struct CloudPlan: Decodable, Equatable {
    var id: String
    var name: String
    var quotaBytes: Int64?
    var status: String
    var renewsAt: Date?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(String.self, forKey: .id)) ?? "basic"
        name = (try? container.decode(String.self, forKey: .name)) ?? id.capitalized
        quotaBytes = CloudJSON.int64(container, .quotaBytes)
        status = (try? container.decode(String.self, forKey: .status)) ?? "active"
        renewsAt = try? container.decode(Date.self, forKey: .renewsAt)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, quotaBytes, status, renewsAt
    }

    var isActive: Bool { status == "active" }

    var statusTitle: String {
        switch status {
        case "active": return L10n.tr("cloud.status.active")
        case "past_due": return L10n.tr("cloud.status.past_due")
        case "cancelled": return L10n.tr("cloud.status.cancelled")
        default: return status
        }
    }
}

struct CloudAccount: Decodable, Equatable {
    var email: String
    var plan: CloudPlan?
    var usedBytes: Int64

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        email = (try? container.decode(String.self, forKey: .email)) ?? ""
        plan = try? container.decode(CloudPlan.self, forKey: .plan)
        usedBytes = max(0, CloudJSON.int64(container, .usedBytes) ?? 0)
    }

    private enum CodingKeys: String, CodingKey {
        case email, plan, usedBytes
    }
}

struct CloudItem: Decodable, Equatable {
    var id: String
    var filename: String
    var kind: String
    var contentType: String
    var size: Int64
    var createdAt: Date?
    var shareUrl: String
    var views: Int
    var expiresAt: Date?
    var hasPassword: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = CloudJSON.string(container, .id) else { throw CloudError.badResponse }
        self.id = id
        filename = (try? container.decode(String.self, forKey: .filename)) ?? ""
        kind = (try? container.decode(String.self, forKey: .kind)) ?? ""
        contentType = (try? container.decode(String.self, forKey: .contentType)) ?? ""
        size = CloudJSON.int64(container, .size) ?? 0
        createdAt = try? container.decode(Date.self, forKey: .createdAt)
        shareUrl = (try? container.decode(String.self, forKey: .shareUrl)) ?? ""
        views = Int(CloudJSON.int64(container, .views) ?? 0)
        expiresAt = try? container.decode(Date.self, forKey: .expiresAt)
        hasPassword = (try? container.decode(Bool.self, forKey: .hasPassword)) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case id, filename, kind, contentType, size, createdAt, shareUrl, views, expiresAt, hasPassword
    }
}

struct CloudLink: Codable, Equatable {
    var id: String
    var shareUrl: String
    var uploadedAt: Date
    var revision: String
    var expiresAt: Date?
    var hasPassword = false

    init(id: String, shareUrl: String, uploadedAt: Date, revision: String, expiresAt: Date?, hasPassword: Bool) {
        self.id = id
        self.shareUrl = shareUrl
        self.uploadedAt = uploadedAt
        self.revision = revision
        self.expiresAt = expiresAt
        self.hasPassword = hasPassword
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        shareUrl = try container.decode(String.self, forKey: .shareUrl)
        uploadedAt = (try? container.decode(Date.self, forKey: .uploadedAt)) ?? Date(timeIntervalSince1970: 0)
        revision = (try? container.decode(String.self, forKey: .revision)) ?? ""
        expiresAt = try? container.decode(Date.self, forKey: .expiresAt)
        hasPassword = (try? container.decode(Bool.self, forKey: .hasPassword)) ?? false
    }

    var url: URL? { URL(string: shareUrl) }
}

struct CloudOffer: Identifiable {
    let id: String
    let brl: String
    let usd: String
    let quotaBytes: Int64?

    var name: String { L10n.tr("cloud.plan.\(id)") }
    var price: String { L10n.isPortuguese ? brl : usd }

    var size: String { quotaBytes.map(Format.bytes) ?? L10n.tr("cloud.plan.unlimited") }
    var videoHours: Int { Int(Double(quotaBytes ?? 0) / Self.bytesPerVideoHour) }

    private static let bytesPerVideoHour = 6_600_000_000.0

    var storage: String {
        quotaBytes.map { L10n.tr("cloud.plan.storage", Format.bytes($0)) } ?? L10n.tr("cloud.plan.unlimited_storage")
    }

    static let all = [
        CloudOffer(id: "basic", brl: "R$ 19,90", usd: "US$ 3.99", quotaBytes: 50_000_000_000),
        CloudOffer(id: "plus", brl: "R$ 49,90", usd: "US$ 9.99", quotaBytes: 200_000_000_000),
        CloudOffer(id: "studio", brl: "R$ 99,90", usd: "US$ 19.99", quotaBytes: 500_000_000_000)
    ]
}

enum CloudExpiry: String, CaseIterable, Identifiable {
    case never, day, week, month

    var id: String { rawValue }

    var title: String { L10n.tr("cloud.expiry.\(rawValue)") }

    var days: Int? {
        switch self {
        case .never: return nil
        case .day: return 1
        case .week: return 7
        case .month: return 30
        }
    }

    func date(from now: Date = Date()) -> Date? {
        days.map { now.addingTimeInterval(Double($0) * 86400) }
    }

    static func closest(to date: Date?) -> CloudExpiry {
        guard let date else { return .never }
        let days = date.timeIntervalSinceNow / 86400
        return [CloudExpiry.day, .week, .month].min { abs(Double($0.days ?? 0) - days) < abs(Double($1.days ?? 0) - days) } ?? .never
    }
}

enum CloudBadge: Equatable {
    case uploaded
    case uploading(Int)
}

enum CloudError: LocalizedError, Equatable {
    case notConnected
    case subscriptionRequired
    case quotaExceeded
    case tooLarge
    case unauthorized
    case unreadableFile
    case badResponse
    case incompleteLink
    case storageFailed
    case server(Int, String?)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return L10n.tr("cloud.error.not_connected")
        case .subscriptionRequired: return L10n.tr("cloud.error.subscription")
        case .quotaExceeded: return L10n.tr("cloud.error.quota")
        case .tooLarge: return L10n.tr("cloud.error.too_large")
        case .unauthorized: return L10n.tr("cloud.error.signed_out")
        case .unreadableFile: return L10n.tr("cloud.error.file")
        case .badResponse: return L10n.tr("cloud.error.response")
        case .incompleteLink: return L10n.tr("cloud.error.connect")
        case .storageFailed: return L10n.tr("cloud.error.storage")
        case .server(let status, let message):
            return message.map { L10n.tr("cloud.error.server_message", $0) } ?? L10n.tr("cloud.error.server", status)
        case .network(let message): return L10n.tr("cloud.error.network", message)
        }
    }

    var needsPlan: Bool { self == .subscriptionRequired || self == .quotaExceeded }

    var needsPaywall: Bool { self == .notConnected || self == .subscriptionRequired }

    var needsSettings: Bool { needsPlan || self == .notConnected || self == .unauthorized }

    var isRetryable: Bool {
        switch self {
        case .network, .badResponse: return true
        case .server(let status, _): return status >= 500 || status == 408 || status == 429
        default: return false
        }
    }
}

enum CloudTokenStore {
    private static let service = "com.andersonbr.scrunny.cloud"
    private static let account = "device-token"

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

    static func save(_ token: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrLabel as String] = "Scrunny Cloud"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func remove() {
        SecItemDelete(query as CFDictionary)
    }
}

struct CloudPayload: Sendable {
    let file: URL
    let filename: String
    let contentType: String
    let kind: String
    let size: Int64
    let revision: String
    let isTemporary: Bool

    private struct ImageSignature: Encodable {
        let frame: FrameSettings
        let annotations: [Annotation]
        let composition: Composition?
        let size: Int64
        let modified: Double
    }

    private static func attributes(_ file: URL) throws -> (size: Int64, modified: Double) {
        guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]), let size = values.fileSize else {
            throw CloudError.unreadableFile
        }
        return (Int64(size), values.contentModificationDate?.timeIntervalSince1970 ?? 0)
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func source(for capture: URL, file: URL?) -> URL? {
        if let file { return file }
        return LibraryDisk.isVideo(capture) ? LibraryDisk.shareableVideo(in: capture) : nil
    }

    static func revision(of capture: URL, file: URL?, defaultFrame: FrameSettings) throws -> String {
        if let source = source(for: capture, file: file) {
            let info = try attributes(source)
            return hash(Data("\(source.lastPathComponent)|\(info.size)|\(info.modified)".utf8))
        }
        let disk = LibraryDisk.standard
        let metadata = disk.metadataOrDefault(at: capture, defaultFrame: defaultFrame)
        let info = try attributes(LibraryDisk.original(in: capture))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let signature = ImageSignature(
            frame: metadata.frame, annotations: metadata.annotations, composition: metadata.composition, size: info.size, modified: info.modified
        )
        guard let data = try? encoder.encode(signature) else { throw CloudError.unreadableFile }
        return hash(data)
    }

    static func make(capture: URL, file: URL?, defaultFrame: FrameSettings, revision: String) throws -> CloudPayload {
        let name = capture.deletingPathExtension().lastPathComponent
        if let source = source(for: capture, file: file) {
            let ext = source.pathExtension.lowercased()
            let type = contentType(ext)
            let copy = snapshot(source)
            return CloudPayload(
                file: copy ?? source,
                filename: "\(name).\(ext)",
                contentType: type,
                kind: type.hasPrefix("video/") ? "video" : "image",
                size: try attributes(copy ?? source).size,
                revision: revision,
                isTemporary: copy != nil
            )
        }
        let rendered: Data? = autoreleasepool {
            LibraryDisk.standard.scene(for: capture, defaultFrame: defaultFrame).flatMap { Renderer.renderPNG($0) }
        }
        guard let rendered else { throw CloudError.unreadableFile }
        let target = temporary("png")
        do {
            try rendered.write(to: target, options: .atomic)
        } catch {
            throw CloudError.unreadableFile
        }
        return CloudPayload(
            file: target,
            filename: "\(name).png",
            contentType: "image/png",
            kind: "image",
            size: Int64(rendered.count),
            revision: revision,
            isTemporary: true
        )
    }

    private static func temporary(_ ext: String) -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ScrunnyCloud", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("\(UUID().uuidString).\(ext)")
    }

    private static func snapshot(_ source: URL) -> URL? {
        let files = FileManager.default
        let target = temporary(source.pathExtension.lowercased())
        if (try? files.linkItem(at: source, to: target)) != nil || (try? files.copyItem(at: source, to: target)) != nil {
            return target
        }
        return nil
    }

    private static func contentType(_ ext: String) -> String {
        switch ext {
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "jpg", "jpeg": return "image/jpeg"
        case "mov": return "video/quicktime"
        default: return "video/mp4"
        }
    }
}

struct CloudUploadSession: Decodable, Sendable {
    let id: String
    let partSize: Int64
    let partCount: Int
    let shareUrl: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = CloudJSON.string(container, .id) else { throw CloudError.badResponse }
        self.id = id
        partSize = CloudJSON.int64(container, .partSize) ?? 0
        partCount = Int(CloudJSON.int64(container, .partCount) ?? 0)
        shareUrl = try? container.decode(String.self, forKey: .shareUrl)
    }

    private enum CodingKeys: String, CodingKey {
        case id, partSize, partCount, shareUrl
    }
}

struct CloudPart: Sendable {
    let n: Int
    let etag: String
}

final class CloudTally: @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [Int: Int64] = [:]
    private let total: Int64

    init(total: Int64) {
        self.total = max(1, total)
    }

    func set(_ part: Int, _ bytes: Int64) {
        lock.lock()
        sent[part] = bytes
        lock.unlock()
    }

    var percent: Int {
        lock.lock()
        defer { lock.unlock() }
        return Int((Double(sent.values.reduce(0, +)) / Double(total) * 100).rounded(.down))
    }
}

private final class CloudPartDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onSent: @Sendable (Int64) -> Void

    init(onSent: @escaping @Sendable (Int64) -> Void) {
        self.onSent = onSent
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        onSent(totalBytesSent)
    }
}

struct CloudAPI: Sendable {
    static let baseURL = URL(string: "https://scrunny.runelay.com")!
    static let concurrency = 3
    static let attempts = 3

    let token: String

    private func request(_ method: String, _ path: String, query: [URLQueryItem] = []) -> URLRequest {
        var components = URLComponents(url: Self.baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        if !query.isEmpty {
            components?.queryItems = query
        }
        var request = URLRequest(url: components?.url ?? Self.baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 60
        return request
    }

    private func transport(_ work: () async throws -> (Data, URLResponse)) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await work()
            guard let http = response as? HTTPURLResponse else { throw CloudError.badResponse }
            try check(data, http)
            return (data, http)
        } catch let error as URLError {
            if error.code == .cancelled || Task.isCancelled { throw CancellationError() }
            throw CloudError.network(error.localizedDescription)
        }
    }

    private func check(_ data: Data, _ response: HTTPURLResponse) throws {
        switch response.statusCode {
        case 200..<300: return
        case 401: throw CloudError.unauthorized
        case 402: throw CloudJSON.errorFields(data).code == "quota_exceeded" ? CloudError.quotaExceeded : CloudError.subscriptionRequired
        case 413: throw CloudError.tooLarge
        default:
            let fields = CloudJSON.errorFields(data)
            throw CloudError.server(response.statusCode, fields.message ?? fields.code)
        }
    }

    @discardableResult
    func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil) async throws -> Data {
        var request = request(method, path, query: query)
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try await transport { try await URLSession.shared.data(for: request) }.0
    }

    func decode<Value: Decodable>(_ type: Value.Type, _ data: Data) throws -> Value {
        do {
            return try CloudJSON.decoder.decode(Value.self, from: data)
        } catch {
            throw CloudError.badResponse
        }
    }

    func me() async throws -> CloudAccount {
        try decode(CloudAccount.self, try await send("GET", "api/me"))
    }

    func update(_ id: String, fields: Data?) async throws -> CloudItem {
        try decode(CloudItem.self, try await send("PATCH", "api/items/\(id)", body: fields))
    }

    func delete(_ id: String) async throws {
        do {
            try await send("DELETE", "api/items/\(id)")
        } catch CloudError.server(404, _) {
            return
        }
    }

    func upload(_ payload: CloudPayload, tally: CloudTally) async throws -> CloudItem {
        let body = CloudJSON.body([
            "filename": payload.filename,
            "contentType": payload.contentType,
            "size": payload.size,
            "kind": payload.kind
        ])
        let session = try decode(CloudUploadSession.self, try await send("POST", "api/uploads", body: body))
        do {
            let parts = try await uploadParts(session, payload: payload, tally: tally)
            let done = try await send("POST", "api/uploads/\(session.id)/complete", body: CloudJSON.body([
                "parts": parts.map { ["n": $0.n, "etag": $0.etag] as [String: Any] }
            ]))
            var item = try decode(CloudItem.self, done)
            if item.shareUrl.isEmpty, let shareUrl = session.shareUrl {
                item.shareUrl = shareUrl
            }
            guard !item.shareUrl.isEmpty else { throw CloudError.badResponse }
            return item
        } catch {
            let api = self
            let id = session.id
            Task.detached { _ = try? await api.send("DELETE", "api/uploads/\(id)") }
            throw error
        }
    }

    private func uploadParts(_ session: CloudUploadSession, payload: CloudPayload, tally: CloudTally) async throws -> [CloudPart] {
        let partSize = session.partSize > 0 ? session.partSize : max(1, payload.size)
        let needed = Int((payload.size + partSize - 1) / partSize)
        let count = max(1, session.partCount > 0 ? session.partCount : needed)
        let api = self
        return try await withThrowingTaskGroup(of: CloudPart.self) { group in
            var next = 1
            var parts: [CloudPart] = []
            while next <= min(count, Self.concurrency) {
                let n = next
                group.addTask { try await api.uploadPart(session.id, n: n, partSize: partSize, payload: payload, tally: tally) }
                next += 1
            }
            while let part = try await group.next() {
                parts.append(part)
                if next <= count {
                    let n = next
                    group.addTask { try await api.uploadPart(session.id, n: n, partSize: partSize, payload: payload, tally: tally) }
                    next += 1
                }
            }
            return parts.sorted { $0.n < $1.n }
        }
    }

    private func uploadPart(_ id: String, n: Int, partSize: Int64, payload: CloudPayload, tally: CloudTally) async throws -> CloudPart {
        let offset = Int64(n - 1) * partSize
        let length = Int(max(0, min(partSize, payload.size - offset)))
        var attempt = 0
        while true {
            attempt += 1
            do {
                try Task.checkCancellation()
                let data = try Self.read(payload.file, offset: offset, length: length)
                var request = request("PUT", "api/uploads/\(id)/parts/\(n)")
                request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                request.timeoutInterval = 300
                let delegate = CloudPartDelegate { tally.set(n, $0) }
                let (body, response) = try await transport { try await URLSession.shared.upload(for: request, from: data, delegate: delegate) }
                tally.set(n, Int64(length))
                let fields = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
                let etag = (fields?["etag"] as? String) ?? response.value(forHTTPHeaderField: "ETag")
                guard let etag, !etag.isEmpty else { throw CloudError.badResponse }
                return CloudPart(n: n, etag: etag)
            } catch let error as CloudError where error.isRetryable && attempt < Self.attempts {
                tally.set(n, 0)
                try await Task.sleep(nanoseconds: UInt64(attempt * attempt) * 700_000_000)
            }
        }
    }

    private static func read(_ file: URL, offset: Int64, length: Int) throws -> Data {
        guard let handle = try? FileHandle(forReadingFrom: file) else { throw CloudError.unreadableFile }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: UInt64(offset))
            let data = try handle.read(upToCount: length) ?? Data()
            guard data.count == length else { throw CloudError.unreadableFile }
            return data
        } catch {
            throw CloudError.unreadableFile
        }
    }
}

@MainActor
final class Cloud: ObservableObject {
    nonisolated static let isAvailable = true
    static let shared = Cloud()
    static let loginURL = URL(string: "https://scrunny.runelay.com/cloud/login?app=1")!
    static let manageURL = CloudAPI.baseURL.appendingPathComponent("cloud")

    private enum Keys {
        static let autoUpload = "cloudAutoUpload"
        static let expiry = "cloudDefaultExpiry"
    }

    @Published private(set) var token: String?
    @Published private(set) var account: CloudAccount?
    @Published private(set) var isConnecting = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var failure: CloudError?
    @Published private(set) var progress: [String: Int] = [:]
    @Published private(set) var stamp = 0
    @Published var autoUpload: Bool { didSet { UserDefaults.standard.set(autoUpload, forKey: Keys.autoUpload) } }
    @Published var defaultExpiry: CloudExpiry { didSet { UserDefaults.standard.set(defaultExpiry.rawValue, forKey: Keys.expiry) } }

    private var overrides: [String: CloudLink?] = [:]
    private var inflight: [String: Task<CloudLink, Error>] = [:]
    private var queue: [URL] = []
    private var isDraining = false
    private var paywall: CloudPaywallWindow?

    var isConnected: Bool { token != nil }
    var hasPlan: Bool { isConnected && (account == nil || account?.plan != nil) }

    private init() {
        let defaults = UserDefaults.standard
        autoUpload = defaults.bool(forKey: Keys.autoUpload)
        defaultExpiry = CloudExpiry(rawValue: defaults.string(forKey: Keys.expiry) ?? "") ?? .never
        guard Self.isAvailable else { return }
        token = CloudTokenStore.load()
        if token != nil {
            Task { await refresh() }
        }
    }

    func connect() {
        failure = nil
        isConnecting = true
        NSWorkspace.shared.open(Self.loginURL)
    }

    func handle(_ url: URL) {
        guard
            Self.isAvailable,
            url.scheme?.lowercased() == License.urlScheme,
            url.host?.lowercased() == "cloud",
            url.path.lowercased() == "/connect"
        else { return }
        isConnecting = false
        if let paywall {
            paywall.present()
        } else {
            openSettings()
        }
        let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first(where: { $0.name == "token" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value, !value.isEmpty else {
            failure = .incompleteLink
            openSettings()
            return
        }
        guard CloudTokenStore.save(value) else {
            failure = .storageFailed
            openSettings()
            return
        }
        token = value
        account = nil
        failure = nil
        Task { await refresh() }
    }

    func disconnect() {
        if let token {
            let api = CloudAPI(token: token)
            Task.detached { _ = try? await api.send("POST", "api/logout") }
        }
        clearSession()
        failure = nil
    }

    private func clearSession() {
        CloudTokenStore.remove()
        token = nil
        account = nil
        isConnecting = false
        queue.removeAll()
    }

    func refresh() async {
        guard let token else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let me = try await CloudAPI(token: token).me()
            guard self.token == token else { return }
            account = me
            if failure?.needsPlan != true || me.plan?.isActive == true {
                failure = nil
            }
        } catch {
            guard self.token == token else { return }
            record(error)
        }
    }

    func dismissFailure() {
        failure = nil
    }

    func openSettings() {
        let settings = SettingsWindowController.shared
        settings.model.section = .cloud
        settings.show(library: Library.shared)
    }

    @discardableResult
    func requirePlan() -> Bool {
        if !hasPlan {
            presentPaywall()
        }
        return hasPlan
    }

    func presentPaywall() {
        let window = paywall ?? CloudPaywallWindow { [weak self] in self?.paywall = nil }
        paywall = window
        window.present()
    }

    private func recover(from error: CloudError) {
        if error.needsPaywall {
            presentPaywall()
        } else if error.needsSettings {
            openSettings()
        }
    }

    func buy(_ plan: String) {
        guard var components = URLComponents(url: Self.manageURL.appendingPathComponent("buy"), resolvingAgainstBaseURL: false) else { return }
        components.queryItems = [URLQueryItem(name: "plan", value: plan)]
        guard let url = components.url else { return }
        NSWorkspace.shared.open(url)
    }

    func openManage() {
        NSWorkspace.shared.open(Self.manageURL)
    }

    func open(_ link: CloudLink) {
        guard let url = link.url else { return }
        NSWorkspace.shared.open(url)
    }

    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    func link(of item: CaptureItem) -> CloudLink? {
        if let override = overrides[item.id] { return override }
        return item.cloud
    }

    func badge(for item: CaptureItem) -> CloudBadge? {
        guard Self.isAvailable else { return nil }
        if let percent = progress[item.id] { return .uploading(percent) }
        return link(of: item) == nil ? nil : .uploaded
    }

    private func storedLink(for capture: URL) -> CloudLink? {
        if let override = overrides[capture.path] { return override }
        return LibraryDisk.standard.readMetadata(at: capture)?.cloud
    }

    private func remember(_ link: CloudLink?, for capture: URL) {
        overrides[capture.path] = .some(link)
        stamp += 1
        Library.shared.setCloudLink(link, at: capture)
    }

    private func setProgress(_ path: String, _ value: Int, _ onProgress: ((Int) -> Void)?) {
        let clamped = min(100, max(0, value))
        guard progress[path] != clamped else { return }
        progress[path] = clamped
        stamp += 1
        onProgress?(clamped)
    }

    @discardableResult
    private func record(_ error: Error) -> Error {
        if error is CancellationError { return error }
        let mapped = (error as? CloudError) ?? CloudError.network(error.localizedDescription)
        if mapped == .unauthorized {
            clearSession()
        }
        failure = mapped
        return mapped
    }

    func link(for capture: URL, file: URL? = nil, onProgress: ((Int) -> Void)? = nil) async throws -> CloudLink {
        let path = capture.path
        while let running = inflight[path] {
            _ = try? await running.value
        }
        let task = Task { try await self.upload(capture, file: file, onProgress: onProgress) }
        inflight[path] = task
        defer {
            if inflight[path] == task {
                inflight[path] = nil
            }
        }
        do {
            return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        } catch {
            throw record(error)
        }
    }

    private func upload(_ capture: URL, file: URL?, onProgress: ((Int) -> Void)?) async throws -> CloudLink {
        guard let token else { throw CloudError.notConnected }
        let stored = storedLink(for: capture)
        let frame = Library.shared.defaultFrame
        let revision = try await Task.detached(priority: .userInitiated) {
            try CloudPayload.revision(of: capture, file: file, defaultFrame: frame)
        }.value
        if let stored, stored.revision == revision {
            return stored
        }
        if let account, account.plan == nil {
            throw CloudError.subscriptionRequired
        }
        let payload = try await Task.detached(priority: .userInitiated) {
            try CloudPayload.make(capture: capture, file: file, defaultFrame: frame, revision: revision)
        }.value
        let path = capture.path
        let tally = CloudTally(total: payload.size)
        setProgress(path, 0, onProgress)
        let poll = Task { [weak self] in
            while !Task.isCancelled {
                self?.setProgress(path, tally.percent, onProgress)
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
        }
        defer {
            poll.cancel()
            if payload.isTemporary {
                try? FileManager.default.removeItem(at: payload.file)
            }
            progress[path] = nil
            stamp += 1
        }
        let api = CloudAPI(token: token)
        var item = try await api.upload(payload, tally: tally)
        if let expiry = defaultExpiry.date(), let patched = try? await api.update(item.id, fields: CloudJSON.body(["expiresAt": CloudJSON.iso(expiry)])) {
            item.expiresAt = patched.expiresAt
            item.hasPassword = patched.hasPassword
            if !patched.shareUrl.isEmpty {
                item.shareUrl = patched.shareUrl
            }
        }
        let link = CloudLink(id: item.id, shareUrl: item.shareUrl, uploadedAt: Date(), revision: revision, expiresAt: item.expiresAt, hasPassword: item.hasPassword)
        remember(link, for: capture)
        if failure != nil {
            failure = nil
        }
        Task { await refresh() }
        return link
    }

    @discardableResult
    func copyLink(for capture: URL, file: URL? = nil, onProgress: ((Int) -> Void)? = nil) async throws -> CloudLink {
        guard isConnected else {
            presentPaywall()
            throw CloudError.notConnected
        }
        do {
            let link = try await link(for: capture, file: file, onProgress: onProgress)
            Self.copy(link.shareUrl)
            return link
        } catch let error as CloudError {
            recover(from: error)
            throw error
        }
    }

    func copyLinks(_ items: [CaptureItem]) {
        guard !items.isEmpty else { return }
        guard isConnected else {
            presentPaywall()
            return
        }
        let library = Library.shared
        Task {
            var links: [String] = []
            for item in items {
                do {
                    links.append(try await link(for: item.url).shareUrl)
                } catch is CancellationError {
                    return
                } catch {
                    let failure = error as? CloudError
                    if failure?.needsPaywall != true {
                        library.showToast(error.localizedDescription)
                    }
                    failure.map(recover)
                    return
                }
            }
            Self.copy(links.joined(separator: "\n"))
            library.showToast(links.count == 1 ? L10n.tr("cloud.toast.copied") : L10n.tr("cloud.toast.copied_many", links.count))
        }
    }

    private func patch(_ capture: URL, link: CloudLink, fields: [String: Any]) async throws -> CloudLink {
        guard let token else { throw record(CloudError.notConnected) }
        do {
            let item = try await CloudAPI(token: token).update(link.id, fields: CloudJSON.body(fields))
            var updated = link
            updated.expiresAt = item.expiresAt
            updated.hasPassword = item.hasPassword
            if !item.shareUrl.isEmpty {
                updated.shareUrl = item.shareUrl
            }
            remember(updated, for: capture)
            return updated
        } catch {
            throw record(error)
        }
    }

    func setPassword(_ password: String?, for capture: URL, link: CloudLink) async throws -> CloudLink {
        try await patch(capture, link: link, fields: ["password": password.map { $0 as Any } ?? NSNull()])
    }

    func setExpiry(_ expiry: CloudExpiry, for capture: URL, link: CloudLink) async throws -> CloudLink {
        try await patch(capture, link: link, fields: ["expiresAt": expiry.date().map { CloudJSON.iso($0) as Any } ?? NSNull()])
    }

    func remove(_ item: CaptureItem) {
        guard let link = link(of: item) else { return }
        guard let token else {
            failure = .notConnected
            openSettings()
            return
        }
        let library = Library.shared
        Task {
            do {
                try await CloudAPI(token: token).delete(link.id)
                remember(nil, for: item.url)
                library.showToast(L10n.tr("cloud.toast.removed"))
                await refresh()
            } catch {
                let mapped = record(error)
                if !(mapped is CancellationError) {
                    library.showToast(mapped.localizedDescription)
                }
            }
        }
    }

    func didStore(_ capture: URL) {
        guard Self.isAvailable, autoUpload, isConnected else { return }
        queue.append(capture)
        drain()
    }

    private func drain() {
        guard !isDraining else { return }
        isDraining = true
        Task {
            while isConnected, !queue.isEmpty {
                let next = queue.removeFirst()
                do {
                    _ = try await link(for: next)
                } catch let error as CloudError where error.needsSettings {
                    queue.removeAll()
                } catch {
                    continue
                }
            }
            isDraining = false
        }
    }
}
