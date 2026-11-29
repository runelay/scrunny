import AppKit
import SwiftUI

final class QuickPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class QuickPreviewHost: NSHostingView<QuickPreviewView> {
    var onHover: ((Bool) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.options.contains(.activeAlways) }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHover?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHover?(false)
    }
}

final class QuickPreviewThumbnail: NSView, NSDraggingSource {
    var image: CGImage? {
        didSet { layer?.contents = image }
    }
    var onClick: (() -> Void)?
    var writerForDrag: (() -> NSPasteboardWriting?)?
    var onDragEnded: (() -> Void)?
    private var didDrag = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspect
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) {
        fatalError()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseDown(with event: NSEvent) {
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didDrag, let writer = writerForDrag?() else { return }
        didDrag = true
        let item = NSDraggingItem(pasteboardWriter: writer)
        item.setDraggingFrame(bounds, contents: image.map { NSImage(cgImage: $0, size: bounds.size) })
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        if !didDrag {
            onClick?()
        }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if !operation.isEmpty {
            onDragEnded?()
        }
    }
}

struct QuickPreviewThumbnailRepresentable: NSViewRepresentable {
    let model: QuickPreviewModel

    func makeNSView(context: Context) -> QuickPreviewThumbnail {
        let view = QuickPreviewThumbnail(frame: .zero)
        view.image = model.thumbnail
        view.onClick = { model.onEdit?() }
        view.writerForDrag = { model.dragWriter() }
        view.onDragEnded = { model.onClose?() }
        return view
    }

    func updateNSView(_ nsView: QuickPreviewThumbnail, context: Context) {}
}

@MainActor
final class QuickPreviewModel: ObservableObject {
    let thumbnail: CGImage
    let framed: Data
    let name: String
    let capture: URL?
    let isVideo: Bool
    @Published var isShown = false
    @Published var status = L10n.tr("common.copied")
    @Published private(set) var isPreparing = false
    private(set) var file: URL?
    var onEdit: (() -> Void)?
    var onClose: (() -> Void)?

    init(thumbnail: CGImage, framed: Data, name: String, capture: URL? = nil, isVideo: Bool = false) {
        self.thumbnail = thumbnail
        self.framed = framed
        self.name = name
        self.capture = capture
        self.isVideo = isVideo
        if isVideo {
            status = L10n.tr("video.ready")
        }
    }

    private func renderVideo(then finish: @escaping @MainActor (URL) -> Void) {
        guard isVideo, let capture, !isPreparing else { return }
        if let file {
            finish(file)
            return
        }
        if let fresh = RecordingDelivery.shared.freshDeliverable(capture, name: name) {
            file = fresh
            finish(fresh)
            return
        }
        isPreparing = true
        status = L10n.tr("video.preparing")
        Task {
            do {
                let file = try await RecordingDelivery.shared.deliverable(capture, name: name) { [weak self] value in
                    self?.status = L10n.tr("video.preparing_progress", Int((min(1, max(0, value)) * 100).rounded()))
                }
                self.file = file
                isPreparing = false
                finish(file)
            } catch {
                isPreparing = false
                withAnimation(Theme.spring) { status = L10n.tr("video.error.export") }
            }
        }
    }

    func dragWriter() -> NSPasteboardWriting? {
        if let file { return file as NSURL }
        guard !isVideo else {
            return capture.map { RecordingPromiseProvider(capture: $0, name: name) }
        }
        return Exporter.temporaryFile(framed, name: name).map { $0 as NSURL }
    }

    var thumbnailSize: CGSize {
        let size = CGSize(width: thumbnail.width, height: thumbnail.height)
        let fit = min(212 / size.width, 140 / size.height)
        return CGSize(width: max(60, size.width * fit), height: max(40, size.height * fit))
    }

    func save() {
        if isVideo {
            renderVideo { [weak self] file in
                guard let self else { return }
                let saved = Exporter.copyToDesktop(file, name: name) != nil
                withAnimation(Theme.spring) { self.status = saved ? L10n.tr("preview.saved") : L10n.tr("preview.save_failed") }
            }
            return
        }
        let saved = Exporter.saveToDesktop(framed, name: name) != nil
        withAnimation(Theme.spring) { status = saved ? L10n.tr("preview.saved") : L10n.tr("preview.save_failed") }
    }

    func copyLink() {
        guard let capture else { return }
        Task {
            do {
                try await Cloud.shared.copyLink(for: capture)
                withAnimation(Theme.spring) { status = L10n.tr("cloud.toast.copied") }
            } catch is CancellationError {
            } catch {
                withAnimation(Theme.spring) { status = L10n.tr("cloud.preview.failed") }
            }
        }
    }
}

