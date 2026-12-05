import AVFoundation
import AppKit
import Combine
import SwiftUI

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(frame: NSRect, level: NSWindow.Level, clickThrough: Bool) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = clickThrough
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }
}

final class CameraPreviewView: NSView {
    let preview: AVCaptureVideoPreviewLayer
    var onDrag: (() -> Void)?

    init(session: AVCaptureSession) {
        preview = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        preview.videoGravity = .resizeAspectFill
        layer?.addSublayer(preview)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        preview.frame = bounds
        CATransaction.commit()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onDrag?()
        window?.performDrag(with: event)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    func apply(radius: CGFloat, mirrored: Bool) {
        layer?.cornerRadius = radius
        if let connection = preview.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = mirrored
        }
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    let radius: CGFloat
    let mirrored: Bool
    let onDrag: () -> Void

    func makeNSView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView(session: session)
        view.onDrag = onDrag
        view.apply(radius: radius, mirrored: mirrored)
        return view
    }

    func updateNSView(_ nsView: CameraPreviewView, context: Context) {
        nsView.onDrag = onDrag
        nsView.apply(radius: radius, mirrored: mirrored)
    }
}

extension WebcamSize {
    var bubbleSide: Double {
        switch self {
        case .small: return 120
        case .medium: return 168
        case .large: return 232
        }
    }
}

struct BubbleLayout: Equatable {
    static let margin: CGFloat = 16
    static let gap: CGFloat = 8
    static let stripHeight: CGFloat = 36
    static let stripWidth: CGFloat = 236

    let bubble: CGSize
    let radius: CGFloat

    init(shape: WebcamShape, size: WebcamSize) {
        bubble = shape.box(size.bubbleSide)
        radius = shape.cornerRadius(for: bubble)
    }

    var panel: CGSize {
        CGSize(
            width: max(bubble.width, Self.stripWidth) + Self.margin * 2,
            height: bubble.height + Self.gap + Self.stripHeight + Self.margin * 2
        )
    }

    func panelFrame(bubbleAt rect: NSRect) -> NSRect {
        let size = panel
        return NSRect(
            x: (rect.midX - size.width / 2).rounded(),
            y: (rect.minY - Self.margin).rounded(),
            width: size.width,
            height: size.height
        )
    }

    func bubbleRect(inPanel frame: NSRect) -> NSRect {
        NSRect(x: frame.midX - bubble.width / 2, y: frame.minY + Self.margin, width: bubble.width, height: bubble.height)
    }
}

@MainActor
final class BubbleHover: ObservableObject {
    @Published var isHovering = false
}

final class BubbleContainerView: NSView {
    var onHover: ((Bool) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        onHover?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHover?(false)
    }
}

struct WebcamBubbleView: View {
    @ObservedObject var preferences: RecordingPreferences
    @ObservedObject var hover: BubbleHover
    let session: AVCaptureSession
    let onDrag: () -> Void

    var body: some View {
        let layout = BubbleLayout(shape: preferences.webcamShape, size: preferences.webcamSize)
        VStack(spacing: BubbleLayout.gap) {
            WebcamStrip(preferences: preferences)
                .opacity(hover.isHovering ? 1 : 0)
                .offset(y: hover.isHovering ? 0 : 4)
                .allowsHitTesting(hover.isHovering)
            ZStack {
                RoundedRectangle(cornerRadius: layout.radius, style: .continuous)
                    .fill(Color.black)
                    .shadow(color: Color.black.opacity(0.32), radius: 12, y: 5)
                CameraPreview(session: session, radius: layout.radius, mirrored: preferences.webcamMirrored, onDrag: onDrag)
                    .clipShape(RoundedRectangle(cornerRadius: layout.radius, style: .continuous))
            }
            .frame(width: layout.bubble.width, height: layout.bubble.height)
        }
        .frame(width: layout.panel.width - BubbleLayout.margin * 2, height: layout.panel.height - BubbleLayout.margin * 2, alignment: .bottom)
        .padding(BubbleLayout.margin)
        .environment(\.colorScheme, .dark)
        .animation(BarMotion.toggle, value: hover.isHovering)
    }
}

struct WebcamStrip: View {
    @ObservedObject var preferences: RecordingPreferences

    private static let button: CGFloat = 28
    private static let inset: CGFloat = 4

