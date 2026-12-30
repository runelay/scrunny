import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum LibrarySection: Hashable {
    case all, today, unfiled, exports
    case folder(String)
}

enum SortOrder: String, CaseIterable, Identifiable {
    case newest, oldest, largest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .newest: return L10n.tr("library.sort.newest")
        case .oldest: return L10n.tr("library.sort.oldest")
        case .largest: return L10n.tr("library.sort.largest")
        }
    }
}

enum MediaFilter: String, CaseIterable, Identifiable {
    case all, images, videos

    var id: String { rawValue }
    var title: String { L10n.tr("library.filter.\(rawValue)") }

    var symbol: String {
        switch self {
        case .all: return "square.stack"
        case .images: return "photo"
        case .videos: return "video"
        }
    }
}

enum LibraryDialog {
    case newFolder(moving: [CaptureItem])
    case renameFolder(String)
    case deleteFolder(String, [CaptureItem])
    case confirmTrash(String, [CaptureItem])
    case background([CaptureItem])
    case organize(OrganizePlan)

    var acceptsTyping: Bool {
        switch self {
        case .newFolder, .renameFolder, .background: return true
        case .deleteFolder, .confirmTrash, .organize: return false
        }
    }
}

struct BackgroundJob: Equatable {
    var done: Int
    let total: Int
}

final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }
}

struct LibraryToast: Equatable {
    let id = UUID()
    let message: String
    let canUndo: Bool
}

enum Format {
    private struct Formatters {
        let language: AppLanguage
        let day: DateFormatter
        let time: DateFormatter
    }

    nonisolated(unsafe) private static var cached: Formatters?
    private static let lock = NSLock()

    private static var formatters: Formatters {
        lock.lock()
        defer { lock.unlock() }
        let language = L10n.language
        if let cached, cached.language == language { return cached }
        let day = DateFormatter()
        let time = DateFormatter()
        day.locale = L10n.locale
        time.locale = L10n.locale
        if language == .portuguese {
            day.dateFormat = "d MMM yyyy, HH:mm"
            time.dateFormat = "HH:mm"
        } else {
            day.setLocalizedDateFormatFromTemplate("MMM d yyyy jmm")
            time.setLocalizedDateFormatFromTemplate("jmm")
        }
        let made = Formatters(language: language, day: day, time: time)
        cached = made
        return made
    }

    static func date(_ date: Date) -> String {
        let formatters = formatters
        if Calendar.current.isDateInToday(date) { return L10n.tr("format.today_at", formatters.time.string(from: date)) }
        if Calendar.current.isDateInYesterday(date) { return L10n.tr("format.yesterday_at", formatters.time.string(from: date)) }
        let text = formatters.day.string(from: date)
        return formatters.language == .portuguese ? text.replacingOccurrences(of: ".", with: "") : text
    }

    static func bytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func prints(_ count: Int) -> String {
        count == 1 ? L10n.tr("format.prints.one") : L10n.tr("format.prints.other", count)
    }

    static func age(_ date: Date) -> String {
        let seconds = max(0, Date().timeIntervalSince(date))
        if seconds < 3600 { return L10n.tr("format.age.minutes", max(1, Int(seconds / 60))) }
        if seconds < 86400 { return L10n.tr("format.age.hours", Int(seconds / 3600)) }
        if seconds < 86400 * 60 { return L10n.tr("format.age.days", Int(seconds / 86400)) }
        return L10n.tr("format.age.months", Int(seconds / 86400 / 30))
    }

    static func duration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let rest = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    static func captures(_ count: Int) -> String {
        count == 1 ? L10n.tr("format.captures.one") : L10n.tr("format.captures.other", count)
    }

    static func summary(_ items: [CaptureItem]) -> String {
        L10n.tr("format.summary", captures(items.count), bytes(items.reduce(0) { $0 + $1.bytes }))
    }
}

@MainActor
final class Library: ObservableObject {
    static let shared = Library()

