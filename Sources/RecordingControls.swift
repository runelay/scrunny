import AVFoundation
import AppKit
import SwiftUI

@MainActor
final class RecordingPreferences: ObservableObject {
    static let shared = RecordingPreferences()

    private enum Keys {
        static let microphone = "recordingMicrophone"
        static let systemAudio = "recordingSystemAudio"
        static let webcam = "recordingWebcam"
        static let keystrokes = "recordingKeystrokes"
        static let mode = "recordingMode"
        static let webcamShape = "recordingWebcamShape"
        static let webcamSize = "recordingWebcamSize"
        static let webcamMirrored = "recordingWebcamMirrored"
    }

    @Published var microphone: Bool { didSet { UserDefaults.standard.set(microphone, forKey: Keys.microphone) } }
    @Published var systemAudio: Bool { didSet { UserDefaults.standard.set(systemAudio, forKey: Keys.systemAudio) } }
    @Published var webcam: Bool { didSet { UserDefaults.standard.set(webcam, forKey: Keys.webcam) } }
    @Published var keystrokes: Bool { didSet { UserDefaults.standard.set(keystrokes, forKey: Keys.keystrokes) } }
    @Published var mode: RecordingMode { didSet { UserDefaults.standard.set(mode.rawValue, forKey: Keys.mode) } }
    @Published var webcamShape: WebcamShape { didSet { UserDefaults.standard.set(webcamShape.rawValue, forKey: Keys.webcamShape) } }
    @Published var webcamSize: WebcamSize { didSet { UserDefaults.standard.set(webcamSize.rawValue, forKey: Keys.webcamSize) } }
    @Published var webcamMirrored: Bool { didSet { UserDefaults.standard.set(webcamMirrored, forKey: Keys.webcamMirrored) } }

    private init() {
        let defaults = UserDefaults.standard
        microphone = defaults.bool(forKey: Keys.microphone)
        systemAudio = defaults.bool(forKey: Keys.systemAudio)
        webcam = defaults.bool(forKey: Keys.webcam)
        keystrokes = defaults.bool(forKey: Keys.keystrokes)
        mode = defaults.string(forKey: Keys.mode).flatMap(RecordingMode.init(rawValue:)) ?? .area
        webcamShape = defaults.string(forKey: Keys.webcamShape).flatMap(WebcamShape.init(rawValue:)) ?? .circle
        webcamSize = defaults.string(forKey: Keys.webcamSize).flatMap(WebcamSize.init(rawValue:)) ?? .medium
        webcamMirrored = defaults.object(forKey: Keys.webcamMirrored) as? Bool ?? true
    }

    var webcamLayout: [String: Any] {
        ["shape": webcamShape.rawValue, "size": webcamSize.rawValue, "mirrored": webcamMirrored]
    }
}

@MainActor
final class RecordingBarModel: ObservableObject {
    @Published var mode: RecordingMode
    @Published var hint: String?
    @Published var keystrokesAllowed = SystemChecks.hasAccessibility
    @Published var cameraBlocked = false
    @Published var microphoneBlocked = false
    @Published var canRecord = true
    let preferences = RecordingPreferences.shared
    var onRecord: (() -> Void)?
    var onCancel: (() -> Void)?
    var onMode: ((RecordingMode) -> Void)?
    var onDragChanged: (() -> Void)?
    var onDragEnded: (() -> Void)?

    init(mode: RecordingMode) {
        self.mode = mode
    }

    func refreshPermissions() {
        cameraBlocked = Self.isBlocked(.video)
        microphoneBlocked = Self.isBlocked(.audio)
    }