    var body: some View {
        HStack(spacing: 2) {
            ForEach(WebcamShape.allCases) { shape in
                chip(isActive: preferences.webcamShape == shape, label: L10n.tr("video.webcam.shape.\(shape.rawValue)")) {
                    preferences.webcamShape = shape
                } content: {
                    Image(systemName: shape.symbol)
                        .font(.system(size: 13, weight: .regular))
                        .symbolRenderingMode(.hierarchical)
                }
            }
            BarDivider().frame(height: 16).padding(.horizontal, 3)
            ForEach(WebcamSize.allCases) { size in
                chip(isActive: preferences.webcamSize == size, label: size.title) {
                    preferences.webcamSize = size
                } content: {
                    Text(size.title).font(.system(size: 12, weight: .semibold))
                }
            }
            BarDivider().frame(height: 16).padding(.horizontal, 3)
            chip(isActive: preferences.webcamMirrored, label: L10n.tr("video.webcam.mirror")) {
                preferences.webcamMirrored.toggle()
            } content: {
                Image(systemName: "flip.horizontal")
                    .font(.system(size: 13, weight: .regular))
                    .symbolRenderingMode(.hierarchical)
            }
        }
        .padding(Self.inset)
        .background(BarSurface(radius: Self.button / 2 + Self.inset))
        .fixedSize()
    }

    private func chip<Content: View>(isActive: Bool, label: String, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button {
            withAnimation(BarMotion.toggle) { action() }
        } label: {
            content()
                .foregroundStyle(isActive ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                .frame(width: Self.button, height: Self.button)
                .background(Circle().fill(Color.accentColor.opacity(isActive ? 0.2 : 0)))
        }
        .buttonStyle(BarButtonStyle(radius: Self.button / 2, hoverFill: !isActive))
        .accessibilityLabel(label)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

private final class CaptureBox: @unchecked Sendable {
    let session: AVCaptureSession
    let movie: AVCaptureMovieFileOutput

    init(_ session: AVCaptureSession, _ movie: AVCaptureMovieFileOutput) {
        self.session = session
        self.movie = movie
    }
}

private final class MovieRecordingDelegate: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    let didStart = AsyncSignal()
    let didFinish = AsyncSignal()
    private let lock = NSLock()
    private var started: Double?
    private var clock: CMClock?

    var startHostTime: Double? {
        lock.lock()
        defer { lock.unlock() }
        return started
    }

    func use(clock: CMClock?) {
        lock.lock()
        self.clock = clock
        lock.unlock()
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        markStarted(HostClock.now)
    }

    @available(macOS 15.2, *)
    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, startPTS: CMTime, from connections: [AVCaptureConnection]) {
        let now = HostClock.now
        markStarted(hostTime(of: startPTS, now: now) ?? now)
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        didStart.fire()
        didFinish.fire()
    }

    private func markStarted(_ time: Double) {
        lock.lock()
        if started == nil {
            started = time
        }
        lock.unlock()
        didStart.fire()
    }

    private func hostTime(of pts: CMTime, now: Double) -> Double? {
        guard pts.isNumeric else { return nil }
        lock.lock()
        let source = clock
        lock.unlock()
        let host = CMClockGetHostTimeClock()
        let converted = source.map { CMSyncConvertTime(pts, from: $0, to: host) } ?? pts
        guard converted.isNumeric, abs(converted.seconds - now) < 5 else { return nil }
        return converted.seconds
    }
}

@MainActor
final class WebcamBubble {
    let panel: OverlayPanel
    private let session = AVCaptureSession()
    private let movie = AVCaptureMovieFileOutput()
    private let queue = DispatchQueue(label: "com.andersonbr.scrunny.webcam", qos: .userInitiated)
    private let hover = BubbleHover()
    private let preferences = RecordingPreferences.shared
    private var recording: MovieRecordingDelegate?
    private var layoutObserver: AnyCancellable?
    private var layout: BubbleLayout
    private(set) var wasDragged = false

    static var isAuthorized: Bool {
        AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    }