    @Published private(set) var items: [CaptureItem] = []
    @Published private(set) var folderInfos: [FolderInfo] = []
    @Published private(set) var folderTotals: [String: Int] = [:]
    @Published private(set) var folderLatest: [String: [CaptureItem]] = [:]
    @Published private(set) var autoOrganize: Bool
    @Published private(set) var rules: [OrganizeRule]
    @Published var afterCapture: AfterCapture { didSet { persistSettings() } }
    @Published var copiesOriginal: Bool { didSet { persistSettings() } }
    @Published var economyMode: Bool {
        didSet {
            persistSettings()
            scheduleEconomy(after: 0)
        }
    }
    @Published private(set) var economySavedBytes: Int64
    @Published var collapsed: Set<String> = []
    @Published var searchFocusRequests = 0
    @Published var showsList = UserDefaults.standard.bool(forKey: "libraryShowsList") {
        didSet {
            if !Inspector.isActive {
                UserDefaults.standard.set(showsList, forKey: "libraryShowsList")
            }
        }
    }
    @Published private(set) var visible: [CaptureItem] = []
    @Published private(set) var isSearching = false
    @Published private(set) var pendingSearchCount = 0
    @Published private(set) var searchUnavailable = false
    @Published private(set) var folderCounts: [String: Int] = [:]
    @Published private(set) var unfiledCount = 0
    @Published private(set) var todayCount = 0
    @Published private(set) var totalBytes: Int64 = 0
    @Published private(set) var hasLoaded = false
    @Published private(set) var job: BackgroundJob?
    @Published var section: LibrarySection = .all { didSet { if section != oldValue { selection = []; refreshVisible(changedScope: true) } } }
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            if !selection.isEmpty { selection = [] }
            refreshVisible()
        }
    }
    @Published var sort: SortOrder = .newest { didSet { if sort != oldValue { refreshVisible() } } }
    @Published var filter: MediaFilter = .all { didSet { if filter != oldValue { refreshVisible(changedScope: true) } } }
    @Published var selection: Set<String> = [] { didSet { if selection != oldValue, toast != nil { dismissToast() } } }
    @Published var dialog: LibraryDialog?
    @Published var toast: LibraryToast?
    @Published var dropTarget: LibrarySection?
    @Published private(set) var defaultFrame: FrameSettings
    @Published private(set) var customBackgrounds: [BackgroundStyle]
    @Published private(set) var customStickers: [String]

    var draggingIDs: [String] = []
    var onOpen: (([CaptureItem]) -> Void)?
    var onRecord: (() -> Void)?
    var onWillRemove: (([URL]) -> Void)?
    var onRelocated: (([Relocation]) -> Void)?
    var onBackgroundChanged: (([URL], BackgroundStyle) -> Void)?

    private let disk = LibraryDisk.standard
    nonisolated static let diskQueue = DispatchQueue(label: "com.andersonbr.scrunny.library", qos: .userInitiated)
    private let queue = Library.diskQueue
    private var indexFlag: CancelFlag?
    private var searchFlag: CancelFlag?
    private let jobQueue = DispatchQueue(label: "com.andersonbr.scrunny.backgrounds", qos: .utility)
    private let economyQueue = DispatchQueue(label: "com.andersonbr.scrunny.economy", qos: .utility)
    private var economyFlag: CancelFlag?
    private let scanCache = ScanCache()
    private var jobFlag: CancelFlag?
    private var isActive = false
    private var stream: FSEventStreamRef?
    private var token = 0
    private var undoable: [Relocation] = []
    private var undoableCreatedFolders: [String] = []
    private var toastTask: Task<Void, Never>?

    private init() {
        let settings = disk.readSettings()
        let defaults = UserDefaults.standard
        var frame = settings?.defaultFrame ?? FrameSettings(
            background: BackgroundStyle.style(for: defaults.string(forKey: "backgroundID") ?? BackgroundStyle.sky.id),
            padding: defaults.object(forKey: "padding") as? Double ?? FrameSettings.fallback.padding,
            cornerRadius: defaults.object(forKey: "cornerRadius") as? Double ?? FrameSettings.fallback.cornerRadius
        )
        if frame.proportionalPadding == nil {
            frame.proportionalPadding = true
        }
        defaultFrame = frame
        customBackgrounds = settings?.customBackgrounds ?? []
        customStickers = (settings?.customStickers ?? []).filter { !$0.hasPrefix(StickerFiles.retiredPrefix) }
        autoOrganize = settings?.autoOrganize ?? true
        rules = settings?.rules ?? []
        afterCapture = settings?.afterCapture ?? .preview
        copiesOriginal = settings?.copiesOriginal ?? false
        economyMode = settings?.economyMode ?? false
        economySavedBytes = settings?.economySavedBytes ?? 0
    }

    var backgrounds: [BackgroundStyle] { BackgroundStyle.all + customBackgrounds }
    var stickers: [String] { customStickers }
    var folders: [String] { folderInfos.map(\.path) }

    func subfolders(of parent: String?) -> [FolderInfo] {
        folderInfos.filter { $0.parent == parent }
    }

    var cardFolders: [FolderInfo] {
        guard query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let cards: [FolderInfo]
        switch section {
        case .all: cards = subfolders(of: nil)
        case .folder(let path): cards = subfolders(of: path)
        case .today, .unfiled, .exports: cards = []
        }
        let latest = { (folder: FolderInfo) in self.folderLatest[folder.path]?.first?.createdAt ?? .distantPast }
        return cards.sorted { latest($0) > latest($1) }
    }

    var selectedItems: [CaptureItem] { visible.filter { selection.contains($0.id) } }

    var sectionTitle: String {
        switch section {
        case .all: return L10n.tr("library.section.all")
        case .exports: return L10n.tr("library.section.exports")
        case .today: return L10n.tr("library.section.today")
        case .unfiled: return L10n.tr("library.section.unfiled")
        case .folder(let name): return (name as NSString).lastPathComponent
        }
    }

    func start() {
        let disk = disk
        queue.async {
            try? disk.prepare()
            disk.recoverIncoming()
            Exporter.purgeTemporaryFiles(olderThan: 3600)
        }
        scheduleEconomy(after: 30)
    }

    func activate() {
        guard !isActive else { return }
        isActive = true
        let disk = disk
        perform({ disk.trashEmptyAppFolders() }, then: { _ in })
        watch()
    }

    func deactivate() {
        guard isActive else { return }
        isActive = false
        token += 1
        indexFlag?.set()
        indexFlag = nil
        searchFlag?.set()
        searchFlag = nil
        LibrarySearchService.shared.deactivate()
        pendingSearchCount = 0
        isSearching = false
        searchUnavailable = false
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        stream = nil
        toastTask?.cancel()
        toast = nil
        dialog = nil
        selection = []
        query = ""
        items = []
        visible = []
        folderInfos = []
        folderCounts = [:]
        folderTotals = [:]
        folderLatest = [:]
        AppIcons.clear()
        hasLoaded = false
        let scanCache = scanCache
        queue.async { scanCache.entries = [:] }
        ThumbnailLoader.shared.clear()
    }

    private func watch() {
        var context = FSEventStreamContext()
        let callback: FSEventStreamCallback = { _, _, _, _, _, _ in
            MainActor.assumeIsolated { Library.shared.rescan() }
        }
        guard let created = FSEventStreamCreate(
            nil,
            callback,
            &context,
            [disk.root.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            1.5,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagIgnoreSelf)
        ) else { return }
        FSEventStreamSetDispatchQueue(created, .main)
        FSEventStreamStart(created)
        stream = created
    }

    func rescan() {
        perform({}, then: { _ in })
    }

    func flush() {
        queue.sync {}
    }

    func perform<Result>(_ work: @escaping () -> Result, afterScan: Bool = false, then: @escaping @MainActor (Result) -> Void) {
        token += 1
        let current = token
        let disk = disk
        let scanCache = scanCache
        let scans = isActive
        queue.async {
            let result = work()
            let waits = afterScan && scans
            if !waits { DispatchQueue.main.async { then(result) } }
            guard scans else { return }
            let snapshot = disk.scan(cache: scanCache)
            let entries = scanCache.entries
            DispatchQueue.main.async {
                if waits { then(result) }
                if current == self.token, self.isActive {
                    self.apply(snapshot, entries: entries)
                }
            }
        }
    }

    private func apply(_ snapshot: LibrarySnapshot, entries: [String: ScanCache.Entry]) {
        hasLoaded = true
        if folderInfos != snapshot.folders {
            withAnimation(Theme.spring) { folderInfos = snapshot.folders }
        }
        if case .folder(let name) = section, !folders.contains(name) {
            section = .all
        }
        setItems(snapshot.items) { entries[$0] != nil }
    }

    private func setItems(_ newItems: [CaptureItem], contains: (String) -> Bool) {
        items = newItems
        indexFlag?.set()
        let flag = CancelFlag()
        indexFlag = flag
        LibrarySearchService.shared.synchronize(newItems, cancelled: flag) { [weak self] count, failed in
            guard let self, self.isActive, self.indexFlag === flag else { return }
            self.searchIndexChanged(pending: count, failed: failed)
        }
        if !visible.isEmpty, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let retained = visible.filter { contains($0.id) }
            if retained.count != visible.count { setVisible(retained) }
        }
        var counts: [String: Int] = [:]
        var totals: [String: Int] = [:]
        var latest: [String: [CaptureItem]] = [:]
        var unfiled = 0
        var today = 0
        var bytes: Int64 = 0
        let startOfDay = Calendar.current.startOfDay(for: Date())
        for item in newItems.sorted(by: { $0.createdAt > $1.createdAt }) {
            if let folder = item.folder {
                counts[folder, default: 0] += 1
                var path = folder
                while !path.isEmpty {
                    totals[path, default: 0] += 1
                    if latest[path, default: []].count < 3 {
                        latest[path, default: []].append(item)
                    }
                    path = path.contains("/") ? (path as NSString).deletingLastPathComponent : ""
                }
            } else {
                unfiled += 1
            }
            if item.createdAt >= startOfDay { today += 1 }
            bytes += item.bytes
        }
        folderCounts = counts
        folderTotals = totals
        folderLatest = latest
        unfiledCount = unfiled
        todayCount = today
        totalBytes = bytes
        refreshVisible()
    }

    private func searchIndexChanged(pending: Int, failed: Bool) {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let finishing = !failed && pending == 0 && pendingSearchCount > 0 && !needle.isEmpty && visible.isEmpty
        if finishing, !isSearching { isSearching = true }
        if pendingSearchCount != pending { pendingSearchCount = pending }
        if searchUnavailable != failed { searchUnavailable = failed }
        guard !needle.isEmpty else { return }
        if failed {
            searchFlag?.set()
            searchFlag = nil
            if isSearching { isSearching = false }
            setVisible([])
        } else if searchFlag == nil {
            search(needle, refreshing: !finishing)
        }
    }

    private func search(_ needle: String, refreshing: Bool) {
        guard section != .exports else {
            isSearching = false
            setVisible([])
            return
        }
        let flag = CancelFlag()
        searchFlag = flag
        if !refreshing, !isSearching { isSearching = true }
        LibrarySearchService.shared.search(
            needle, section: section, filter: filter, sort: sort,
            startOfDay: Calendar.current.startOfDay(for: Date()),
            cancelled: flag, refreshing: refreshing
        ) { [weak self] matches in
            guard let self, self.isActive, self.searchFlag === flag else { return }
            self.searchFlag = nil
            if self.searchUnavailable != (matches == nil) { self.searchUnavailable = matches == nil }
            self.setVisible(matches ?? [])
            if self.isSearching { self.isSearching = false }
        }
    }

    private func refreshVisible(changedScope: Bool = false) {
        guard isActive else { return }
        searchFlag?.set()
        searchFlag = nil
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty {
            if changedScope { setVisible([]) }
            guard hasLoaded else {
                if !isSearching { isSearching = true }
                return
            }
            search(needle, refreshing: false)
            return
        }
        if isSearching { isSearching = false }
        let startOfDay = Calendar.current.startOfDay(for: Date())
        var result = items.filter { item in
            switch section {
            case .all: return true
            case .exports: return false
            case .today: return item.createdAt >= startOfDay
            case .unfiled: return item.folder == nil
            case .folder(let name): return item.folder == name || item.folder?.hasPrefix(name + "/") == true
            }
        }
        if filter != .all {
            result = result.filter { $0.isVideo == (filter == .videos) }
        }
        switch sort {
        case .newest: result.sort { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        case .oldest: result.sort { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        case .largest: result.sort { ($0.bytes, $0.id) > ($1.bytes, $1.id) }
        }
        setVisible(result)
    }

    private func setVisible(_ result: [CaptureItem]) {
        if visible != result {
            visible = result
        }
        guard !selection.isEmpty else { return }
        let remaining = selection.intersection(result.lazy.map(\.id))
        if remaining != selection {
            selection = remaining
        }
    }

    func items(in section: LibrarySection) -> [CaptureItem] {
        switch section {
        case .all: return items
        case .exports: return []
        case .today: return items.filter { Calendar.current.isDateInToday($0.createdAt) }
        case .unfiled: return items.filter { $0.folder == nil }
        case .folder(let name): return itemsUnder(folder: name)
        }
    }

    func itemsUnder(folder: String) -> [CaptureItem] {
        items.filter { $0.folder == folder || $0.folder?.hasPrefix(folder + "/") == true }
    }

    func store(
        temporary: URL,
        pixelScale: CGFloat,
        source: CaptureSource?,
        recognizesText: Bool = true,
        duration: Double? = nil,
        completion: @escaping @MainActor (URL?, CaptureMetadata) -> Void
    ) {
        var metadata = CaptureMetadata(createdAt: Date(), pixelScale: Double(pixelScale), frame: defaultFrame, annotations: [], source: source)
        metadata.duration = duration
        let disk = disk
        let rules = autoOrganize ? rules : nil
        perform({ () -> URL? in
            guard let stored = try? disk.storeCapture(from: temporary, metadata: metadata) else { return nil }
            guard let rules else { return stored }
            return disk.organize(disk.organizePlan(for: [stored], rules: rules)).moved.first?.destination ?? stored
        }, then: { url in
            if recognizesText, duration == nil, let url {
                TextRecognition.schedule(url)
            }
            completion(url, metadata)
            if let url {
                Cloud.shared.didStore(url)
            }
            self.scheduleEconomy(after: LibraryDisk.economyMinimumAge + 30)
        })
    }

    static func importableFiles(in pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier, UTType.movie.identifier]
        ]
        let media = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return media + files.filter(ProjectFile.isProject)
    }

    func openProjects(_ files: [URL]) {
        guard License.shared.requirePro() else { return }
        var imports: [URL] = []
        for file in files {
            guard LibraryDisk.isVideo(file) else {
                imports.append(file)
                continue
            }
            let capture = file.standardizedFileURL
            guard disk.isOwnedCapture(capture) else {
                showToast(L10n.tr("library.toast.recording_unavailable"))
                continue
            }
            RecordingEditorWindow.show(capture: capture)
        }
        guard !imports.isEmpty else { return }
        importMedia(imports.map { ($0, $0.deletingPathExtension().lastPathComponent) }, to: nil, opening: true)
    }

    func importMedia(from pasteboard: NSPasteboard, to target: LibrarySection? = nil) {
        let files = Self.importableFiles(in: pasteboard)
        let pastedType = [NSPasteboard.PasteboardType.png, .tiff].first { pasteboard.data(forType: $0) != nil }
        guard !files.isEmpty || pastedType != nil, License.shared.requirePro() else { return }
        guard files.isEmpty else { return importMedia(files.map { ($0, $0.deletingPathExtension().lastPathComponent) }, to: target) }
        guard let pastedType, let data = pasteboard.data(forType: pastedType) else { return }
        let pasted = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(pastedType == .png ? "png" : "tiff")")
        guard (try? data.write(to: pasted)) != nil else { return }
        importMedia([(pasted, nil)], to: target, removingSources: true)
    }

    private func importMedia(_ sources: [(url: URL, name: String?)], to target: LibrarySection?, removingSources: Bool = false, opening: Bool = false) {
        var folder: String?
        if case .folder(let name) = target ?? section {
            folder = name
        }
        let disk = disk
        let frame = defaultFrame
        let total = Double(sources.count)
        let reports = sources.count > 1 || sources.contains { LibraryDisk.isImportableVideo($0.url) || ProjectFile.isProject($0.url) }
        let report: (Double) -> Void = { [weak self] progress in
            guard reports else { return }
            DispatchQueue.main.async { self?.showProgress("library.toast.importing", progress) }
        }
        perform({ () -> [URL] in
            report(0)
            let stored = sources.enumerated().compactMap { index, source in
                disk.importMedia(from: source.url, named: source.name, toFolder: folder, frame: frame) { part in
                    report((Double(index) + part) / total)
                }
            }
            if removingSources {
                sources.forEach { try? FileManager.default.removeItem(at: $0.url) }
            }
            return stored
        }, then: { [weak self] stored in
            if opening {
                stored.prefix(8).forEach(RecordingEditorWindow.show(capture:))
            }
            for url in stored {
                if !LibraryDisk.isVideo(url) {
                    TextRecognition.schedule(url)
                }
                Cloud.shared.didStore(url)
            }
            self?.scheduleEconomy(after: LibraryDisk.economyMinimumAge + 30)
            let failed = sources.count - stored.count
            guard !stored.isEmpty else {
                self?.showToast(L10n.tr("library.toast.import_failed"))
                return
            }
            let suffix = failed > 0 ? L10n.tr("library.toast.import_failed_suffix", failed) : ""
            self?.showToast(L10n.tr("library.toast.imported", Format.captures(stored.count)) + suffix)
        })
    }

    private func scheduleEconomy(after delay: TimeInterval) {
        economyFlag?.set()
        economyFlag = nil
        guard economyMode else { return }
        let disk = disk
        let flag = CancelFlag()
        economyFlag = flag
        economyQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            var pending: Int64 = 0
            var converted = 0
            let report = {
                let saved = pending
                pending = 0
                DispatchQueue.main.async { self?.addEconomySavings(saved) }
            }
            guard !flag.isSet else { return }
            for item in disk.scan(cache: ScanCache()).items where !item.isVideo {
                guard !flag.isSet else { break }
                let saved = autoreleasepool { disk.economize(item.url) }
                guard saved > 0 else { continue }
                pending += saved
                converted += 1
                if converted % 25 == 0 { report() }
            }
            if pending > 0 { report() }
        }
    }

    private func addEconomySavings(_ bytes: Int64) {
        economySavedBytes += bytes
        persistSettings()
        rescan()
    }

    func save(_ metadata: CaptureMetadata, at capture: URL) {
        let disk = disk
        perform({
            try? disk.updateEdits(
                frame: metadata.frame, annotations: metadata.annotations, composition: metadata.composition, fallback: metadata, at: capture
            )
        }, then: { _ in })
    }

    func setCloudLink(_ link: CloudLink?, at capture: URL) {
        let disk = disk
        let scanCache = scanCache
        perform({
            disk.storeCloud(link, at: capture)
            scanCache.entries[capture.path] = nil
        }, then: { _ in })
    }

    func open(_ items: [CaptureItem]) {
        guard !items.isEmpty else { return }
        onOpen?(Array(items.prefix(8)))
    }

    func createFolder(named name: String, moving: [CaptureItem]) {
        let disk = disk
        let urls = moving.map(\.url)
        let onlyVideos = !moving.isEmpty && moving.allSatisfy(\.isVideo)
        perform({ () -> (String?, [Relocation]) in
            guard let folder = try? disk.createFolder(named: name, video: onlyVideos) else { return (nil, []) }
            return (folder, urls.compactMap { try? disk.moveCapture($0, toFolder: folder) })
        }, then: { [weak self] folder, moved in
            guard let self else { return }
            guard let folder else {
                showToast(L10n.tr("library.toast.create_folder_failed"))
                return
            }
            onRelocated?(moved)
            if !urls.isEmpty {
                showToast(L10n.tr("library.toast.moved_to", Format.captures(moved.count), folder), undo: moved)
            }
        })
    }

    func renameFolder(_ folder: String, to name: String) {
        let disk = disk
        perform({ try? disk.renameFolder(folder, to: name) }, afterScan: true, then: { [weak self] result in
            guard let self else { return }
            guard let result else {
                showToast(L10n.tr("library.toast.rename_folder_failed"))
                return
            }
            if !result.relocations.isEmpty {
                onRelocated?(result.relocations)
                if !folders.contains(result.name) {
                    folderInfos = folderInfos.map { $0.path == folder ? FolderInfo(path: result.name, marker: $0.marker) : $0 }
                }
                if section == .folder(folder) {
                    section = .folder(result.name)
                }
            }
        })
    }

    func move(_ moving: [CaptureItem], to folder: String?) {
        let urls = moving.filter { $0.folder != folder }.map(\.url)
        guard !urls.isEmpty else { return }
        let disk = disk
        let moved = Set(urls.map(\.path))
        if section == .unfiled {
            setItems(items.filter { !moved.contains($0.id) }) { !moved.contains($0) }
        }
        perform({ (urls.compactMap { try? disk.moveCapture($0, toFolder: folder) }, disk.trashEmptyAppFolders()) }, then: { [weak self] relocations, emptied in
            guard let self else { return }
            onRelocated?(relocations)
            let failed = urls.count - relocations.count
            let suffix = failed > 0 ? L10n.tr("library.toast.move_failed_suffix", failed) : ""
            showToast(L10n.tr("library.toast.moved_to", Format.captures(relocations.count), folder ?? L10n.tr("library.section.unfiled")) + suffix, undo: relocations + emptied)
        })
    }

    func moveDragged(to section: LibrarySection) {
        let ids = Set(draggingIDs)
        let moving = items.filter { ids.contains($0.id) }
        switch section {
        case .unfiled: move(moving, to: nil)
        case .folder(let name): move(moving, to: name)
        case .all, .today, .exports: break
        }
    }

    func requestTrash(_ targets: [CaptureItem], title: String) {
        guard !targets.isEmpty else {
            showToast(L10n.tr("library.toast.nothing_to_delete"))
            return
        }
        dialog = .confirmTrash(title, targets)
    }

    func requestCleanup(olderThanDays days: Int) {
        let limit = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? .distantPast
        requestTrash(items.filter { $0.createdAt < limit }, title: L10n.tr("library.cleanup.older_than_title", days))
    }

    func trashExports(_ files: [ExportedFile]) {
        let disk = disk
        perform({ files.compactMap { try? disk.trashExport($0) } }, then: { [weak self] moves in
            let failed = files.count - moves.count
            let message = moves.isEmpty ? L10n.tr("exports.trash_failed") :
                moves.count == 1 ? L10n.tr("exports.trashed") : L10n.tr("exports.trashed_many", moves.count)
            let suffix = failed > 0 && !moves.isEmpty ? L10n.tr("library.toast.trash_failed_suffix", failed) : ""
            self?.showToast(message + suffix, undo: moves)
        })
    }

    func trash(_ targets: [CaptureItem]) {
        let urls = targets.map(\.url)
        let removed = Set(urls.map(\.path))
        onWillRemove?(urls)
        setItems(items.filter { !removed.contains($0.id) }) { !removed.contains($0) }
        let disk = disk
        perform({ (urls.compactMap { try? disk.trashCapture($0) }, disk.trashEmptyAppFolders()) }, then: { [weak self] relocations, emptied in
            let failed = urls.count - relocations.count
            let suffix = failed > 0 ? L10n.tr("library.toast.trash_failed_suffix", failed) : ""
            self?.showToast(L10n.tr("library.toast.trashed", Format.captures(relocations.count)) + suffix, undo: relocations + emptied)
        })
    }

    func deleteFolder(_ folder: String, trashingCaptures: Bool) {
        let targets = itemsUnder(folder: folder)
        let subfolders = folders.filter { $0.hasPrefix(folder + "/") }
        let urls = targets.map(\.url)
        if trashingCaptures {
            onWillRemove?(urls)
        }
        let disk = disk
        perform({ () -> (done: [Relocation], nested: [Relocation], folder: [Relocation]) in
            let done = urls.compactMap { trashingCaptures ? try? disk.trashCapture($0) : try? disk.moveCapture($0, toFolder: nil, byUser: false) }
            let nested = subfolders.flatMap { disk.trashFolderIfEmpty($0) }
            return (done, nested, disk.trashFolderIfEmpty(folder))
        }, then: { [weak self] result in
            guard let self else { return }
            if !trashingCaptures {
                onRelocated?(result.done)
            }
            let undo = result.done + result.nested + result.folder
            let count = Format.captures(result.done.count)
            let deleted = trashingCaptures ? L10n.tr("library.toast.folder_deleted_trashed", count) : L10n.tr("library.toast.folder_deleted_unfiled", count)
            if !result.folder.isEmpty {
                showToast(urls.isEmpty ? L10n.tr("library.toast.folder_trashed", folder) : deleted, undo: undo)
            } else {
                showToast(L10n.tr("library.toast.folder_kept", folder), undo: undo)
            }
        })
    }

    func undoLast() {
        guard !undoable.isEmpty else { return }
        let relocations = Array(undoable.reversed())
        let createdFolders = Array(undoableCreatedFolders.reversed())
        undoable = []
        undoableCreatedFolders = []
        dismissToast()
        let disk = disk
        perform({ () -> [Relocation] in
            let restored = relocations.compactMap { try? disk.restore($0) }
            createdFolders.forEach { _ = disk.trashFolderIfEmpty($0) }
            return restored
        }, then: { [weak self] restored in
            guard let self else { return }
            onRelocated?(restored)
            let failed = relocations.count - restored.count
            showToast(failed == 0 ? L10n.tr("library.toast.undone") : L10n.tr("library.toast.restore_failed", failed, relocations.count))
        })
    }

    func applyBackground(_ background: BackgroundStyle, to targets: [URL]) {
        let urls = targets.filter { !LibraryDisk.isVideo($0) }
        guard !urls.isEmpty else { return }
        jobFlag?.set()
        let flag = CancelFlag()
        jobFlag = flag
        let disk = disk
        let frame = defaultFrame
        let total = urls.count
        onBackgroundChanged?(urls, background)
        withAnimation(Theme.spring) { job = total > 1 ? BackgroundJob(done: 0, total: total) : nil }
        jobQueue.async { [weak self] in
            var failed = 0
            for (index, url) in urls.enumerated() {
                if flag.isSet { break }
                autoreleasepool {
                    var metadata = disk.metadataOrDefault(at: url, defaultFrame: frame)
                    metadata.frame.background = background
                    if (try? disk.writeMetadata(metadata, at: url)) == nil {
                        failed += 1
                    } else {
                        disk.renderThumbnail(for: url, defaultFrame: frame)
                    }
                }
                if total > 1, index % 5 == 4 {
                    DispatchQueue.main.async {
                        if self?.jobFlag === flag { self?.job?.done = index + 1 }
                    }
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if self.jobFlag === flag {
                    self.jobFlag = nil
                    withAnimation(Theme.spring) { self.job = nil }
                }
                self.rescan()
                if failed > 0 {
                    self.showToast(L10n.tr("library.toast.background_failed", Format.captures(failed)))
                }
            }
        }
    }

    func cancelBackgroundJob() {
        jobFlag?.set()
    }

    func export(_ targets: [CaptureItem], then: @escaping @MainActor ([(name: String, data: Data)]) -> Void) {
        let frame = defaultFrame
        let disk = disk
        let sources = targets.map { (name: $0.name, url: $0.url) }
        DispatchQueue.global(qos: .userInitiated).async {
            var rendered: [(name: String, data: Data)] = []
            for source in sources {
                autoreleasepool {
                    if let scene = disk.scene(for: source.url, defaultFrame: frame), let data = Renderer.renderPNG(scene) {
                        rendered.append((source.name, data))
                    }
                }
            }
            DispatchQueue.main.async { then(rendered) }
        }
    }

    func copy(_ targets: [CaptureItem]) {
        guard !targets.isEmpty else { return }
        let videos = targets.filter(\.isVideo)
        export(targets.filter { !$0.isVideo }) { [weak self] rendered in
            guard let self else { return }
            Task {
                let files = await self.deliver(videos)
                let copied: Bool
                if videos.isEmpty, rendered.count == 1 {
                    copied = Exporter.copyImage(rendered[0].data)
                } else {
                    let urls = rendered.compactMap { Exporter.temporaryFile($0.data, name: $0.name) }
                        + files.compactMap { Exporter.namedFile($0.file, name: $0.name) }
                    copied = !urls.isEmpty && Exporter.copyFiles(urls)
                }
                let count = rendered.count + files.count
                self.showToast(copied ? L10n.tr("library.toast.copied", Format.captures(count)) : L10n.tr("library.toast.copy_failed"))
            }
        }
    }

    func saveToDesktop(_ targets: [CaptureItem]) {
        guard !targets.isEmpty else { return }
        if targets.count == 1, targets[0].isVideo, RecordingSettingsPane.isAvailable {
            RecordingExportPresenter.shared.present(targets[0].url)
            return
        }
        let videos = targets.filter(\.isVideo)
        let onlyVideos = videos.count == targets.count
        export(targets.filter { !$0.isVideo }) { [weak self] rendered in
            guard let self else { return }
            Task {
                let files = await self.deliver(videos)
                let saved = rendered.compactMap { Exporter.saveToDesktop($0.data, name: $0.name) }
                    + files.compactMap { onlyVideos ? Exporter.copyToRecordings($0.file, name: $0.name) : Exporter.copyToDesktop($0.file, name: $0.name) }
                guard let first = saved.first else {
                    self.showToast(L10n.tr("library.toast.save_failed"))
                    return
                }
                let count = Format.captures(saved.count)
                self.showToast(onlyVideos
                    ? L10n.tr("library.toast.saved_in", count, first.deletingLastPathComponent().lastPathComponent)
                    : L10n.tr("library.toast.saved_desktop", count))
            }
        }
    }

    static func saveAction(for items: [CaptureItem]) -> (symbol: String, title: String) {
        guard items.allSatisfy(\.isVideo) else { return ("square.and.arrow.down", L10n.tr("library.action.save_desktop")) }
        return items.count == 1
            ? ("square.and.arrow.up", L10n.tr("library.action.export"))
            : ("square.and.arrow.down", L10n.tr("library.action.save_video"))
    }

    private func deliver(_ videos: [CaptureItem]) async -> [(name: String, file: URL)] {
        var files: [(name: String, file: URL)] = []
        for video in videos {
            if let file = try? await RecordingDelivery.shared.rendered(video.url, progress: { [weak self] in self?.showPreparing($0) }) {
                files.append((video.name, file))
            }
        }
        return files
    }

    func showPreparing(_ progress: Double) {
        showProgress("video.preparing_progress", progress)
    }

    func showProgress(_ key: String, _ progress: Double) {
        let message = L10n.tr(key, Int((min(1, max(0, progress)) * 100).rounded()))
        guard toast?.message != message else { return }
        toastTask?.cancel()
        if toast == nil {
            withAnimation(Theme.spring) { toast = LibraryToast(message: message, canUndo: false) }
        } else {
            toast = LibraryToast(message: message, canUndo: false)
        }
    }

    func dragFile(for item: CaptureItem) -> URL? {
        if item.isVideo { return RecordingDelivery.shared.freshDeliverable(item.url, name: item.name) }
        guard let scene = disk.scene(for: item.url, defaultFrame: defaultFrame), let data = Renderer.renderPNG(scene) else { return nil }
        return Exporter.temporaryFile(data, name: item.name)
    }

    func dragWriter(for item: CaptureItem) -> NSPasteboardWriting {
        guard item.isVideo, RecordingRender.freshExport(in: item.url) == nil else {
            let pasteboardItem = NSPasteboardItem()
            pasteboardItem.setString(item.id, forType: .scrunnyCapture)
            pasteboardItem.setDataProvider(DragFileProvider(item: item), forTypes: [.fileURL])
            return pasteboardItem
        }
        return RecordingPromiseProvider(
            capture: item.url,
            name: item.name,
            extra: [.scrunnyCapture: item.id],
            onProgress: { [weak self] in self?.showPreparing($0) },
            onFinish: { [weak self] ok in
                if ok {
                    self?.dismissToast()
                } else {
                    self?.showToast(L10n.tr("video.error.export"))
                }
            }
        )
    }

    func revealInFinder(_ targets: [CaptureItem]) {
        NSWorkspace.shared.activateFileViewerSelecting(targets.map { $0.isVideo ? $0.url : LibraryDisk.original(in: $0.url) })
    }

    func setDefaultFrame(_ frame: FrameSettings) {
        guard frame != defaultFrame else { return }
        defaultFrame = frame
        persistSettings()
    }

    func addCustomBackground(_ background: BackgroundStyle) {
        withAnimation(Theme.spring) { customBackgrounds.append(background) }
        persistSettings()
    }

    func removeCustomBackground(_ background: BackgroundStyle) {
        withAnimation(Theme.spring) { customBackgrounds.removeAll { $0.id == background.id } }
        persistSettings()
    }

    func importBackgroundImage(from url: URL) -> BackgroundStyle? {
        guard let file = try? disk.importBackgroundImage(from: url) else { return nil }
        let background = BackgroundStyle.custom(name: url.deletingPathExtension().lastPathComponent, hexColors: [], imageFile: file)
        addCustomBackground(background)
        return background
    }

    func importSticker(from url: URL) -> String? {
        guard let file = try? disk.importSticker(from: url) else { return nil }
        withAnimation(Theme.spring) { customStickers.append(file) }
        persistSettings()
        return file
    }

    func removeCustomSticker(_ file: String) {
        withAnimation(Theme.spring) { customStickers.removeAll { $0 == file } }
        persistSettings()
    }

    private func persistSettings() {
        let settings = LibrarySettings(defaultFrame: defaultFrame, customBackgrounds: customBackgrounds, autoOrganize: autoOrganize,
            rules: rules,
            afterCapture: afterCapture, copiesOriginal: copiesOriginal, customStickers: customStickers,
            economyMode: economyMode, economySavedBytes: economySavedBytes)
        let disk = disk
        queue.async { try? disk.writeSettings(settings) }
    }

    func setAutoOrganize(_ enabled: Bool) {
        autoOrganize = enabled
        persistSettings()
    }

    func setRules(_ newRules: [OrganizeRule]) {
        rules = newRules
        persistSettings()
    }

    func setFolderColor(_ color: UInt32?, folder: String) {
        let disk = disk
        perform({ disk.setFolderColor(color, folder: folder) }, then: { _ in })
    }

    func requestOrganize() {
        let disk = disk
        let rules = rules
        let captures = items(in: .unfiled).map(\.url)
        queue.async {
            let plan = disk.organizePlan(for: captures, rules: rules)
            DispatchQueue.main.async {
                if plan.moves.isEmpty {
                    self.showToast(L10n.tr("library.toast.nothing_to_organize"))
                } else {
                    self.present(.organize(plan))
                }
            }
        }
    }

    func organize(_ plan: OrganizePlan) {
        let disk = disk
        perform({ disk.organize(plan) }, then: { [weak self] result in
            guard let self else { return }
            onRelocated?(result.moved)
            showToast(L10n.tr("library.toast.organized", Format.captures(result.moved.count)), undo: result.moved, createdFolders: result.created)
        })
    }

    func showToast(_ message: String, undo: [Relocation] = [], createdFolders: [String] = []) {
        if !undo.isEmpty {
            undoable = undo
            undoableCreatedFolders = createdFolders
        }
        toastTask?.cancel()
        withAnimation(Theme.spring) {
            toast = LibraryToast(message: message, canUndo: !undo.isEmpty)
        }
        let seconds: UInt64 = undo.isEmpty ? 3 : 10
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.dismissToast()
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        withAnimation(Theme.spring) { toast = nil }
    }

    func dismissDialog() {
        withAnimation(Theme.spring) { dialog = nil }
    }

    func present(_ dialog: LibraryDialog) {
        withAnimation(Theme.spring) { self.dialog = dialog }
    }
}
