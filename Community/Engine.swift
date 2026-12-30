import AppKit
import SwiftUI

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}

enum RecordingMode {
    case area, window, display
}

struct WindowCandidate {
    let id: CGWindowID
    let rect: NSRect
    let source: CaptureSource
}

struct RecordingPick {
    let mode: RecordingMode
    let screen: NSScreen
    let rect: NSRect
    let windowID: CGWindowID?
    let source: CaptureSource?

    static func display(_ screen: NSScreen) -> RecordingPick {
        RecordingPick(mode: .display, screen: screen, rect: screen.frame, windowID: nil, source: nil)
    }
}

@MainActor
enum RecordingSelection {
    static func candidates() async -> [WindowCandidate] { [] }
}

@MainActor
final class RecordingPreferences {
    static let shared = RecordingPreferences()

    var microphone = false
    var systemAudio = false
    var webcam = false
}

@MainActor
final class RecordingController {
    enum Phase {
        case idle, selecting, countdown, recording, stopping
    }

    static let shared = RecordingController()

    let phase = Phase.idle
    let isRecording = false
    let isPaused = false
    let startedAt: Date? = nil
    let elapsed: TimeInterval = 0
    var onPhaseChange: ((Phase) -> Void)?
    var onStored: ((URL) -> Void)?
    var onFailure: ((String) -> Void)?
    var onLibrary: (() -> Void)?
    weak var library: Library?

    func toggle() {
        onPhaseChange?(.idle)
        onFailure?("Screen recording ships only in the official Scrunny build.")
    }

    func start(_ pick: RecordingPick, countdown: Bool = true) async -> Bool { false }
    func stop() async -> URL? { nil }
    func togglePause() {}
}

@MainActor
enum RecordingEditorWindow {
    static let isEditingVideo = false

    static func show(capture: URL) {
        NSWorkspace.shared.open(LibraryDisk.shareableVideo(in: capture))
    }

    static func close(capturesAt paths: Set<String>) {}
    static func relocate(_ relocations: [Relocation]) {}
    static func persistAll() {}
}

@MainActor
final class RecordingExportPresenter {
    static let shared = RecordingExportPresenter()

    func present(_ capture: URL) {}
}

extension View {
    func recordingExportAnchor() -> some View { self }
}

enum ExportFormat {
    case mp4, gif
}

@MainActor
enum RecordingAgent {
    private static let unavailable = AgentError("Video editing ships only in the official Scrunny build.")

    static func describe(_ bundle: URL, transcribe: Bool) async throws -> [String: Any] { throw unavailable }
    static func edit(_ bundle: URL, changes: [String: Any]) async throws -> [String: Any] { throw unavailable }
    static func export(_ bundle: URL) async throws -> [String: Any] { throw unavailable }
    static func frames(_ bundle: URL, times: [Double]?, count: Int, maxSize: Int) async throws -> [(info: [String: Any], image: CGImage)] { throw unavailable }
}

enum ProjectFile {
    static func isProject(_ url: URL) -> Bool { false }
    static func unpack(_ file: URL, into disk: LibraryDisk, progress: (Double) -> Void) throws -> (bundle: URL, scale: Double) {
        throw CocoaError(.featureUnsupported)
    }
}

enum VideoFiles {
    static func firstFrame(_ url: URL, maxPixel: CGFloat, at seconds: Double = 0) -> CGImage? { nil }
    static func duration(_ url: URL) async -> Double? { nil }
}

enum RecordingRender {
    static func freshExport(in capture: URL) -> URL? { nil }
}

@MainActor
final class RecordingDelivery {
    static let shared = RecordingDelivery()

    func rendered(_ capture: URL, progress: ((Double) -> Void)? = nil) async throws -> URL {
        throw CocoaError(.featureUnsupported)
    }

    func deliverable(_ capture: URL, name: String, progress: ((Double) -> Void)? = nil) async throws -> URL {
        throw CocoaError(.featureUnsupported)
    }

    func freshDeliverable(_ capture: URL, name: String) -> URL? { nil }
}

final class RecordingPromiseProvider: NSFilePromiseProvider {
    init(
        capture: URL,
        name: String,
        extra: [NSPasteboard.PasteboardType: String] = [:],
        onProgress: ((Double) -> Void)? = nil,
        onFinish: ((Bool) -> Void)? = nil
    ) {
        super.init()
    }
}

struct RecordingSettingsPane: View {
    static let isAvailable = false

    var body: some View { EmptyView() }
}
