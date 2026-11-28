import Foundation

final class ScreenCapture {
    private(set) var isRunning = false

    func start(completion: @escaping @MainActor (URL?) -> Void) {
        guard !isRunning else { return }
        isRunning = true
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("scrunny-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", url.path]
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.isRunning = false
                completion(FileManager.default.fileExists(atPath: url.path) ? url : nil)
            }
        }
        do {
            try process.run()
        } catch {
            isRunning = false
            DispatchQueue.main.async { completion(nil) }
        }
    }
}
