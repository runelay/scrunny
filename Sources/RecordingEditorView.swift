import AVFoundation
import AppKit
import SwiftUI

final class PlayerLayerView: NSView {
    var player: AVPlayer? {
        get { playerLayer.player }
        set { playerLayer.player = newValue }
    }

    private var playerLayer: AVPlayerLayer {
        guard let layer = layer as? AVPlayerLayer else { return AVPlayerLayer() }
        return layer
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func makeBackingLayer() -> CALayer {
        AVPlayerLayer()
    }
}

struct PlayerSurface: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView(frame: .zero)
        view.player = player
        return view
    }

    func updateNSView(_ nsView: PlayerLayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}

struct RecordingEditorView: View {
    @ObservedObject var model: RecordingEditorModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var library = Library.shared

    var body: some View {
        VStack(spacing: 0) {
            topBar
            HStack(alignment: .top, spacing: 0) {
                stage
                RecordingInspector(model: model, library: library)
                    .frame(width: RecordingInspector.width)
                    .disabled(model.phase != .ready)
            }
            RecordingTimelineView(model: model)
                .padding(.horizontal, 12)
                .padding(.top, RecordingTimelineView.topGap)
                .padding(.bottom, RecordingTimelineView.spacing)
                .disabled(model.phase != .ready)
                .opacity(model.phase == .ready ? 1 : 0.4)
        }
        .animation(reduceMotion ? nil : Theme.spring, value: RecordingTimelineView.laneCount(model))
        .background(Theme.studio)
        .overlay {
            if model.showsCloseDialog {
                RecordingCloseDialog(model: model)
            }
        }
        .sheet(isPresented: $model.showsVoiceover) {
            VoiceoverSheet(model: model, recorder: model.voiceRecorder)
                .localizedRoot()
        }
        .ignoresSafeArea()
    }

