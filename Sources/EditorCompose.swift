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

    private var currentPreset: PlacementPreset? {
        let scene = model.scene
        let canvas = scene.canvasSize
        let fit = scene.fitSize
        let current = model.composition.placement
        let tolerance = 0.0001
        return PlacementPreset.allCases.first { preset in
            let target = preset.placement(canvas: canvas, fit: fit)
            return abs(current.x - target.x) < tolerance && abs(current.y - target.y) < tolerance && abs(current.scale - target.scale) < tolerance
        }
    }

    var body: some View {
        let selected = currentPreset
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                heading(L10n.tr("editor.format.title"))
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        aspectButton(.auto)
                        aspectButton(.xCarousel)
                    }
                    HStack(spacing: 6) {
                        ForEach([CanvasAspect.wide, .classic, .square, .portrait, .story]) { aspect in
                            aspectButton(aspect)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    heading(L10n.tr("editor.position.title"))
                    Spacer(minLength: 6)
                    Text(selected?.title ?? L10n.tr("editor.position.custom"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                HStack(spacing: 6) {
                    ForEach(PlacementPreset.allCases) { preset in
                        FormatOption(title: preset.title, selected: preset == selected, height: 40) {
                            withAnimation(Theme.spring) { model.applyPreset(preset) }
                        } label: {
                            PlacementThumbnail(preset: preset)
                        }
                    }
                }
                positionHint.padding(.top, 2)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.primaryText)
            .accessibilityAddTraits(.isHeader)
    }

    private func aspectButton(_ aspect: CanvasAspect) -> some View {
        let named = aspect == .auto || aspect == .xCarousel
        return FormatOption(title: aspect.title, selected: model.composition.aspect == aspect, height: named ? 32 : 52) {
            model.setAspect(aspect)
        } label: {
            if named {
                HStack(spacing: 6) {
                    Image(systemName: aspect == .auto ? "viewfinder" : "rectangle.split.3x1")
                    Text(aspect.title)
                }
                .font(.system(size: 12, weight: .medium))
            } else if let ratio = aspect.ratio {
                VStack(spacing: 4) {
                    let outline = RoundedRectangle(cornerRadius: Radius.xs * 0.65, style: .continuous)
                    outline.fill(.foreground).opacity(0.12)
                        .overlay(outline.strokeBorder(lineWidth: 1.35))
                        .frame(width: min(24, 20 * ratio), height: min(20, 24 / ratio))
                        .frame(height: 20)
                    Text(aspect.title)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                }
            }
        }
        .inspectFrame("format.\(aspect.rawValue)")
    }

    private var positionHint: some View {
        HStack(spacing: 8) {
            Text(verbatim: "M")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 21)
                .background(Theme.control, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
            Text(L10n.tr("editor.position.gestures"))
                .font(.system(size: 11))
                .lineSpacing(1)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.secondaryText)
        .help(L10n.tr("editor.position.hint"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.tr("editor.position.hint"))
    }
}

private struct FormatOption<Label: View>: View {
    let title: String
    let selected: Bool
    let height: CGFloat
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            label()
                .foregroundStyle(selected ? Theme.accentInk : (hovered ? Theme.primaryText : Theme.secondaryText))
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: height)
                .background(
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .fill(selected ? Theme.badgeFill : (hovered ? Theme.controlActive : Theme.control))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .onHover { hovered = $0 }
        .animation(Theme.spring, value: selected)
        .animation(.easeOut(duration: 0.12), value: hovered)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PlacementThumbnail: View {
    let preset: PlacementPreset

    private var image: CGRect {
        switch preset {
        case .center: return CGRect(x: 7, y: 5, width: 16, height: 12)
        case .large: return CGRect(x: 3, y: 2.5, width: 24, height: 17)
        case .bleedRight: return CGRect(x: 6, y: 4, width: 28, height: 14)
        case .bleedBottom: return CGRect(x: 5, y: 5, width: 20, height: 21)
        case .corner: return CGRect(x: 7, y: 6, width: 27, height: 20)
        }
    }

    var body: some View {
        let canvas = RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
        canvas.fill(.foreground).opacity(0.18)
            .frame(width: 30, height: 22)
            .overlay(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Radius.xs * 0.55, style: .continuous)
                    .fill(.foreground)
                    .opacity(0.85)
                    .frame(width: image.width, height: image.height)
                    .offset(x: image.minX, y: image.minY)
            }
            .clipShape(canvas)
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
