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
    @ObservedObject private var library = Library.shared

    var body: some View {
        VStack(spacing: 0) {
            topBar
            HStack(alignment: .top, spacing: 0) {
                stage
                    .padding(.leading, 10)
                RecordingInspector(model: model, library: library)
                    .frame(width: 288)
                    .disabled(model.phase != .ready)
            }
            RecordingTimelineView(model: model)
                .frame(height: 178)
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 16)
                .disabled(model.phase != .ready)
                .opacity(model.phase == .ready ? 1 : 0.4)
        }
        .background(Theme.window)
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
                .disabled(model.phase != .ready)
                .help(L10n.tr("video.export.help"))
                .popover(isPresented: $model.showsExport, arrowEdge: .bottom) {
                    RecordingExportPopover(model: model)
                        .localizedRoot()
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
        .frame(height: RecordingEditorWindow.topBarHeight)
        .background(WindowDragArea())
    }

    private var stage: some View {
        ZStack {
            Theme.canvas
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
                    .shadow(color: Theme.shadow, radius: 14, y: 6)
                    .padding(28)
                    .contentShape(Rectangle())
                    .onTapGesture { model.togglePlay() }
                    .help(L10n.tr("video.player.help"))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
