import Foundation
import Vision

enum TextRecognition {
    private static let queue = DispatchQueue(label: "com.andersonbr.scrunny.ocr", qos: .utility)

    static func schedule(_ capture: URL) {
        let disk = LibraryDisk.standard
        queue.async { _ = process(capture, disk: disk) }
    }

    static func whenAvailable(after delay: TimeInterval, then work: @escaping @MainActor () -> Void) {
        queue.asyncAfter(deadline: .now() + delay) {
            DispatchQueue.main.async { work() }
        }
    }

    static func backfill(_ capture: URL, disk: LibraryDisk, cancelled: CancelFlag, completion: @escaping (String?) -> Void) {
        queue.async(qos: .background, flags: .enforceQoS) {
            guard !cancelled.isSet else { return }
            completion(readOrRecognize(capture, disk: disk))
        }
    }

    @discardableResult
    static func recognizeAndStore(_ capture: URL, disk: LibraryDisk = .standard) -> String? {
        queue.sync { process(capture, disk: disk) }
    }

    private static func process(_ capture: URL, disk: LibraryDisk) -> String? {
        if let text = readOrRecognize(capture, disk: disk) {
            LibrarySearchService.shared.updateText(text, at: capture, disk: disk)
            return text
        }
        return nil
    }

    private static func readOrRecognize(_ capture: URL, disk: LibraryDisk) -> String? {
        autoreleasepool {
            guard !LibraryDisk.isVideo(capture), disk.isOwnedCapture(capture) else { return nil }
            if let text = disk.readMetadata(at: capture)?.text { return text }
            let source = LibraryDisk.original(in: capture)
            guard let identity = fileNumber(source), let image = ImageLoading.full(source),
                  let text = recognize(image) else { return nil }
            return Library.diskQueue.sync {
                guard fileNumber(source) == identity else { return nil }
                if let existing = disk.readMetadata(at: capture)?.text { return existing }
                disk.storeText(text, at: capture)
                return text
            }
        }
    }

    private static func fileNumber(_ file: URL) -> NSNumber? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.systemFileNumber] as? NSNumber
    }

    static func recognize(_ image: CGImage) -> String? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["pt-BR", "en-US"]
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil, let results = request.results else { return nil }
        let lines = results.compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }
}
