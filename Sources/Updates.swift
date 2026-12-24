import AppKit
import Security
import SwiftUI

struct SemanticVersion: Comparable, CustomStringConvertible {
    let parts: [Int]

    init?(_ string: String) {
        var text = string.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("v") || text.hasPrefix("V") {
            text.removeFirst()
        }
        let pieces = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(pieces.count) else { return nil }
        var parts: [Int] = []
        for piece in pieces {
            guard !piece.isEmpty, piece.count <= 6, piece.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(piece) else { return nil }
            parts.append(value)
        }
        while parts.count < 3 { parts.append(0) }
        self.parts = parts
    }

    var description: String { parts.map(String.init).joined(separator: ".") }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        lhs.parts.lexicographicallyPrecedes(rhs.parts)
    }

    static func == (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        lhs.parts == rhs.parts
    }
}

struct UpdateRelease: Codable, Equatable {
    let version: String
    let notes: String
    let page: URL
    let asset: URL
    let size: Int

    static let assetName = "Scrunny.dmg"

    private struct Payload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
            let size: Int?
        }
        let tag_name: String
        let body: String?
        let draft: Bool?
        let prerelease: Bool?
        let html_url: URL?
        let assets: [Asset]?
    }

    static func parse(_ data: Data) -> UpdateRelease? {
        guard
            let payload = try? JSONDecoder().decode(Payload.self, from: data),
            payload.draft != true, payload.prerelease != true,
            let version = SemanticVersion(payload.tag_name),
            let asset = payload.assets?.first(where: { $0.name == assetName }),
            asset.browser_download_url.scheme == "https"
        else { return nil }
        return UpdateRelease(
            version: version.description,
            notes: payload.body ?? "",
            page: payload.html_url ?? UpdateCenter.repository.appendingPathComponent("releases"),
            asset: asset.browser_download_url,
            size: asset.size ?? 0
        )
    }

    var notesText: AttributedString {
        let lines = notes.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").map { raw -> String in
            var line = raw.trimmingCharacters(in: .whitespaces)
            while line.hasPrefix("#") { line.removeFirst() }
            line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                line = "• " + line.dropFirst(2)
            }
            return line
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

enum UpdateInstaller {
    struct Failure: Error {
        let message: String
    }

    static var selfRequirement: SecRequirement? {
        var staticCode: SecStaticCode?
        var requirement: SecRequirement?
        guard
            SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &staticCode) == errSecSuccess, let staticCode,
            SecCodeCopyDesignatedRequirement(staticCode, [], &requirement) == errSecSuccess
        else { return nil }
        return requirement
    }

    @discardableResult
    static func run(_ path: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return -1
        }
        process.waitUntilExit()
        return process.terminationStatus
    }

    static func workDirectory(near destination: URL) throws -> URL {
        let parent = destination.deletingLastPathComponent()
        if let url = try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: parent, create: true) {
            return url
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ScrunnyUpdate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func extract(dmg: URL, into work: URL) throws -> URL {
        let files = FileManager.default
        let mount = work.appendingPathComponent("mount", isDirectory: true)
        let stage = work.appendingPathComponent("stage", isDirectory: true)
        try? files.createDirectory(at: mount, withIntermediateDirectories: true)
        try? files.createDirectory(at: stage, withIntermediateDirectories: true)
        guard run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path]) == 0 else {
            throw Failure(message: L10n.tr("update.error.open"))
        }
        defer {
            if run("/usr/bin/hdiutil", ["detach", mount.path, "-quiet"]) != 0 {
                run("/usr/bin/hdiutil", ["detach", mount.path, "-force", "-quiet"])
            }
        }
        let source = mount.appendingPathComponent("Scrunny.app", isDirectory: true)
        guard files.fileExists(atPath: source.path) else {
            throw Failure(message: L10n.tr("update.error.noapp"))
        }
        let staged = stage.appendingPathComponent("Scrunny.app", isDirectory: true)
        do {
            try files.copyItem(at: source, to: staged)
        } catch {
            throw Failure(message: L10n.tr("update.error.copy"))
        }
        return staged
    }

    static func verify(_ app: URL, version: String, bundleIdentifier: String?, requirement: SecRequirement?) throws {
        guard run("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path]) == 0 else {
            throw Failure(message: L10n.tr("update.error.signature"))
        }
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any] else {
            throw Failure(message: L10n.tr("update.error.info"))
        }
        guard let bundleIdentifier, info["CFBundleIdentifier"] as? String == bundleIdentifier else {
            throw Failure(message: L10n.tr("update.error.otherapp"))
        }
        let found = info["CFBundleShortVersionString"] as? String ?? "?"
        guard found == version else {
            throw Failure(message: L10n.tr("update.error.version", found, version))
        }
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard
            let requirement,
            SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
            SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
        else {
            throw Failure(message: L10n.tr("update.error.certificate"))
        }
    }

    @discardableResult
    static func install(_ app: URL, at destination: URL) throws -> URL? {
        let files = FileManager.default
        var trashed: NSURL?
        if files.fileExists(atPath: destination.path) {
            do {
                try files.trashItem(at: destination, resultingItemURL: &trashed)
            } catch {
                throw Failure(message: L10n.tr("update.error.trash"))
            }
        }
        do {
            try files.moveItem(at: app, to: destination)
        } catch {
            if let trashed = trashed as URL? {
                try? files.moveItem(at: trashed, to: destination)
            }
            throw Failure(message: L10n.tr("update.error.install.kept"))
        }
        return trashed as URL?
    }
}