    private static func isBlocked(_ type: AVMediaType) -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: type)
        return status == .denied || status == .restricted
    }

    func toggleMicrophone() {
        toggleDevice(.audio, isOn: preferences.microphone, denied: "recording.hint.microphone_denied", pane: "Privacy_Microphone") { [weak self] in
            self?.preferences.microphone = $0
        } blocked: { [weak self] in
            self?.microphoneBlocked = $0
        }
    }

    func toggleWebcam() {
        toggleDevice(.video, isOn: preferences.webcam, denied: "recording.hint.camera_denied", pane: "Privacy_Camera") { [weak self] in
            self?.preferences.webcam = $0
        } blocked: { [weak self] in
            self?.cameraBlocked = $0
        }
    }

    func toggleKeystrokes() {
        keystrokesAllowed = SystemChecks.hasAccessibility
        guard keystrokesAllowed else {
            SystemChecks.requestAccessibility()
            hint = L10n.tr("recording.hint.keystrokes")
            return
        }
        hint = nil
        preferences.keystrokes.toggle()
    }

    private func toggleDevice(
        _ type: AVMediaType,
        isOn: Bool,
        denied: String,
        pane: String,
        set: @escaping (Bool) -> Void,
        blocked: @escaping (Bool) -> Void
    ) {
        guard !isOn else {
            set(false)
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized:
            hint = nil
            blocked(false)
            set(true)
        case .notDetermined:
            Task { [weak self] in
                let granted = await AVCaptureDevice.requestAccess(for: type)
                blocked(!granted)
                if granted {
                    self?.hint = nil
                    set(true)
                } else {
                    self?.hint = L10n.tr(denied)
                }
            }
        default:
            blocked(true)
            hint = L10n.tr(denied)
            SystemChecks.openPrivacySettings(pane)
        }
    }
}

