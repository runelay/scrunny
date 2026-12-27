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
        layer?.cornerRadius = Radius.md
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
    let image: CGImage?

    func makeNSView(context: Context) -> QuickPreviewThumbnail {
        let view = QuickPreviewThumbnail(frame: .zero)
        view.image = image
        view.onClick = { model.onEdit?() }
        view.writerForDrag = { model.dragWriter() }
        view.onDragEnded = { model.dragEnded() }
        return view
    }

    func updateNSView(_ nsView: QuickPreviewThumbnail, context: Context) {
        nsView.image = image
    }
}

@MainActor
final class QuickPreviewModel: ObservableObject {
    @Published private(set) var thumbnail: CGImage?
    let framed: Data
    private(set) var name: String
    @Published private(set) var capture: URL?
    let isVideo: Bool
    @Published var isShown = false
    @Published var status = L10n.tr("common.copied")
    @Published private(set) var isPreparing = false
    @Published private(set) var isPending = false
    @Published private(set) var progress: Double?
    private var closesAfterRender = false
    private var promisedDrag = false
    var onEdit: (() -> Void)?
    var onClose: (() -> Void)?
    var onRenderEnd: (() -> Void)?

    init(thumbnail: CGImage?, framed: Data, name: String, capture: URL? = nil, isVideo: Bool = false) {
        self.thumbnail = thumbnail
        self.framed = framed
        self.name = name
        self.capture = capture
        self.isVideo = isVideo
        if isVideo {
            status = ""
        }
    }

    static func pendingRecording() -> QuickPreviewModel {
        let model = QuickPreviewModel(thumbnail: nil, framed: Data(), name: "", isVideo: true)
        model.isPending = true
        return model
    }

    func complete(capture: URL, thumbnail: CGImage?) {
        name = capture.deletingPathExtension().lastPathComponent
        withAnimation(Theme.spring) {
            self.capture = capture
            self.thumbnail = thumbnail
            isPending = false
        }
    }

    private func flash(_ message: String) {
        withAnimation(Theme.spring) { status = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.status == message else { return }
                withAnimation(Theme.spring) { self.status = "" }
            }
        }
    }

    func prepareVideo() {
        renderVideo { _ in }
    }

    private func renderVideo(then finish: @escaping @MainActor (URL) -> Void) {
        guard isVideo, let capture, !isPreparing else { return }
        if let fresh = RecordingDelivery.shared.freshDeliverable(capture, name: name) {
            finish(fresh)
            return
        }
        beginRender()
        Task {
            do {
                let file = try await RecordingDelivery.shared.deliverable(capture, name: name) { [weak self] value in
                    self?.progress = min(1, max(0, value))
                }
                endRender(succeeded: true)
                finish(file)
            } catch {
                endRender(succeeded: false)
            }
        }
    }

    private func beginRender() {
        withAnimation(Theme.spring) {
            isPreparing = true
            progress = 0
        }
    }

    private func endRender(succeeded: Bool) {
        withAnimation(Theme.spring) {
            isPreparing = false
            progress = nil
        }
        if !succeeded {
            flash(L10n.tr("video.error.export"))
        }
        if closesAfterRender {
            closesAfterRender = false
            onClose?()
            return
        }
        onRenderEnd?()
    }

    func dragEnded() {
        guard promisedDrag else {
            onClose?()
            return
        }
        promisedDrag = false
        closesAfterRender = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.closesAfterRender, !self.isPreparing else { return }
                self.closesAfterRender = false
                self.onClose?()
            }
        }
    }

    func dragWriter() -> NSPasteboardWriting? {
        promisedDrag = false
        guard !isVideo else {
            guard let capture, !isPreparing else { return nil }
            if let fresh = RecordingDelivery.shared.freshDeliverable(capture, name: name) {
                return fresh as NSURL
            }
            promisedDrag = true
            return RecordingPromiseProvider(
                capture: capture,
                name: name,
                onProgress: { [weak self] value in
                    Task { @MainActor in
                        guard let self else { return }
                        if !self.isPreparing {
                            self.beginRender()
                        }
                        self.progress = min(1, max(0, value))
                    }
                },
                onFinish: { [weak self] succeeded in
                    Task { @MainActor in self?.endRender(succeeded: succeeded) }
                }
            )
        }
        return Exporter.temporaryFile(framed, name: name).map { $0 as NSURL }
    }

    var thumbnailSize: CGSize {
        let width = QuickPreviewView.thumbWidth
        guard let thumbnail else { return CGSize(width: width, height: 150) }
        let size = CGSize(width: thumbnail.width, height: thumbnail.height)
        let fit = min(width / size.width, 160 / size.height)
        return CGSize(width: max(60, size.width * fit), height: max(40, size.height * fit))
    }

    func save() {
        if isVideo {
            renderVideo { [weak self] file in
                guard let self else { return }
                let saved = Exporter.copyToRecordings(file, name: name)
                self.flash(saved.map { L10n.tr("preview.saved_in", $0.deletingLastPathComponent().lastPathComponent) } ?? L10n.tr("preview.save_failed"))
            }
            return
        }
        let saved = Exporter.saveToDesktop(framed, name: name) != nil
        withAnimation(Theme.spring) { status = saved ? L10n.tr("preview.saved") : L10n.tr("preview.save_failed") }
    }

    func copyVideo() {
        renderVideo { [weak self] file in
            guard let self else { return }
            let copied = Exporter.copyFiles([file])
            self.flash(copied ? L10n.tr("common.copied") : L10n.tr("menu.preview.copy_failed"))
        }
    }

    func copyLink() {
        guard let capture else { return }
        Task {
            do {
                try await Cloud.shared.copyLink(for: capture)
                withAnimation(Theme.spring) { status = L10n.tr("cloud.toast.copied") }
            } catch is CancellationError {
            } catch let error as CloudError where error.needsPaywall {
            } catch {
                withAnimation(Theme.spring) { status = L10n.tr("cloud.preview.failed") }
            }
        }
    }
}

