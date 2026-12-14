import AVFoundation
import CoreGraphics
import Foundation
import Vision

struct FaceTrack: Codable, Equatable {
    static let zoom = 1.22

    var step: Double
    var xs: [Double]
    var ys: [Double]

    func point(at time: Double) -> CGPoint? {
        guard step > 0, !xs.isEmpty, xs.count == ys.count else { return nil }
        let position = min(max(0, time / step), Double(xs.count - 1))
        let index = Int(position)
        let next = min(index + 1, xs.count - 1)
        let fraction = position - Double(index)
        return CGPoint(x: xs[index] + (xs[next] - xs[index]) * fraction, y: ys[index] + (ys[next] - ys[index]) * fraction)
    }

    static func smoothed(_ values: [Double], factor: Double) -> [Double] {
        guard var state = values.first else { return [] }
        var forward: [Double] = []
        forward.reserveCapacity(values.count)
        for value in values {
            state += (value - state) * factor
            forward.append(state)
        }
        var result = forward
        state = forward[forward.count - 1]
        for index in forward.indices.reversed() {
            state += (forward[index] - state) * factor
            result[index] = state
        }
        return result
    }
}

enum FaceTracker {
    private static let lock = NSLock()
    private static var ready: [String: FaceTrack] = [:]
    private static let step = 0.5
    private static let limit = 4000

    private static func key(_ url: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]), let size = values.fileSize else { return nil }
        let stamp = Int(values.contentModificationDate?.timeIntervalSince1970 ?? 0)
        return "\(url.path)|\(size)|\(stamp)"
    }

    private static func store(for key: String) -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        var hash: UInt64 = 1469598103934665603
        for byte in key.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1099511628211
        }
        return caches.appendingPathComponent("Scrunny/FaceTracks/\(String(hash, radix: 16)).json")
    }

    static func cached(_ url: URL) -> FaceTrack? {
        guard let key = key(url) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return ready[key]
    }

    static func load(_ url: URL) async -> FaceTrack? {
        guard let key = key(url) else { return nil }
        if let hit = cached(url) { return hit }
        let made = await Task.detached(priority: .utility) { () -> FaceTrack? in
            let file = store(for: key)
            if let file, let data = try? Data(contentsOf: file), let stored = try? JSONDecoder().decode(FaceTrack.self, from: data), stored.xs.count == stored.ys.count {
                return stored
            }
            guard let track = detect(url) else { return nil }
            if let file, let data = try? JSONEncoder().encode(track) {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
            return track
        }.value
        guard let made else { return nil }
        remember(made, for: key)
        return made
    }

    private static func remember(_ track: FaceTrack, for key: String) {
        lock.lock()
        ready[key] = track
        lock.unlock()
    }

    private static func detect(_ url: URL) -> FaceTrack? {
        let asset = AVURLAsset(url: url)
        let duration = asset.duration.seconds
        guard duration.isFinite, duration > 0 else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        generator.requestedTimeToleranceBefore = CMTime(seconds: step / 2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: step / 2, preferredTimescale: 600)
        let interval = max(step, duration / Double(limit))
        let count = max(1, Int(duration / interval) + 1)
        var xs: [Double] = []
        var ys: [Double] = []
        var last = CGPoint(x: 0.5, y: 0.5)
        var found = false
        for index in 0..<count {
            let time = CMTime(seconds: min(duration, Double(index) * interval), preferredTimescale: 600)
            if let image = try? generator.copyCGImage(at: time, actualTime: nil) {
                let request = VNDetectFaceRectanglesRequest()
                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                if (try? handler.perform([request])) != nil,
                   let face = request.results?.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }) {
                    last = CGPoint(x: face.boundingBox.midX, y: face.boundingBox.midY)
                    if !found {
                        found = true
                        xs = xs.map { _ in Double(last.x) }
                        ys = ys.map { _ in Double(last.y) }
                    }
                }
            }
            xs.append(Double(last.x))
            ys.append(Double(last.y))
        }
        guard found else { return nil }
        let factor = min(1, interval / 0.9)
        return FaceTrack(step: interval, xs: FaceTrack.smoothed(xs, factor: factor), ys: FaceTrack.smoothed(ys, factor: factor))
    }
}