struct RecordingBarSizeKey: PreferenceKey {
    static let defaultValue = CGSize.zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct RecordingBar: View {
    @ObservedObject var model: RecordingBarModel
    @ObservedObject var preferences: RecordingPreferences
    var onResize: (CGSize) -> Void = { _ in }

    static let modes: [RecordingMode] = [.display, .window, .area]
    static let height: CGFloat = 44
    static let inset: CGFloat = 6
    static let controlRadius: CGFloat = Radius.lg
    static let radius: CGFloat = Radius.xl
    static let iconSize: CGFloat = 17

    var body: some View {
        VStack(spacing: 4) {
            controls
            if let hint = model.hint {
                Text(hint)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                    .transition(.opacity)
            }
        }
        .padding(Self.inset)
        .background(BarSurface(radius: Self.radius))
        .contentShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { _ in model.onDragChanged?() }
                .onEnded { _ in model.onDragEnded?() }
        )
        .environment(\.colorScheme, .dark)
        .padding(12)
        .fixedSize()
        .background(GeometryReader { proxy in Color.clear.preference(key: RecordingBarSizeKey.self, value: proxy.size) })
        .onPreferenceChange(RecordingBarSizeKey.self) { onResize($0) }
        .animation(BarMotion.toggle, value: model.mode)
        .animation(BarMotion.toggle, value: model.hint)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button {
                model.onCancel?()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Color.white.opacity(0.08)))
                    .frame(width: 32, height: Self.height)
            }
            .buttonStyle(BarButtonStyle(radius: Self.controlRadius, hoverFill: false))
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel(L10n.tr("common.cancel"))
            HStack(spacing: 4) {
                ForEach(Self.modes) { mode in
                    modeTile(mode)
                }
            }
            BarDivider()
            HStack(spacing: 4) {
                device(
                    isOn: preferences.webcam,
                    on: ("video", L10n.tr("recording.bar.camera")),
                    off: ("video.slash", L10n.tr("recording.bar.camera_off")),
                    blocked: model.cameraBlocked ? L10n.tr("recording.bar.camera_blocked") : nil
                ) { model.toggleWebcam() }
                device(
                    isOn: preferences.microphone,
                    on: ("mic", L10n.tr("recording.bar.microphone")),
                    off: ("mic.slash", L10n.tr("recording.bar.microphone_off")),
                    blocked: model.microphoneBlocked ? L10n.tr("recording.bar.microphone_blocked") : nil
                ) { model.toggleMicrophone() }
                device(
                    isOn: preferences.systemAudio,
                    on: ("speaker.wave.2", L10n.tr("recording.bar.system_audio")),
                    off: ("speaker.slash", L10n.tr("recording.bar.system_audio_off"))
                ) { preferences.systemAudio.toggle() }
                device(
                    isOn: preferences.keystrokes && model.keystrokesAllowed,
                    on: ("keyboard", L10n.tr("recording.bar.keystrokes")),
                    off: ("keyboard", L10n.tr("recording.bar.keystrokes"))
                ) { model.toggleKeystrokes() }
            }
            BarDivider()
            Button {
                model.onRecord?()
            } label: {
                HStack(spacing: 6) {
                    Circle().fill(Color.white).frame(width: 8, height: 8)
                    Text(L10n.tr("recording.bar.record"))
                        .font(.system(size: 12, weight: .semibold))
                        .fixedSize()
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Color(nsColor: .systemRed)))
                .frame(height: Self.height)
                .padding(.trailing, 2)
            }
            .buttonStyle(BarButtonStyle(radius: Self.controlRadius, hoverFill: false))
            .inspectFrame("recording.bar.record")
            .keyboardShortcut(.defaultAction)
            .disabled(!model.canRecord)
            .opacity(model.canRecord ? 1 : 0.35)
            .help(model.canRecord ? "" : L10n.tr("recording.bar.record.pick"))
            .animation(BarMotion.toggle, value: model.canRecord)
        }
    }

    private func modeTile(_ mode: RecordingMode) -> some View {
        let selected = model.mode == mode
        return Button {
            model.onMode?(mode)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: mode.symbol)
                    .font(.system(size: Self.iconSize, weight: .regular))
                    .symbolRenderingMode(.hierarchical)
                    .frame(height: 20)
                Text(mode.title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .frame(minWidth: 52)
            .padding(.horizontal, 4)
            .frame(height: Self.height)
            .background(
                RoundedRectangle(cornerRadius: Self.controlRadius, style: .continuous)
                    .fill(Color.white.opacity(selected ? 0.14 : 0))
            )
        }
        .buttonStyle(BarButtonStyle(radius: Self.controlRadius, hoverFill: !selected))
        .inspectFrame("recording.bar.\(mode.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func device(isOn: Bool, on: (String, String), off: (String, String), blocked: String? = nil, run: @escaping () -> Void) -> some View {
        let isBlocked = !isOn && blocked != nil
        let state = isOn ? on : (blocked.map { (off.0, $0) } ?? off)
        let warning = AnyShapeStyle(Color(nsColor: .systemOrange))
        return Button(action: run) {
            HStack(spacing: 6) {
                Image(systemName: state.0)
                    .font(.system(size: Self.iconSize, weight: .regular))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(isOn ? AnyShapeStyle(Color.accentColor) : (isBlocked ? warning : AnyShapeStyle(.secondary)))
                    .frame(width: 22)
                Text(state.1)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isOn ? AnyShapeStyle(.primary) : (isBlocked ? warning : AnyShapeStyle(.secondary)))
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 10)
            .frame(height: Self.height)
            .background(
                RoundedRectangle(cornerRadius: Self.controlRadius, style: .continuous)
                    .fill(Color.accentColor.opacity(isOn ? 0.2 : 0))
            )
        }
        .buttonStyle(BarButtonStyle(radius: Self.controlRadius, hoverFill: !isOn))
        .accessibilityLabel(state.1)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .animation(BarMotion.toggle, value: isOn)
    }
}

enum BarMotion {
    static let toggle = Animation.spring(response: 0.18, dampingFraction: 0.86)
}

struct BarDivider: View {
    var body: some View {
        Capsule().fill(Color.white.opacity(0.1)).frame(width: 1, height: 22)
    }
}