    private var topBar: some View {
        ZStack {
            Text(model.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 420)
            HStack(spacing: 8) {
                Spacer()
                HStack(spacing: 0) {
                    Button {
                        model.undo()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .buttonStyle(GhostIconButtonStyle(size: 30))
                    .disabled(!model.canUndo)
                    .help(L10n.tr("editor.undo.help"))
                    .accessibilityLabel(L10n.tr("editor.undo.help"))
                    Capsule()
                        .fill(Theme.hairline)
                        .frame(width: 1, height: 14)
                    Button {
                        model.redo()
                    } label: {
                        Image(systemName: "arrow.uturn.forward")
                    }
                    .buttonStyle(GhostIconButtonStyle(size: 30))
                    .disabled(!model.canRedo)
                    .help(L10n.tr("editor.redo.help"))
                    .accessibilityLabel(L10n.tr("editor.redo.help"))
                }
                .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
                .disabled(model.phase != .ready)
                LookPresetButton(model: model)
                    .disabled(model.phase != .ready)
                Button {
                    RecordingEditorWindow.confirmTrash(for: model)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(IconPillButtonStyle())
                .help(L10n.tr("video.trash.help"))
                .accessibilityLabel(L10n.tr("video.trash.help"))
                Button {
                    model.pause()
                    model.showsExport = true
                } label: {
                    Label(L10n.tr("video.export.open"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .inspectFrame("recording.export")
                .disabled(model.phase != .ready)
                .help(L10n.tr("video.export.help"))
                .popover(isPresented: $model.showsExport, arrowEdge: .bottom) {
                    RecordingExportPopover(model: model)
                        .localizedRoot()
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity)
        .frame(height: RecordingEditorWindow.topBarHeight)
        .background(WindowDragArea())
    }

    private var stage: some View {
        ZStack {
            Color.clear
            switch model.phase {
            case .loading:
                ProgressView()
                    .controlSize(.small)
            case .failed(let message):
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                    Text(message)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
            case .ready:
                PlayerSurface(player: model.player)
                    .aspectRatio(model.canvasAspect, contentMode: .fit)
                    .inspectFrame("recording.player")
                    .shadow(color: Theme.shadow, radius: 14, y: 6)
                    .padding(.horizontal, 60)
                    .padding(.top, 16)
                    .padding(.bottom, RecordingTimelineView.stageGap)
                    .contentShape(Rectangle())
                    .onTapGesture { model.togglePlay() }
                    .help(L10n.tr("video.player.help"))
            }
        }
        .overlay(alignment: .top) {
            if model.isRecordingVoiceover {
                VoiceoverBanner(model: model)
                    .padding(.top, 4)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .leading) {
            if model.phase == .ready {
                RecordingToolPill(model: model)
                    .padding(.leading, 14)
                    .transition(.opacity)
            }
        }
    }
}

struct RecordingToolPill: View {
    @ObservedObject var model: RecordingEditorModel

    var body: some View {
        VStack(spacing: 2) {
            tool("plus.magnifyingglass", L10n.tr("video.timeline.add_zoom")) { model.addZoom() }
            tool("sparkle.magnifyingglass", L10n.tr("video.zoom.auto"), isActive: model.project.autoZoom) {
                model.setAutoZoom(!model.project.autoZoom)
            }
            separator
            tool("forward", L10n.tr("video.speed.add")) { model.addSpeed() }
            tool("scissors", L10n.tr("video.timeline.split"), isActive: model.splitMode) { model.splitAtPlayhead() }
            separator
            tool("cursorarrow", L10n.tr("video.cursor.show"), isActive: model.project.cursor.visible && model.hasCursor) {
                model.project.cursor.visible.toggle()
            }
            .disabled(!model.hasCursor)
            if model.hasWebcam {
                tool(model.project.webcam.visible ? "video" : "video.slash", L10n.tr("video.webcam.show"), isActive: model.project.webcam.visible) {
                    model.project.webcam.visible.toggle()
                }
            }
            if model.hasKeystrokes {
                tool("keyboard", L10n.tr("video.keystrokes.show"), isActive: model.project.showsKeystrokes) {
                    model.project.showsKeystrokes.toggle()
                }
            }
            separator
            tool("mic", L10n.tr("video.voiceover.title"), isActive: model.isRecordingVoiceover) {
                if model.isRecordingVoiceover {
                    model.stopVoiceover()
                } else {
                    model.pause()
                    model.showsVoiceover = true
                }
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: Radius.xl, style: .continuous)
                .fill(Theme.floating)
                .shadow(color: Theme.shadow, radius: 10, y: 4)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.tr("video.tools.label"))
    }

    private var separator: some View {
        Capsule()
            .fill(Theme.hairline)
            .frame(width: 16, height: 1)
            .padding(.vertical, 4)
    }

    private func tool(_ symbol: String, _ help: String, isActive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(GhostIconButtonStyle(isActive: isActive))
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

struct RecordingCloseDialog: View {
    @ObservedObject var model: RecordingEditorModel

    var body: some View {
        ZStack {
            Theme.scrim
                .contentShape(Rectangle())
                .onTapGesture(perform: dismiss)
            VStack(alignment: .leading, spacing: 14) {
                DialogHeading(title: L10n.tr("video.close.title"), detail: L10n.tr("video.close.detail"))
                VStack(spacing: 6) {
                    option(L10n.tr("video.close.save"), prominent: true) {
                        dismiss()
                        model.pause()
                        model.showsExport = true
                    }
                    .disabled(model.phase != .ready)
                    option(L10n.tr("video.trash.help")) {
                        RecordingEditorWindow.trash(for: model)
                    }
                    option(L10n.tr("video.close.close")) {
                        RecordingEditorWindow.close(for: model)
                    }
                }
            }
            .padding(18)
            .frame(width: 340)
            .background(RoundedRectangle(cornerRadius: Radius.xl, style: .continuous).fill(Theme.panel).shadow(color: Theme.shadow, radius: 10, y: 5))
            .transition(.scale(scale: 0.95).combined(with: .opacity))
        }
        .transition(.opacity)
    }

    private func dismiss() {
        withAnimation(Theme.spring) { model.showsCloseDialog = false }
    }

    private func option(_ title: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(PillButtonStyle(prominent: prominent))
    }
}
