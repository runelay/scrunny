import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ComposeTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.dimText)
    }
}

struct ChipButtonStyle: ButtonStyle {
    var isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isActive ? Theme.primaryText : Theme.secondaryText)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .fill(isActive ? Theme.controlActive : (configuration.isPressed ? Theme.controlActive : Theme.control))
            )
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
            .animation(Theme.spring, value: isActive)
            .clickableCursor()
    }
}

struct BarIconButton: View {
    let symbol: String
    let help: String
    var isActive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isActive ? Theme.primaryText : Theme.secondaryText)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(isActive ? Theme.controlActive : Theme.control))
                .contentShape(Rectangle())
        }
        .buttonStyle(ClickableButtonStyle())
        .help(help)
    }
}

struct FormatPanel: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ComposeTitle(text: L10n.tr("editor.format.title"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(CanvasAspect.allCases) { aspect in
                    Button(aspect.title) { model.setAspect(aspect) }
                        .buttonStyle(ChipButtonStyle(isActive: model.composition.aspect == aspect))
                        .inspectFrame("format.\(aspect.rawValue)")
                }
            }
            ComposeTitle(text: L10n.tr("editor.position.title"))
            VStack(spacing: 2) {
                ForEach(PlacementPreset.allCases) { preset in
                    Button {
                        withAnimation(Theme.spring) { model.applyPreset(preset) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: preset.symbol)
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 18)
                            Text(preset.title)
                                .font(.system(size: 12, weight: .medium))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Theme.primaryText)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowButtonStyle())
                }
            }
            Text(L10n.tr("editor.position.hint"))
                .font(.system(size: 11))
                .foregroundStyle(Theme.dimText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .fill(configuration.isPressed ? Theme.controlActive : Theme.control.opacity(0.5))
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
            .clickableCursor()
    }
}

struct PressScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
            .clickableCursor()
    }
}

struct StickerThumb: View {
    let file: String
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control)
            if let image = StickerImages.image(file, maxPixel: 128) {
                Image(decorative: image, scale: 1).resizable().scaledToFit().padding(4)
            }
        }
        .frame(width: size, height: size)
    }
}

struct StickerShelf: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var library: Library
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ComposeTitle(text: L10n.tr("editor.stickers"))
            if library.stickers.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(Theme.secondaryText)
                    Text(L10n.tr("editor.stickers.empty.title"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.primaryText)
                    Text(L10n.tr("editor.stickers.empty.detail"))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.control))
                .transition(.opacity)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44, maximum: 44), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(library.stickers, id: \.self) { file in
                    Button {
                        model.addSticker(file)
                    } label: {
                        StickerThumb(file: file)
                    }
                    .buttonStyle(PressScaleButtonStyle())
                    .help(L10n.tr("editor.stickers.add_to_image"))
                    .contextMenu {
                        Button(L10n.tr("editor.stickers.remove")) { library.removeCustomSticker(file) }
                    }
                }
            }
            HStack {
                Text(failed ? L10n.tr("editor.stickers.open_failed") : L10n.tr("editor.stickers.formats"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.dimText)
                Spacer(minLength: 0)
                Button(L10n.tr("editor.stickers.add"), action: pick)
                    .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
            }
            if !model.composition.stickers.isEmpty {
                ComposeTitle(text: L10n.tr("editor.stickers.in_image"))
                VStack(spacing: 2) {
                    ForEach(model.composition.orderedStickers.reversed()) { sticker in
                        layerRow(sticker)
                    }
                }
            }
        }
    }

    private func layerRow(_ sticker: Sticker) -> some View {
        HStack(spacing: 8) {
            StickerThumb(file: sticker.file, size: 26)
            Text(sticker.front ? L10n.tr("editor.stickers.front") : L10n.tr("editor.stickers.behind"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(sticker.hidden ? Theme.dimText : Theme.primaryText)
            Spacer(minLength: 0)
            Button {
                model.setStickerHidden(sticker.id, hidden: !sticker.hidden)
            } label: {
                Image(systemName: sticker.hidden ? "eye.slash" : "eye")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ClickableButtonStyle())
            .help(sticker.hidden ? L10n.tr("editor.stickers.show") : L10n.tr("editor.stickers.hide"))
        }
        .padding(.horizontal, 6)
        .frame(height: 32)
        .background(
            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                .fill(model.selectedStickerID == sticker.id ? Theme.controlActive : Theme.control.opacity(0.5))
        )
        .contentShape(Rectangle())
        .onTapGesture {
            model.selectTool(.position)
            model.selectedStickerID = sticker.id
        }
        .clickableCursor()
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.tr("editor.stickers.prompt")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let file = library.importSticker(from: url) {
            failed = false
            model.addSticker(file)
        } else {
            failed = true
        }
    }
}

struct StickerBar: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        HStack(spacing: 2) {
            button("rotate.left", L10n.tr("editor.sticker.rotate_left")) { model.editSticker { $0.rotation -= 15 } }
            button("rotate.right", L10n.tr("editor.sticker.rotate_right")) { model.editSticker { $0.rotation += 15 } }
            divider
            button("square.3.layers.3d.top.filled", L10n.tr("editor.sticker.bring_front")) { model.moveSelectedSticker(forward: true) }
            button("square.3.layers.3d.bottom.filled", L10n.tr("editor.sticker.send_back")) { model.moveSelectedSticker(forward: false) }
            divider
            button(model.selectedSticker?.hidden == true ? "eye.slash" : "eye", L10n.tr("editor.stickers.hide")) { model.toggleSelectedStickerHidden() }
            button("trash", L10n.tr("editor.sticker.delete")) { model.deleteSelected() }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.floating).shadow(color: Theme.shadow, radius: 6, y: 3))
    }

    private var divider: some View {
        Rectangle().fill(Theme.hairline).frame(width: 1, height: 16).padding(.horizontal, 3)
    }

    private func button(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
        }
        .buttonStyle(ToolButtonStyle(isActive: false))
        .help(help)
    }
}