struct QuickPreviewView: View {
    static let size = CGSize(width: 264, height: 232)

    @ObservedObject var model: QuickPreviewModel
    @ObservedObject private var cloud = Cloud.shared

    private var uploading: Int? {
        model.capture.flatMap { cloud.progress[$0.path] }
    }

    var body: some View {
        VStack(spacing: 8) {
            QuickPreviewThumbnailRepresentable(model: model)
                .frame(width: model.thumbnailSize.width, height: model.thumbnailSize.height)
                .frame(width: 212)
                .help(model.isVideo ? L10n.tr("preview.edit_video") : L10n.tr("preview.edit"))
            HStack(spacing: 2) {
                Image(systemName: uploading != nil ? "icloud.and.arrow.up" : model.isPreparing ? "hourglass" : "checkmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.silverGradient)
                Text(uploading.map { "\($0)%" } ?? model.status)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)
                    .padding(.leading, 4)
                    .help(uploading.map { L10n.tr("cloud.uploading", $0) } ?? model.status)
                Spacer(minLength: 4)
                if Cloud.isAvailable, model.capture != nil {
                    action("link", L10n.tr("cloud.action.copy_link")) { model.copyLink() }
                        .disabled(uploading != nil)
                }
                action("square.and.arrow.down", L10n.tr("preview.save")) { model.save() }
                if model.isVideo {
                    action("wand.and.stars", L10n.tr("preview.edit_video")) { model.onEdit?() }
                } else {
                    action("pencil.and.outline", L10n.tr("preview.edit")) { model.onEdit?() }
                }
                action("xmark", L10n.tr("common.close")) { model.onClose?() }
            }
            .frame(width: 212)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.panel)
                .shadow(color: Theme.shadow, radius: 8, y: 4)
        )
        .offset(x: model.isShown ? 0 : 36)
        .scaleEffect(model.isShown ? 1 : 0.94, anchor: .bottomTrailing)
        .opacity(model.isShown ? 1 : 0)
        .padding(16)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .bottomTrailing)
    }

    private func action(_ symbol: String, _ title: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
        }
        .buttonStyle(ToolButtonStyle(isActive: false))
        .scaleEffect(0.9)
        .help(title)
        .accessibilityLabel(title)
    }
}

@MainActor
final class QuickPreview {
    private var panel: QuickPreviewPanel?
    private var model: QuickPreviewModel?
    private var monitors: [Any] = []
    private var timer: DispatchWorkItem?
    private var deadline = Date()
    private var remaining: TimeInterval = 6

    func show(_ model: QuickPreviewModel, on visible: NSRect) {
        dismiss(animated: false)
        let size = QuickPreviewView.size
        let panel = QuickPreviewPanel(
            contentRect: NSRect(x: visible.maxX - size.width, y: visible.minY, width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let host = QuickPreviewHost(rootView: QuickPreviewView(model: model))
        host.sizingOptions = []
        host.onHover = { [weak self] in self?.setHovered($0) }
        panel.contentView = host
        self.panel = panel
        self.model = model
        model.onClose = { [weak self] in self?.dismiss(animated: true) }
        panel.orderFrontRegardless()
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) { model.isShown = true }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss(animated: true) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self, weak panel] event in
            if event.window !== panel {
                MainActor.assumeIsolated { self?.dismiss(animated: true) }
            }
            return event
        }) {
            monitors.append(local)
        }
        remaining = 6
        schedule()
    }

    private func schedule() {
        timer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                if self?.model?.isPreparing == true {
                    self?.schedule()
                } else {
                    self?.dismiss(animated: true)
                }
            }
        }
        timer = work
        deadline = Date().addingTimeInterval(remaining)
        DispatchQueue.main.asyncAfter(deadline: .now() + remaining, execute: work)
    }

    private func setHovered(_ hovered: Bool) {
        guard panel != nil else { return }
        if hovered {
            timer?.cancel()
            remaining = max(1.5, deadline.timeIntervalSinceNow)
        } else {
            schedule()
        }
    }

    func dismiss(animated: Bool) {
        guard let panel else { return }
        timer?.cancel()
        timer = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        let model = model
        self.panel = nil
        self.model = nil
        guard animated else {
            panel.orderOut(nil)
            panel.contentView = nil
            return
        }
        panel.ignoresMouseEvents = true
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { model?.isShown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
            panel.orderOut(nil)
            panel.contentView = nil
        }
    }
}
