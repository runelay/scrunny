import Foundation
import Vision

enum TextRecognition {
    private static let queue = DispatchQueue(label: "com.andersonbr.scrunny.ocr", qos: .utility)

    static func schedule(_ capture: URL) {
        queue.async { _ = recognizeAndStore(capture) }
    }

    @discardableResult
    static func recognizeAndStore(_ capture: URL, disk: LibraryDisk = .standard) -> String? {
        autoreleasepool {
            guard let image = ImageLoading.full(LibraryDisk.original(in: capture)) else { return nil }
            let text = recognize(image) ?? ""
            disk.storeText(text, at: capture)
            return text
        }
    }

    static func recognize(_ image: CGImage) -> String? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["pt-BR", "en-US"]
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return nil }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }
}