    init?(in rect: NSRect) {
        guard
            let device = AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input)
        else { return nil }
        session.beginConfiguration()
        session.sessionPreset = .high
        session.addInput(input)
        if session.canAddOutput(movie) {
            session.addOutput(movie)
        }
        session.commitConfiguration()
        layout = BubbleLayout(shape: preferences.webcamShape, size: preferences.webcamSize)
        let frame = layout.panelFrame(bubbleAt: Self.bubbleRect(layout.bubble, in: rect))
        panel = OverlayPanel(frame: frame, level: NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1), clickThrough: false)
        let container = BubbleContainerView(frame: NSRect(origin: .zero, size: frame.size))
        let host = FirstMouseHostingView(rootView: WebcamBubbleView(preferences: preferences, hover: hover, session: session) { [weak self] in
            self?.wasDragged = true
        }.localizedRoot())
        host.sizingOptions = []
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        panel.contentView = container
        let hover = hover
        container.onHover = { inside in hover.isHovering = inside }
        layoutObserver = preferences.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.relayout() }
            }
        }
    }

    private static func bubbleRect(_ size: CGSize, in rect: NSRect) -> NSRect {
        NSRect(x: rect.maxX - size.width - 24, y: rect.minY + 24, width: size.width, height: size.height)
    }

    private func relayout() {
        let next = BubbleLayout(shape: preferences.webcamShape, size: preferences.webcamSize)
        guard next != layout else { return }
        let current = layout.bubbleRect(inPanel: panel.frame)
        let anchored = NSRect(x: current.maxX - next.bubble.width, y: current.minY, width: next.bubble.width, height: next.bubble.height)
        layout = next
        panel.setFrame(next.panelFrame(bubbleAt: anchored), display: true, animate: false)
    }

    func place(in rect: NSRect) {
        guard !wasDragged else { return }
        panel.setFrame(layout.panelFrame(bubbleAt: Self.bubbleRect(layout.bubble, in: rect)), display: true, animate: panel.isVisible)
    }

    func show() {
        panel.orderFrontRegardless()
        let box = CaptureBox(session, movie)
        queue.async {
            guard !box.session.isRunning else { return }
            box.session.startRunning()
        }
    }

    func startRecording(to url: URL) {
        guard session.outputs.contains(movie), recording == nil else { return }
        let delegate = MovieRecordingDelegate()
        recording = delegate
        let box = CaptureBox(session, movie)
        queue.async {
            if !box.session.isRunning {
                box.session.startRunning()
            }
            delegate.use(clock: box.session.synchronizationClock)
            box.movie.startRecording(to: url, recordingDelegate: delegate)
        }
    }

    func setRecordingPaused(_ paused: Bool) {
        guard recording != nil else { return }
        let box = CaptureBox(session, movie)
        queue.async {
            if paused {
                box.movie.pauseRecording()
            } else {
                box.movie.resumeRecording()
            }
        }
    }

    func waitUntilRecording(timeout: TimeInterval) async -> Bool {
        guard let recording else { return !session.outputs.contains(movie) }
        _ = await recording.didStart.wait(timeout: timeout)
        return recording.startHostTime != nil && !recording.didFinish.isFired
    }

    func stopRecording() async -> Double? {
        guard let recording else { return nil }
        self.recording = nil
        let box = CaptureBox(session, movie)
        queue.async {
            box.movie.stopRecording()
        }
        _ = await recording.didFinish.wait(timeout: 5)
        return recording.startHostTime
    }

    func close() {
        layoutObserver = nil
        panel.orderOut(nil)
        recording = nil
        let box = CaptureBox(session, movie)
        queue.async {
            if box.movie.isRecording {
                box.movie.stopRecording()
            }
            box.session.stopRunning()
        }
    }
}

@MainActor
final class RecordingBorder {
    let panel: OverlayPanel

    init(around rect: NSRect) {
        let inset: CGFloat = 4
        let frame = rect.insetBy(dx: -inset, dy: -inset)
        panel = OverlayPanel(frame: frame, level: .screenSaver, clickThrough: true)
        panel.sharingType = .none
        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        let line = CAShapeLayer()
        line.path = CGPath(rect: view.bounds.insetBy(dx: 1.5, dy: 1.5), transform: nil)
        line.fillColor = nil
        line.strokeColor = NSColor.systemRed.withAlphaComponent(0.9).cgColor
        line.lineWidth = 2
        line.lineDashPattern = [6, 4]
        view.layer?.addSublayer(line)
        panel.contentView = view
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func close() {
        panel.orderOut(nil)
    }
}