struct BarButtonStyle: ButtonStyle {
    var radius: CGFloat
    var hoverFill = true

    func makeBody(configuration: Configuration) -> some View {
        BarButtonBody(configuration: configuration, radius: radius, hoverFill: hoverFill)
    }
}

private struct BarButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let radius: CGFloat
    let hoverFill: Bool
    @State private var hovering = false

    var body: some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.white.opacity(hoverFill && hovering ? 0.07 : 0))
            )
            .brightness(!hoverFill && hovering ? 0.06 : 0)
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .onHover { hovering = $0 }
            .animation(BarMotion.toggle, value: hovering)
            .animation(.spring(response: 0.2, dampingFraction: 0.8), value: configuration.isPressed)
            .clickableCursor()
    }
}

struct BarSurface: View {
    let radius: CGFloat

    var body: some View {
        if #available(macOS 26, *) {
            Color.clear.glassEffect(.regular, in: .rect(cornerRadius: radius))
        } else {
            HUDMaterial(radius: radius)
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0)], startPoint: .top, endPoint: .center),
                            lineWidth: 0.5
                        )
                )
        }
    }
}

struct HUDMaterial: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.mask(radius)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}

    static func mask(_ radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

@MainActor
final class CountdownModel: ObservableObject {
    @Published var value: Int?
}

struct CountdownView: View {
    @ObservedObject var model: CountdownModel

    var body: some View {
        Group {
            if let value = model.value {
                Text("\(value)")
                    .font(.system(size: 64, weight: .semibold).monospacedDigit())
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            } else {
                VStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text(L10n.tr("recording.preparing"))
                        .font(.system(size: 12, weight: .semibold))
                }
                .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .frame(width: 128, height: 128)
        .background(Circle().fill(Color(nsColor: NSColor(white: 0.06, alpha: 0.78))))
        .animation(Theme.spring, value: model.value)
        .frame(width: 160, height: 160)
    }
}

@MainActor
final class RecordingHUDModel: ObservableObject {
    @Published var isPaused = false
    var elapsed: () -> TimeInterval = { 0 }
    var onPause: (() -> Void)?
    var onStop: (() -> Void)?
    var onDragChanged: (() -> Void)?
    var onDragEnded: (() -> Void)?
}

struct RecordingHUD: View {
    @ObservedObject var model: RecordingHUDModel

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 8) {
                Circle()
                    .fill(model.isPaused ? Color.white.opacity(0.35) : Color(nsColor: .systemRed))
                    .frame(width: 8, height: 8)
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    Text(Format.duration(model.elapsed()))
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(model.isPaused ? 0.6 : 1))
                        .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            BarDivider()
                .padding(.horizontal, 4)
            Button {
                model.onPause?()
            } label: {
                Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: RecordingBar.height)
            }
            .buttonStyle(BarButtonStyle(radius: RecordingBar.controlRadius))
            .overlay(AlwaysPointer())
            .help(L10n.tr(model.isPaused ? "recording.hud.resume" : "recording.hud.pause"))
            .accessibilityLabel(L10n.tr(model.isPaused ? "recording.hud.resume" : "recording.hud.pause"))
            Button {
                model.onStop?()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(nsColor: .systemRed))
                    .frame(width: 40, height: RecordingBar.height)
            }
            .buttonStyle(BarButtonStyle(radius: RecordingBar.controlRadius))
            .overlay(AlwaysPointer())
            .help(L10n.tr("menu.stop_recording"))
            .accessibilityLabel(L10n.tr("menu.stop_recording"))
        }
        .padding(RecordingBar.inset)
        .background(BarSurface(radius: RecordingBar.radius))
        .contentShape(RoundedRectangle(cornerRadius: RecordingBar.radius, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { _ in model.onDragChanged?() }
                .onEnded { _ in model.onDragEnded?() }
        )
        .fixedSize()
        .animation(BarMotion.toggle, value: model.isPaused)
    }
}