final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
    let destination: URL
    let onProgress: (Double) -> Void
    let onFinish: (Result<URL, Error>) -> Void
    private var moved = false

    init(destination: URL, onProgress: @escaping (Double) -> Void, onFinish: @escaping (Result<URL, Error>) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
        self.onFinish = onFinish
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { return }
        try? FileManager.default.removeItem(at: destination)
        moved = (try? FileManager.default.moveItem(at: location, to: destination)) != nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        if let error {
            onFinish(.failure(error))
        } else if moved {
            onFinish(.success(destination))
        } else {
            onFinish(.failure(UpdateInstaller.Failure(message: L10n.tr("update.error.download"))))
        }
    }
}

@MainActor
final class UpdateCenter: ObservableObject {
    static let shared = UpdateCenter()
    nonisolated static let repository = URL(string: "https://github.com/runelay/scrunny")!
    nonisolated static let license = URL(string: "https://github.com/runelay/scrunny/blob/main/LICENSE")!
    nonisolated static let sponsor = URL(string: "https://github.com/sponsors/Andsu-dev")!
    nonisolated static let endpoint = URL(string: "https://api.github.com/repos/runelay/scrunny/releases/latest")!
    nonisolated static let installTarget = URL(fileURLWithPath: "/Applications/Scrunny.app", isDirectory: true)

    enum State: Equatable {
        case idle, checking, upToDate, downloading(Double), verifying, installing
        case failed(String)

        var isBusy: Bool {
            switch self {
            case .checking, .downloading, .verifying, .installing: return true
            default: return false
            }
        }
    }

    private enum Keys {
        static let automatic = "updatesAutomatic"
        static let lastCheck = "updatesLastCheck"
        static let release = "updatesRelease"
        static let onLaunch = "updatesInstallOnLaunch"
    }

    private static let interval: TimeInterval = 24 * 60 * 60

    @Published var automatic: Bool {
        didSet {
            UserDefaults.standard.set(automatic, forKey: Keys.automatic)
            automatic ? schedule() : unschedule()
        }
    }
    @Published private(set) var available: UpdateRelease?
    @Published private(set) var state: State = .idle
    @Published var installsOnLaunch: Bool {
        didSet { UserDefaults.standard.set(installsOnLaunch, forKey: Keys.onLaunch) }
    }

    var onWillInstall: (() -> Void)?
    private var scheduler: NSBackgroundActivityScheduler?
    private var wakeObserver: NSObjectProtocol?
    private var launchCheck: DispatchWorkItem?

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var currentBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    static var versionLabel: String { L10n.tr("update.version", currentVersion, currentBuild) }

    private init() {
        let defaults = UserDefaults.standard
        automatic = defaults.object(forKey: Keys.automatic) as? Bool ?? true
        installsOnLaunch = defaults.bool(forKey: Keys.onLaunch)
        if let data = defaults.data(forKey: Keys.release), let release = try? JSONDecoder().decode(UpdateRelease.self, from: data), Self.isNewer(release) {
            available = release
        }
    }

    static func isNewer(_ release: UpdateRelease) -> Bool {
        guard let remote = SemanticVersion(release.version), let local = SemanticVersion(currentVersion) else { return false }
        return remote > local
    }

    func showPreview(_ release: UpdateRelease) {
        guard Inspector.isActive else { return }
        available = release
    }

    func start() {
        if installsOnLaunch {
            installsOnLaunch = false
            install()
        }
        guard automatic else { return }
        schedule()
    }

