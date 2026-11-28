import AppKit
import SwiftUI

@MainActor
final class EditorModel: ObservableObject {
    private enum Keys {
        static let color = "color"
        static let strokeSize = "strokeSize"
    }

    let image: CGImage
    let imageSize: CGSize
    let pixelScale: CGFloat
    let temporaryURL: URL?
    let createdAt: Date
    var captureURL: URL?

    var annotations: [Annotation] = []
    var draft: Annotation?
    @Published var selectedID: UUID?
    @Published var tool: Tool = .arrow
    @Published private(set) var color: PaletteColor
    @Published private(set) var strokeSize: StrokeSize
    @Published var background: BackgroundStyle
    @Published var padding: Double
    @Published var cornerRadius: Double
    @Published var toast: String?

    @Published private var undoStack: [[Annotation]] = []
    @Published private var redoStack: [[Annotation]] = []
    private var toastTask: Task<Void, Never>?
    private var savedFrame: FrameSettings
    private var savedAnnotations: [Annotation]

    init?(source: URL, metadata: CaptureMetadata, captureURL: URL?) {
        guard let size = ImageLoading.info(source)?.size else { return nil }
        let screenPixels = NSScreen.screens.map { max($0.frame.width, $0.frame.height) * $0.backingScaleFactor }.max() ?? 2880
        guard let preview = ImageLoading.downsampled(source, maxPixel: Int(min(screenPixels, max(size.width, size.height)))) else { return nil }
        image = preview
        imageSize = size
        temporaryURL = captureURL == nil ? source : nil
        self.captureURL = captureURL
        pixelScale = CGFloat(metadata.pixelScale)
        createdAt = metadata.createdAt
        annotations = metadata.annotations
        background = metadata.frame.background
        padding = metadata.frame.padding
        cornerRadius = metadata.frame.cornerRadius
        savedFrame = metadata.frame
        savedAnnotations = metadata.annotations
        let defaults = UserDefaults.standard
        color = PaletteColor(rawValue: defaults.string(forKey: Keys.color) ?? "") ?? .red
        strokeSize = StrokeSize(rawValue: defaults.integer(forKey: Keys.strokeSize)) ?? .medium
        if defaults.object(forKey: Keys.strokeSize) == nil {
            strokeSize = .medium
        }
    }

    var frame: FrameSettings {
        FrameSettings(background: background, padding: padding, cornerRadius: cornerRadius)
    }

    func pendingMetadata() -> CaptureMetadata? {
        guard frame != savedFrame || annotations != savedAnnotations else { return nil }
        savedFrame = frame
        savedAnnotations = annotations
        return CaptureMetadata(createdAt: createdAt, pixelScale: Double(pixelScale), frame: frame, annotations: annotations)
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var scene: Scene {
        var items = annotations
        if let draft {
            items.append(draft)
        }
        return Scene(
            image: image,
            imageSize: imageSize,
            pixelScale: pixelScale,
            background: background,
            paddingPoints: CGFloat(padding),
            cornerRadiusPoints: CGFloat(cornerRadius),
            annotations: items
        )
    }

    var exportScene: Scene? {
        guard let source = captureURL.map(LibraryDisk.original) ?? temporaryURL, let full = ImageLoading.full(source) else { return nil }
        return Scene(
            image: full,
            imageSize: imageSize,
            pixelScale: pixelScale,
            background: background,
            paddingPoints: CGFloat(padding),
            cornerRadiusPoints: CGFloat(cornerRadius),
            annotations: annotations
        )
    }

    var selectedAnnotation: Annotation? {
        guard let selectedID else { return nil }
        return annotations.first { $0.id == selectedID }
    }

    var currentLineWidth: CGFloat { strokeSize.lineWidth * pixelScale }
    var currentFontSize: CGFloat { strokeSize.fontSize * pixelScale }
    var currentColor: NSColor { color.nsColor }

    func selectTool(_ newTool: Tool) {
        tool = newTool
        if newTool != .select {
            selectedID = nil
        }
    }

    func selectColor(_ newColor: PaletteColor) {
        color = newColor
        UserDefaults.standard.set(newColor.rawValue, forKey: Keys.color)
        updateSelected { $0.color = newColor.nsColor }
    }

    func selectStrokeSize(_ newSize: StrokeSize) {
        strokeSize = newSize
        UserDefaults.standard.set(newSize.rawValue, forKey: Keys.strokeSize)
        updateSelected { annotation in
            if annotation.kind == .text {
                annotation.fontSize = newSize.fontSize * pixelScale
            } else {
                annotation.lineWidth = newSize.lineWidth * pixelScale
            }
        }
    }

    private func updateSelected(_ change: (inout Annotation) -> Void) {
        guard let selectedID, let index = annotations.firstIndex(where: { $0.id == selectedID }) else { return }
        checkpoint()
        change(&annotations[index])
    }

    func checkpoint() {
        undoStack.append(annotations)
        if undoStack.count > 60 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    func add(_ annotation: Annotation) {
        checkpoint()
        annotations.append(annotation)
    }

    func replace(_ annotation: Annotation) {
        guard let index = annotations.firstIndex(where: { $0.id == annotation.id }) else { return }
        annotations[index] = annotation
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = previous
        dropStaleSelection()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        dropStaleSelection()
    }

    func deleteSelected() {
        guard let selectedID, annotations.contains(where: { $0.id == selectedID }) else { return }
        checkpoint()
        annotations.removeAll { $0.id == selectedID }
        self.selectedID = nil
    }

    private func dropStaleSelection() {
        if let selectedID, !annotations.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
        }
    }

    func topAnnotation(at point: CGPoint, tolerance: CGFloat) -> Annotation? {
        annotations.reversed().first { $0.hitTest(point, tolerance: tolerance) }
    }

    func renderPNG() -> Data? {
        autoreleasepool { exportScene.flatMap(Renderer.renderPNG) }
    }

    func copyToPasteboard() -> Bool {
        guard let data = renderPNG() else { return false }
        return Exporter.copyImage(data)
    }

    static func fileName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "Scrunny \(formatter.string(from: Date()))"
    }

    func saveToDesktop() -> URL? {
        guard let data = renderPNG() else { return nil }
        return Exporter.saveToDesktop(data, name: EditorModel.fileName())
    }

    func writeDragFile() -> URL? {
        guard let data = renderPNG() else { return nil }
        return Exporter.temporaryFile(data, name: EditorModel.fileName())
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            toast = message
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self?.toast = nil
            }
        }
    }
}
