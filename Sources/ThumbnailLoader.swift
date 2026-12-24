import AppKit

final class ThumbnailLoader: @unchecked Sendable {
    static let shared = ThumbnailLoader()

    final class Request {
        private let lock = NSLock()
        private var cancelled = false

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        func cancel() {
            lock.lock()
            cancelled = true
            lock.unlock()
        }
    }

    private final class Box {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = max(2, ProcessInfo.processInfo.activeProcessorCount / 2)
        queue.qualityOfService = .userInitiated
        return queue
    }()

    func clear() {
        cache.removeAllObjects()
    }

    func cached(_ item: CaptureItem) -> CGImage? {
        cache.object(forKey: item.thumbnailKey as NSString)?.image
    }

    @MainActor
    func image(for item: CaptureItem, defaultFrame: FrameSettings) async -> CGImage? {
        await withCheckedContinuation { continuation in
            _ = load(item, defaultFrame: defaultFrame) { continuation.resume(returning: $0) }
        }
    }

    func load(_ item: CaptureItem, defaultFrame: FrameSettings, completion: @escaping @MainActor (CGImage?) -> Void) -> Request {
        let request = Request()
        let disk = LibraryDisk.standard
        queue.addOperation {
            guard !request.isCancelled else { return }
            let image = autoreleasepool {
                disk.freshThumbnail(for: item.url) ?? disk.renderThumbnail(for: item.url, defaultFrame: defaultFrame)
            }
            if let image {
                self.cache.setObject(Box(image), forKey: item.thumbnailKey as NSString, cost: image.bytesPerRow * image.height)
            }
            DispatchQueue.main.async {
                guard !request.isCancelled else { return }
                completion(image)
            }
        }
        return request
    }
}