    private func schedule() {
        guard scheduler == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
        launchCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
        let activity = NSBackgroundActivityScheduler(identifier: "com.andersonbr.scrunny.update-check")
        activity.repeats = true
        activity.interval = Self.interval
        activity.tolerance = 60 * 60
        activity.qualityOfService = .utility
        activity.schedule { [weak self] completion in
            DispatchQueue.main.async {
                self?.checkIfDue()
                completion(.finished)
            }
        }
        scheduler = activity
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
    }

    private func unschedule() {
        launchCheck?.cancel()
        launchCheck = nil
        scheduler?.invalidate()
        scheduler = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        wakeObserver = nil
    }

    private var isDue: Bool {
        guard let last = UserDefaults.standard.object(forKey: Keys.lastCheck) as? Date else { return true }
        let elapsed = Date().timeIntervalSince(last)
        return elapsed >= Self.interval || elapsed < 0
    }

    func checkIfDue() {
        guard automatic, isDue, !state.isBusy else { return }
        Task { await check(manual: false) }
    }

    private func makeSession(timeout: TimeInterval, delegate: URLSessionDelegate? = nil) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 10
        configuration.httpAdditionalHeaders = ["User-Agent": "Scrunny/\(Self.currentVersion)"]
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    func check(manual: Bool) async {
        guard !state.isBusy else { return }
        if manual { withAnimation(Theme.spring) { state = .checking } }
        var request = URLRequest(url: Self.endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let session = makeSession(timeout: 20)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            UserDefaults.standard.set(Date(), forKey: Keys.lastCheck)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateInstaller.Failure(message: L10n.tr("update.error.github"))
            }
            let release = UpdateRelease.parse(data)
            withAnimation(Theme.spring) {
                if let release, Self.isNewer(release) {
                    available = release
                    if let encoded = try? JSONEncoder().encode(release) {
                        UserDefaults.standard.set(encoded, forKey: Keys.release)
                    }
                } else {
                    available = nil
                    UserDefaults.standard.removeObject(forKey: Keys.release)
                }
                state = manual && available == nil ? .upToDate : .idle
            }
        } catch {
            withAnimation(Theme.spring) {
                state = manual ? .failed(L10n.tr("update.error.check")) : .idle
            }
        }
    }

    func install() {
        guard let release = available, !state.isBusy else { return }
        let destination = Self.installTarget
        let work: URL
        do {
            work = try UpdateInstaller.workDirectory(near: destination)
        } catch {
            state = .failed(L10n.tr("update.error.prepare"))
            return
        }
        withAnimation(Theme.spring) { state = .downloading(0) }
        let file = work.appendingPathComponent(UpdateRelease.assetName)
        let delegate = DownloadDelegate(destination: file, onProgress: { [weak self] progress in
            DispatchQueue.main.async { self?.state = .downloading(progress) }
        }, onFinish: { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let dmg): self?.verifyAndInstall(dmg: dmg, release: release, work: work, destination: destination)
                case .failure: self?.fail(L10n.tr("update.error.download.retry"), work: work)
                }
            }
        })
        var request = URLRequest(url: release.asset)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        makeSession(timeout: 30, delegate: delegate).downloadTask(with: request).resume()
    }

    private func fail(_ message: String, work: URL) {
        try? FileManager.default.removeItem(at: work)
        withAnimation(Theme.spring) { state = .failed(message) }
    }

    private func verifyAndInstall(dmg: URL, release: UpdateRelease, work: URL, destination: URL) {
        if release.size > 0, let size = (try? dmg.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size != release.size {
            fail(L10n.tr("update.error.incomplete"), work: work)
            return
        }
        withAnimation(Theme.spring) { state = .verifying }
        let bundleIdentifier = Bundle.main.bundleIdentifier
        let version = release.version
        Task.detached(priority: .userInitiated) {
            let requirement = UpdateInstaller.selfRequirement
            let result: Result<URL, UpdateInstaller.Failure>
            do {
                let staged = try UpdateInstaller.extract(dmg: dmg, into: work)
                try UpdateInstaller.verify(staged, version: version, bundleIdentifier: bundleIdentifier, requirement: requirement)
                result = .success(staged)
            } catch let failure as UpdateInstaller.Failure {
                result = .failure(failure)
            } catch {
                result = .failure(UpdateInstaller.Failure(message: L10n.tr("update.error.verify")))
            }
            await MainActor.run {
                switch result {
                case .success(let staged): self.finish(staged: staged, work: work, destination: destination)
                case .failure(let failure): self.fail(failure.message, work: work)
                }
            }
        }
    }

    private func finish(staged: URL, work: URL, destination: URL) {
        withAnimation(Theme.spring) { state = .installing }
        onWillInstall?()
        do {
            try UpdateInstaller.install(staged, at: destination)
        } catch let failure as UpdateInstaller.Failure {
            fail(failure.message, work: work)
            return
        } catch {
            fail(L10n.tr("update.error.install"), work: work)
            return
        }
        try? FileManager.default.removeItem(at: work)
        UserDefaults.standard.removeObject(forKey: Keys.release)
        SystemChecks.relaunch(at: destination)
    }
}

