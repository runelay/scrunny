import CoreImage
import Foundation
import Vision

enum PersonMask {
    private static let lock = NSLock()
    private static let context = CIContext(options: [.name: "ScrunnyPersonMask", .workingColorSpace: NSNull()])
    private static var cache: [Int: CVPixelBuffer] = [:]
    private static var order: [Int] = []
    private static var previous: (time: Double, accurate: Bool, buffer: CVPixelBuffer)?

    static func mask(for image: CIImage, time: Double, accurate: Bool) -> CIImage? {
        let extent = image.extent
        guard extent.width > 8, extent.height > 8, !extent.isInfinite, time.isFinite else { return nil }
        lock.lock()
        defer { lock.unlock() }
        let key = Int((time * 1000).rounded()) * 2 + (accurate ? 1 : 0)
        let buffer: CVPixelBuffer
        if let hit = cache[key] {
            buffer = hit
        } else {
            guard let made = segment(image, time: time, accurate: accurate) else { return nil }
            cache[key] = made
            order.append(key)
            if order.count > 240 {
                cache[order.removeFirst()] = nil
            }
            buffer = made
        }
        let mask = CIImage(cvPixelBuffer: buffer)
        guard mask.extent.width > 0, mask.extent.height > 0 else { return nil }
        return mask
            .transformed(by: CGAffineTransform(scaleX: extent.width / mask.extent.width, y: extent.height / mask.extent.height))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
    }

    private static func segment(_ image: CIImage, time: Double, accurate: Bool) -> CVPixelBuffer? {
        let extent = image.extent
        let side = accurate ? 768.0 : 384.0
        let scale = min(1, side / Double(max(extent.width, extent.height)))
        let small = image
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = accurate ? .accurate : .fast
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let handler = VNImageRequestHandler(ciImage: small, options: [:])
        guard (try? handler.perform([request])) != nil, let fresh = request.results?.first?.pixelBuffer else { return nil }
        var result = fresh
        if let previous, previous.accurate == accurate, abs(time - previous.time) < 0.2, abs(time - previous.time) > 0.0005,
           CVPixelBufferGetWidth(previous.buffer) == CVPixelBufferGetWidth(fresh),
           CVPixelBufferGetHeight(previous.buffer) == CVPixelBufferGetHeight(fresh) {
            let mixed = CIImage(cvPixelBuffer: previous.buffer).applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: CIImage(cvPixelBuffer: fresh),
                kCIInputTimeKey: 0.65
            ])
            var target: CVPixelBuffer?
            CVPixelBufferCreate(
                kCFAllocatorDefault, CVPixelBufferGetWidth(fresh), CVPixelBufferGetHeight(fresh), kCVPixelFormatType_OneComponent8,
                [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &target
            )
            if let target {
                context.render(mixed, to: target)
                result = target
            }
        }
        previous = (time, accurate, result)
        return result
    }
}
