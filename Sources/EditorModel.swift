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
    let captureSource: CaptureSource?
    var captureURL: URL?

    var annotations: [Annotation] = []
    var composition: Composition
    var draft: Annotation?
    @Published var selectedStickerID: UUID?
    @Published var positionTargetsImage = false
    @Published var sliceCount = 3
    @Published var selectedID: UUID?
    @Published var tool: Tool = .arrow
    @Published private(set) var color: PaletteColor
    @Published private(set) var strokeSize: StrokeSize
    @Published var background: BackgroundStyle
    @Published var padding: Double
    @Published var cornerRadius: Double
    @Published var proportionalPadding: Bool?
    @Published var toast: String?
    @Published var noteFocusRequests = 0

    struct Snapshot {
        let annotations: [Annotation]
        let composition: Composition
    }

    @Published private var undoStack: [Snapshot] = []
    @Published private var redoStack: [Snapshot] = []
    private var toastTask: Task<Void, Never>?
    private var noteEditID: UUID?
    private var savedFrame: FrameSettings
    private var savedAnnotations: [Annotation]
    private var savedComposition: Composition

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
        captureSource = metadata.source
        annotations = metadata.annotations
        background = metadata.frame.background
        padding = metadata.frame.padding
        cornerRadius = metadata.frame.cornerRadius
        proportionalPadding = metadata.frame.proportionalPadding
        savedFrame = metadata.frame
        savedAnnotations = metadata.annotations
        composition = metadata.composition ?? .standard
        savedComposition = metadata.composition ?? .standard
        let defaults = UserDefaults.standard
        color = PaletteColor(rawValue: defaults.string(forKey: Keys.color) ?? "") ?? .red
        strokeSize = StrokeSize(rawValue: defaults.integer(forKey: Keys.strokeSize)) ?? .medium
        if defaults.object(forKey: Keys.strokeSize) == nil {
            strokeSize = .medium
        }
    }

    var frame: FrameSettings {
        FrameSettings(background: background, padding: padding, cornerRadius: cornerRadius, proportionalPadding: proportionalPadding)
    }

    func pendingMetadata() -> CaptureMetadata? {
        guard frame != savedFrame || annotations != savedAnnotations || composition != savedComposition else { return nil }
        savedFrame = frame
        savedAnnotations = annotations
        savedComposition = composition
        return CaptureMetadata(
            createdAt: createdAt,
            pixelScale: Double(pixelScale),
            frame: frame,
            annotations: annotations,
            composition: composition.isStandard ? nil : composition
        )
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var scene: Scene {
        var items = annotations
        if let draft {
            items.append(draft)
        }
        var scene = Scene(
            image: image,
            imageSize: imageSize,
            pixelScale: pixelScale,
            background: background,
            paddingPoints: CGFloat(padding),
            cornerRadiusPoints: CGFloat(cornerRadius),
            annotations: items,
            composition: composition,
            stickerMaxPixel: 1024
        )
        scene.proportionalPadding = proportionalPadding ?? false
        return scene
    }

    var exportScene: Scene? {
        guard let source = captureURL.map(LibraryDisk.original) ?? temporaryURL, let full = ImageLoading.full(source) else { return nil }
        var scene = Scene(
            image: full,
            imageSize: imageSize,
            pixelScale: pixelScale,
            background: background,
            paddingPoints: CGFloat(padding),
            cornerRadiusPoints: CGFloat(cornerRadius),
            annotations: annotations,
            composition: composition
        )
        scene.proportionalPadding = proportionalPadding ?? false
        return scene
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
        if newTool != .position {
            selectedStickerID = nil
            positionTargetsImage = false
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
            if annotation.kind == .text || annotation.kind == .step {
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

    func setSelectedNote(_ note: String) {
        guard let selectedID, let index = annotations.firstIndex(where: { $0.id == selectedID }), annotations[index].note != note else { return }
        if noteEditID != selectedID {
            checkpoint()
            noteEditID = selectedID
        }
        annotations[index].note = note
        objectWillChange.send()
    }

    func checkpoint() {
        noteEditID = nil
        undoStack.append(Snapshot(annotations: annotations, composition: composition))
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
        redoStack.append(Snapshot(annotations: annotations, composition: composition))
        restore(previous)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(Snapshot(annotations: annotations, composition: composition))
        restore(next)
    }

    private func restore(_ snapshot: Snapshot) {
        noteEditID = nil
        annotations = snapshot.annotations
        composition = snapshot.composition
        dropStaleSelection()
        objectWillChange.send()
    }

    func deleteSelected() {
        if let selectedStickerID, composition.stickers.contains(where: { $0.id == selectedStickerID }) {
            checkpoint()
            withAnimation(Theme.spring) {
                composition.stickers.removeAll { $0.id == selectedStickerID }
                self.selectedStickerID = nil
            }
            return
        }
        guard let selectedID, annotations.contains(where: { $0.id == selectedID }) else { return }
        checkpoint()
        annotations.removeAll { $0.id == selectedID }
        self.selectedID = nil
    }

    private func dropStaleSelection() {
        if let selectedID, !annotations.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
        }
        if let selectedStickerID, !composition.stickers.contains(where: { $0.id == selectedStickerID }) {
            self.selectedStickerID = nil
        }
    }

    func topAnnotation(at point: CGPoint, tolerance: CGFloat) -> Annotation? {
        annotations.reversed().first { $0.hitTest(point, tolerance: tolerance) }
    }

    var selectedSticker: Sticker? {
        guard let selectedStickerID else { return nil }
        return composition.stickers.first { $0.id == selectedStickerID }
    }

    func setAspect(_ aspect: CanvasAspect) {
        guard aspect != composition.aspect else { return }
        checkpoint()
        withAnimation(Theme.spring) {
            composition.aspect = aspect
            if aspect == .xCarousel {
                sliceCount = 3
            }
            objectWillChange.send()
        }
    }

    func applyPreset(_ preset: PlacementPreset) {
        let scene = scene
        let target = preset.placement(canvas: scene.canvasSize, fit: scene.fitSize)
        guard target != composition.placement else { return }
        checkpoint()
        composition.placement = target
        objectWillChange.send()
    }

    func resetPlacement() {
        guard composition.placement != .centered else { return }
        checkpoint()
        composition.placement = .centered
        objectWillChange.send()
    }

    func updatePlacement(_ change: (inout Placement) -> Void) {
        change(&composition.placement)
        composition.placement.scale = min(max(composition.placement.scale, Placement.scaleRange.lowerBound), Placement.scaleRange.upperBound)
    }

    func updateSticker(_ id: UUID, _ change: (inout Sticker) -> Void) {
        guard let index = composition.stickers.firstIndex(where: { $0.id == id }) else { return }
        change(&composition.stickers[index])
        composition.stickers[index].size = min(max(composition.stickers[index].size, Sticker.sizeRange.lowerBound), Sticker.sizeRange.upperBound)
    }

    func editSticker(_ change: (inout Sticker) -> Void) {
        guard let selectedStickerID else { return }
        checkpoint()
        updateSticker(selectedStickerID, change)
        objectWillChange.send()
    }

    func addSticker(_ file: String) {
        checkpoint()
        let sticker = Sticker(file: file, x: 0.5, y: 0.5, size: 0.32, front: true)
        withAnimation(Theme.spring) {
            composition.stickers.append(sticker)
            selectTool(.position)
            selectedStickerID = sticker.id
            positionTargetsImage = false
        }
    }

    func moveSelectedSticker(forward: Bool) {
        guard let selectedStickerID, let sticker = selectedSticker else { return }
        checkpoint()
        var ordered = composition.orderedStickers
        guard let index = ordered.firstIndex(where: { $0.id == selectedStickerID }) else { return }
        let sameLayer = ordered.indices.filter { ordered[$0].front == sticker.front }
        let position = sameLayer.firstIndex(of: index) ?? 0
        withAnimation(Theme.spring) {
            if forward {
                if position + 1 < sameLayer.count {
                    ordered.swapAt(index, sameLayer[position + 1])
                } else if !sticker.front {
                    ordered[index].front = true
                    let moved = ordered.remove(at: index)
                    let firstFront = ordered.firstIndex(where: \.front) ?? ordered.count
                    ordered.insert(moved, at: firstFront)
                }
            } else {
                if position > 0 {
                    ordered.swapAt(index, sameLayer[position - 1])
                } else if sticker.front {
                    ordered[index].front = false
                    let moved = ordered.remove(at: index)
                    let firstFront = ordered.firstIndex(where: \.front) ?? ordered.count
                    ordered.insert(moved, at: firstFront)
                }
            }
            composition.stickers = ordered
            objectWillChange.send()
        }
    }

    func toggleSelectedStickerHidden() {
        editSticker { $0.hidden.toggle() }
    }

    func setStickerHidden(_ id: UUID, hidden: Bool) {
        checkpoint()
        withAnimation(Theme.spring) {
            updateSticker(id) { $0.hidden = hidden }
            objectWillChange.send()
        }
    }

    func renderPNG() -> Data? {
        autoreleasepool { exportScene.flatMap(Renderer.renderPNG) }
    }

    func copyToPasteboard() -> Bool {
        guard let data = renderPNG() else { return false }
        return Exporter.copyImage(data)
    }

    func copyForAgent() -> Bool {
        guard let data = renderPNG() else { return false }
        return Exporter.copyImage(data, text: agentFeedback())
    }

    func agentFeedback() -> String {
        let title = [captureSource?.windowAppName ?? captureSource?.appName, captureSource?.windowTitle]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " — ")
        var lines = ["## Feedback: \(title.isEmpty ? "Scrunny" : title)"]
        if let original = captureURL.map(LibraryDisk.original) ?? temporaryURL {
            lines.append("Image: \(original.path) (\(Int(imageSize.width))×\(Int(imageSize.height)) px)")
        }
        lines.append("")
        let steps = annotations.filter { $0.kind == .step }.sorted { (Int($0.text) ?? 0) < (Int($1.text) ?? 0) }
        for step in steps {
            let note = step.note.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append("\(step.text). (\(Int(step.start.x.rounded())), \(Int(step.start.y.rounded()))) \(note.isEmpty ? "(no comment)" : note)")
        }
        return lines.joined(separator: "\n")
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

    func renderFullImage() -> CGImage? {
        autoreleasepool { exportScene.flatMap { Renderer.renderImage($0) } }
    }

    static func folderName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "Scrunny \(formatter.string(from: Date()))"
    }

    func exportSlices(into parent: URL? = nil) -> SliceExport? {
        guard let image = renderFullImage() else { return nil }
        let desktop = parent ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        let folder = LibraryDisk.uniqueURL(in: desktop, base: EditorModel.folderName(), ext: "")
        let files = Slicer.write(image, count: sliceCount, into: folder)
        guard files.count == sliceCount else { return nil }
        return SliceExport(folder: folder, files: files)
    }

    func writeDragSlices() -> [URL] {
        Exporter.purgeTemporaryFiles(olderThan: 3600)
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScrunnyDrag", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        return exportSlices(into: parent)?.files ?? []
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