struct QuickPreviewView: View {
    static let thumbWidth: CGFloat = 248
    static let size = CGSize(width: thumbWidth + 48, height: 252)

    @ObservedObject var model: QuickPreviewModel
    @ObservedObject private var cloud = Cloud.shared

    private var uploading: Int? {
        model.capture.flatMap { cloud.progress[$0.path] }
    }

    private var isWorking: Bool {
        model.isPending || model.isPreparing
    }

    private var showsActions: Bool {
        !model.isVideo || (!isWorking && model.status.isEmpty)
    }

    private var showsStatus: Bool {
        !model.isVideo || (!isWorking && !model.status.isEmpty)
    }

    var body: some View {
        VStack(spacing: 8) {
            QuickPreviewThumbnailRepresentable(model: model, image: model.thumbnail)
                .overlay { placeholder }
                .overlay(alignment: .bottomLeading) { videoBadge }
                .overlay { progressBar }
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.1))
                        .allowsHitTesting(false)
                }
                .frame(width: model.thumbnailSize.width, height: model.thumbnailSize.height)
                .shadow(color: Theme.shadow, radius: 5, y: 2)
                .frame(width: Self.thumbWidth)
                .help(model.isVideo ? L10n.tr("preview.edit_video") : L10n.tr("preview.edit"))
            HStack(spacing: 2) {
                if showsStatus {
                    Image(systemName: uploading != nil ? "icloud.and.arrow.up" : "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.silverGradient)
                    Text(uploading.map { "\($0)%" } ?? model.status)
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.primaryText)
                        .lineLimit(1)
                        .padding(.leading, 4)
                        .help(uploading.map { L10n.tr("cloud.uploading", $0) } ?? model.status)
                        .transition(.opacity)
                }
                Spacer(minLength: 4)
                if showsActions {
                    Group {
                        if Cloud.isAvailable, model.capture != nil {
                            action("link.icloud", L10n.tr("cloud.action.copy_link.cloud")) { model.copyLink() }
                                .disabled(uploading != nil)
                        }
                        action("square.and.arrow.down", L10n.tr(model.isVideo ? "preview.save_video" : "preview.save")) { model.save() }
                        if model.isVideo {
                            action("doc.on.doc", L10n.tr("common.copy")) { model.copyVideo() }
                            action("wand.and.stars", L10n.tr("preview.edit_video")) { model.onEdit?() }
                        } else {
                            action("pencil.and.outline", L10n.tr("preview.edit")) { model.onEdit?() }
                        }
                    }
                    .transition(.opacity)
                }
                action("xmark", L10n.tr("common.close")) { model.onClose?() }
            }
            .frame(width: Self.thumbWidth)
        }
        .opacity(model.isShown ? 1 : 0)
        .padding(8)
        .background { surface }
        .offset(y: model.isShown ? 0 : 20)
        .scaleEffect(model.isShown ? 1 : 0.9, anchor: model.isVideo ? .bottomLeading : .bottomTrailing)
        .padding(16)
        .frame(width: Self.size.width, height: Self.size.height, alignment: model.isVideo ? .bottomLeading : .bottomTrailing)
    }

    @ViewBuilder
    private var placeholder: some View {
        if model.thumbnail == nil {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .fill(Theme.fill)
                .overlay {
                    if !isWorking {
                        Image(systemName: "video.fill")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Theme.silverGradient)
                    }
                }
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var surface: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer {
                if model.isShown {
                    Color.clear
                        .glassEffect(.regular, in: .rect(cornerRadius: Radius.xl))
                        .glassEffectTransition(.materialize)
                }
            }
        } else {
            GlassSurface(radius: Radius.xl)
                .shadow(color: Theme.shadow, radius: 2, y: 1)
                .shadow(color: Theme.shadow, radius: 14, y: 8)
                .opacity(model.isShown ? 1 : 0)
        }
    }

    @ViewBuilder
    private var videoBadge: some View {
        if model.isVideo, model.thumbnail != nil, !isWorking {
            Image(systemName: "play.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.black.opacity(0.55)))
                .padding(6)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private var progressBar: some View {
        if isWorking {
            let width = min(150, model.thumbnailSize.width - 48)
            ZStack {
                if model.thumbnail != nil {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.scrim)
                }
                TimelineView(.animation(paused: model.progress != nil)) { context in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.24))
                        if let progress = model.progress {
                            Capsule()
                                .fill(Color.white)
                                .frame(width: max(8, width * progress))
                                .animation(.linear(duration: 0.25), value: progress)
                        } else {
                            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                            Capsule()
                                .fill(Color.white)
                                .frame(width: width * 0.35)
                                .offset(x: (width * 1.35) * phase - width * 0.35)
                        }
                    }
                    .frame(width: width, height: 6)
                    .clipShape(Capsule())
                }
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    private func action(_ symbol: String, _ title: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
        }
        .buttonStyle(ToolButtonStyle(isActive: false))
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
    private var isHovered = false
    private var pendingRecording: QuickPreviewModel?

    func show(_ model: QuickPreviewModel, on visible: NSRect) {
        dismiss(animated: false)
        let size = QuickPreviewView.size
        let panel = QuickPreviewPanel(
            contentRect: NSRect(x: model.isVideo ? visible.minX : visible.maxX - size.width, y: visible.minY, width: size.width, height: size.height),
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
        model.onRenderEnd = { [weak self, weak model] in
            guard let self, let model, self.model === model else { return }
            self.restartTimer()
        }
        panel.orderFrontRegardless()
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { model.isShown = true }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.dismissUnlessPending() }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self, weak panel] event in
            if event.window !== panel {
                MainActor.assumeIsolated { self?.dismissUnlessPending() }
            }
            return event
        }) {
            monitors.append(local)
        }
        remaining = 6
        schedule()
    }

    func showPendingRecording(on visible: NSRect) {
        let model = QuickPreviewModel.pendingRecording()
        show(model, on: visible)
        pendingRecording = model
    }

    func showRecording(_ url: URL, defaultFrame: FrameSettings, on visible: NSRect) {
        guard AfterRecording.current != .editor else {
            completeRecording(url, thumbnail: nil, on: visible)
            return
        }
        let disk = LibraryDisk.standard
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var thumbnail: CGImage?
            for attempt in 0..<4 where thumbnail == nil {
                if attempt > 0 {
                    Thread.sleep(forTimeInterval: 0.75)
                }
                thumbnail = disk.freshThumbnail(for: url) ?? disk.renderThumbnail(for: url, defaultFrame: defaultFrame)
            }
            DispatchQueue.main.async { [thumbnail] in
                MainActor.assumeIsolated { self?.completeRecording(url, thumbnail: thumbnail, on: visible) }
            }
        }
    }

    func cancelPendingRecording() {
        guard let pending = pendingRecording else { return }
        pendingRecording = nil
        if model === pending {
            dismiss(animated: true)
        }
    }

    private func completeRecording(_ url: URL, thumbnail: CGImage?, on visible: NSRect) {
        let pending = pendingRecording
        pendingRecording = nil
        let model: QuickPreviewModel
        if let pending {
            guard self.model === pending else { return }
            model = pending
        } else {
            model = QuickPreviewModel(thumbnail: nil, framed: Data(), name: "", isVideo: true)
            show(model, on: visible)
        }
        model.complete(capture: url, thumbnail: thumbnail)
        model.onEdit = { [weak self] in
            self?.dismiss(animated: true)
            RecordingEditorWindow.show(capture: url)
        }
        switch AfterRecording.current {
        case .preview: model.prepareVideo()
        case .editor: model.onEdit?()
        case .copy: model.copyVideo()
        case .save: model.save()
        case .link:
            model.prepareVideo()
            model.copyLink()
        }
        restartTimer()
    }

    private func restartTimer() {
        remaining = 6
        if !isHovered {
            schedule()
        }
    }

    private func dismissUnlessPending() {
        guard model?.isPending != true else { return }
        dismiss(animated: true)
    }

    private func schedule() {
        timer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                if self?.model?.isPreparing == true || self?.model?.isPending == true {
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
        isHovered = hovered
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
        isHovered = false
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