struct SplitPanel: View {
    @ObservedObject var model: EditorModel
    let onExport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ComposeTitle(text: L10n.tr("editor.split.title"))
            HStack(spacing: 6) {
                ForEach([2, 3, 4], id: \.self) { count in
                    Button(L10n.tr("editor.split.slices", count)) {
                        withAnimation(Theme.spring) { model.sliceCount = count }
                    }
                    .buttonStyle(ChipButtonStyle(isActive: model.sliceCount == count))
                    .inspectFrame("split.\(count)")
                }
            }
            Text(sizeLabel)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(Theme.secondaryText)
            Text(L10n.tr("editor.split.note"))
                .font(.system(size: 11))
                .foregroundStyle(Theme.dimText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ZStack {
                    Label(L10n.tr("editor.split.drag"), systemImage: "hand.draw")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
                    SlicesDragSourceRepresentable(model: model)
                }
                .fixedSize()
                .help(L10n.tr("editor.split.drag.help"))
                Spacer(minLength: 0)
                Button(action: onExport) {
                    Label(L10n.tr("editor.split.save"), systemImage: "rectangle.split.3x1")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .inspectFrame("split.save")
            }
        }
    }

    private var sizeLabel: String {
        let canvas = model.scene.canvasSize
        let width = Int((canvas.width / CGFloat(model.sliceCount)).rounded())
        return L10n.tr("editor.split.size", model.sliceCount, width, Int(canvas.height))
    }
}

final class SlicesDragSourceView: NSView, NSDraggingSource {
    var model: EditorModel?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        guard let model else { return }
        let urls = model.writeDragSlices()
        guard !urls.isEmpty else { return }
        let location = convert(event.locationInWindow, from: nil)
        let items = urls.enumerated().map { index, url -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let preview = NSImage(contentsOf: url) ?? NSImage()
            let height: CGFloat = 120
            let width = preview.size.height > 0 ? height * preview.size.width / preview.size.height : height
            let frame = NSRect(x: location.x - width / 2 + CGFloat(index) * (width + 4), y: location.y - height / 2, width: width, height: height)
            item.setDraggingFrame(frame, contents: preview)
            return item
        }
        beginDraggingSession(with: items, event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }
}

struct SlicesDragSourceRepresentable: NSViewRepresentable {
    let model: EditorModel

    func makeNSView(context: Context) -> SlicesDragSourceView {
        let view = SlicesDragSourceView()
        view.model = model
        return view
    }

    func updateNSView(_ nsView: SlicesDragSourceView, context: Context) {
        nsView.model = model
    }
}