struct UpdateCard: View {
    @ObservedObject var updates = UpdateCenter.shared
    @State private var showsNotes = false

    var body: some View {
        if let release = updates.available {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.tr("update.ready"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.primaryText)
                    Text(L10n.tr("update.available", release.version))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondaryText)
                }
                if showsNotes {
                    ScrollView(showsIndicators: false) {
                        Text(release.notesText)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    .frame(height: 104)
                    .transition(.opacity)
                } else {
                    HStack(spacing: 8) {
                        choice("arrow.down.circle", L10n.tr("update.now"), L10n.tr("update.now.detail")) {
                            updates.installsOnLaunch = false
                            updates.install()
                        }
                        choice("clock.arrow.circlepath", L10n.tr("update.later"), L10n.tr("update.later.detail"), selected: updates.installsOnLaunch) {
                            updates.installsOnLaunch.toggle()
                        }
                    }
                    .disabled(updates.state.isBusy)
                    .transition(.opacity)
                }
                HStack(spacing: 10) {
                    status
                    Spacer(minLength: 0)
                    if showsNotes {
                        Link(L10n.tr("update.github"), destination: release.page)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Theme.secondaryText)
                            .clickableCursor()
                    }
                    if !release.notes.isEmpty {
                        Button(L10n.tr(showsNotes ? "update.options" : "update.whatsnew")) { showsNotes.toggle() }
                            .buttonStyle(PillButtonStyle(prominent: true, height: 28, fontSize: 12))
                    }
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.control))
            .animation(Theme.spring, value: showsNotes)
            .animation(Theme.spring, value: updates.installsOnLaunch)
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        }
    }

    private func choice(_ symbol: String, _ title: String, _ detail: String, selected: Bool = false, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: selected ? "checkmark.circle.fill" : symbol)
                    .font(.system(size: 18))
                    .foregroundStyle(selected ? Theme.accentTop : Theme.primaryText)
                    .frame(height: 22)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .fill(selected ? Theme.accentTop.opacity(0.18) : Theme.primaryText.opacity(0.06))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(UpdateChoiceStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var status: some View {
        switch updates.state {
        case .downloading(let progress):
            HStack(spacing: 8) {
                ProgressView(value: progress).progressViewStyle(.linear).tint(Theme.silver).frame(width: 110)
                Text(L10n.tr("update.downloading", Int(progress * 100))).font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Theme.secondaryText)
            }
        case .verifying:
            Text(L10n.tr("update.verifying")).font(.system(size: 11.5)).foregroundStyle(Theme.secondaryText)
        case .installing:
            Text(L10n.tr("update.installing")).font(.system(size: 11.5)).foregroundStyle(Theme.secondaryText)
        case .failed(let message):
            Text(message).font(.system(size: 11.5)).foregroundStyle(Theme.primaryText).fixedSize(horizontal: false, vertical: true)
        default:
            EmptyView()
        }
    }
}

struct UpdateChoiceStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
            .clickableCursor()
    }
}

struct UpdateSettings: View {
    @ObservedObject var updates = UpdateCenter.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            UpdateCard()
            SettingsGroup(footer: L10n.tr("update.privacy")) {
                SettingsToggleRow(L10n.tr("update.automatic"), symbol: "clock.arrow.circlepath", isOn: $updates.automatic)
                SettingsSeparator()
                SettingsRow(L10n.tr("update.current"), detail: statusText, icon: NSApp.applicationIconImage) {
                    Button(L10n.tr("update.checknow")) { Task { await updates.check(manual: true) } }
                        .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                        .disabled(updates.state.isBusy)
                }
            }
        }
        .animation(Theme.spring, value: updates.available)
    }

    private var statusText: String {
        switch updates.state {
        case .checking: return L10n.tr("update.status.checking.short")
        case .upToDate: return L10n.tr("update.status.uptodate")
        case .failed(let message) where updates.available == nil: return message
        default: return UpdateCenter.versionLabel
        }
    }
}
