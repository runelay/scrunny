import Foundation

final class LibrarySearchService: @unchecked Sendable {
    static let shared = LibrarySearchService(disk: .standard)

    private let disk: LibraryDisk
    private let queue = DispatchQueue(label: "com.andersonbr.scrunny.search", qos: .utility)
    private var index: LibrarySearchIndex?
    private var itemsByID: [String: CaptureItem] = [:]
    private var pending: Set<String> = []
    private var backlog: [URL] = []
    private var progress: (@MainActor (Int, Bool) -> Void)?

    init(disk: LibraryDisk) {
        self.disk = disk
    }

    func synchronize(_ items: [CaptureItem], cancelled: CancelFlag, progress: @escaping @MainActor (Int, Bool) -> Void) {
        queue.async {
            guard !cancelled.isSet else { return }
            self.progress = progress
            do {
                let index = self.index ?? LibrarySearchIndex(root: self.disk.root)
                let missing = try index.synchronize(items, disk: self.disk)
                guard !cancelled.isSet else { return }
                self.index = index
                self.itemsByID = Dictionary(items.lazy.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
                self.pending = Set(missing.map(\.path))
                self.backlog = missing.reversed()
                self.report()
                self.scheduleNext(cancelled)
            } catch {
                self.invalidate()
            }
        }
    }

    func deactivate() {
        queue.async {
            self.progress = nil
            self.invalidate()
        }
    }

    func search(
        _ query: String, section: LibrarySection, filter: MediaFilter, sort: SortOrder,
        startOfDay: Date, cancelled: CancelFlag, refreshing: Bool,
        completion: @escaping @MainActor ([CaptureItem]?) -> Void
    ) {
        queue.asyncAfter(deadline: .now() + .milliseconds(refreshing ? 160 : 1)) {
            guard !cancelled.isSet else { return }
            let ids = try? self.index?.search(query, section: section, filter: filter, sort: sort, startOfDay: startOfDay)
            guard !cancelled.isSet else { return }
            let result = ids?.compactMap { self.itemsByID[$0] }
            DispatchQueue.main.async {
                guard !cancelled.isSet else { return }
                completion(result)
            }
        }
    }

    func updateText(_ text: String, at url: URL, disk: LibraryDisk) {
        guard disk.root == self.disk.root else { return }
        queue.async { self.update(text, at: url) }
    }

    private func update(_ text: String?, at url: URL) {
        guard let index, itemsByID[url.path] != nil else { return }
        do {
            if let text { try index.updateText(text, at: url) }
            if pending.remove(url.path) != nil || text != nil {
                report()
            }
        } catch {
            invalidate()
        }
    }

    private func invalidate() {
        index = nil
        itemsByID = [:]
        backlog = []
        pending = []
        report()
    }

    private func report() {
        guard let progress else { return }
        let count = pending.count
        let failed = index == nil
        DispatchQueue.main.async { progress(count, failed) }
    }

    private func scheduleNext(_ cancelled: CancelFlag, after delay: TimeInterval = 0.35) {
        guard !cancelled.isSet, !pending.isEmpty else { return }
        TextRecognition.whenAvailable(after: delay) {
            guard !cancelled.isSet else { return }
            let paused = Self.shouldPause
            self.queue.async {
                guard !cancelled.isSet else { return }
                if paused {
                    self.scheduleNext(cancelled, after: 2)
                    return
                }
                while let url = self.backlog.popLast() {
                    guard self.pending.contains(url.path) else { continue }
                    TextRecognition.backfill(url, disk: self.disk, cancelled: cancelled) { text in
                        self.queue.async {
                            self.update(text, at: url)
                            self.scheduleNext(cancelled)
                        }
                    }
                    break
                }
            }
        }
    }

    @MainActor
    private static var shouldPause: Bool {
        if RecordingController.shared.phase != .idle { return true }
        #if canImport(ScrunnyCore)
        if RecordingDelivery.shared.isBusy { return true }
        #endif
        let thermal = ProcessInfo.processInfo.thermalState
        return thermal == .serious || thermal == .critical
    }
}
