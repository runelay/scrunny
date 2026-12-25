import AppKit
import SwiftUI

struct EditorView: View {
    @ObservedObject var model: EditorModel
    let onCopy: () -> Void
    let onCopyForAgent: () -> Void
    let onSave: () -> Void
    let onSlices: () -> Void
    let onKeyCommand: (NSEvent) -> Bool
    let onCanvasCreated: (CanvasView) -> Void
    @ObservedObject private var library = Library.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var showsCreator = false
    @State private var showsTextures = false
    @State private var showsStickers = false
    @State private var showsFormat = false
    @State private var showsSplit = false
    @FocusState private var noteFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack(alignment: .bottom) {
                CanvasRepresentable(model: model, onKeyCommand: onKeyCommand, onCreated: onCanvasCreated)
                    .background(Theme.canvas)
                if model.tool == .position, model.selectedStickerID != nil {
                    VStack {
                        StickerBar(model: model)
                            .padding(.top, 12)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                if let step = model.selectedAnnotation, step.kind == .step {
                    VStack {
                        noteField(step)
                            .padding(.top, 12)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                if let toast = model.toast {
                    Text(toast)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.primaryText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.panel).shadow(color: Theme.shadow, radius: 6, y: 3))
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(Theme.spring, value: model.selectedStickerID)
            .animation(Theme.spring, value: model.selectedID)
            .animation(Theme.spring, value: model.tool)
            .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .inspectFrame("editor.canvas")
            .padding(.horizontal, 10)
            bottomBar
        }
        .background(WindowGlass())
        .ignoresSafeArea()
        .onChange(of: model.noteFocusRequests) { _ in
            DispatchQueue.main.async { noteFocused = true }
        }
    }

    private func noteField(_ step: Annotation) -> some View {
        HStack(spacing: 8) {
            Text(step.text)
                .font(.system(size: 11, weight: .bold).monospacedDigit())
                .foregroundStyle(Color.white)
                .frame(minWidth: 20, minHeight: 20)
                .background(Circle().fill(Color(nsColor: step.color)))
            TextField(L10n.tr("editor.note.placeholder"), text: Binding(
                get: { model.selectedAnnotation?.note ?? "" },
                set: { model.setSelectedNote($0) }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .focused($noteFocused)
            .onSubmit { noteFocused = false }
        }
        .padding(.horizontal, 8)
        .frame(width: 340, height: 34)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.floating).shadow(color: Theme.shadow, radius: 6, y: 3))
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 2) {
                ForEach(Tool.allCases) { tool in
                    Button {
                        model.selectTool(tool)
                    } label: {
                        Image(systemName: tool.symbol)
                            .font(.system(size: 14, weight: .medium))
                    }
                    .buttonStyle(ToolButtonStyle(isActive: model.tool == tool))
                    .help(tool.title)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.control))

            HStack(spacing: 6) {
                ForEach(PaletteColor.allCases) { color in
                    Button {
                        model.selectColor(color)
                    } label: {
                        Circle()
                            .fill(Color(nsColor: color.nsColor))
                            .frame(width: 16, height: 16)
                            .padding(1.5)
                            .background(Circle().fill(color == (colorScheme == .dark ? .black : .white) ? Theme.ring : Color.clear))
                            .padding(1.5)
                            .background(
                                Circle().fill(model.color == color ? Theme.ring : Color.clear)
                            )
                            .scaleEffect(model.color == color ? 1.08 : 1)
                            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: model.color)
                    }
                    .buttonStyle(ClickableButtonStyle())
                    .help("\(color.title) (\(color.shortcut))")
                }
            }

            HStack(spacing: 2) {
                ForEach(StrokeSize.allCases) { size in
                    Button {
                        model.selectStrokeSize(size)
                    } label: {
                        Circle()
                            .fill(Theme.primaryText)
                            .frame(width: size.dotSize, height: size.dotSize)
                    }
                    .buttonStyle(ToolButtonStyle(isActive: model.strokeSize == size))
                    .help("\(size.title) ([ / ])")
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.control))

            HStack(spacing: 2) {
                Button {
                    model.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(ToolButtonStyle(isActive: false))
                .disabled(!model.canUndo)
                .opacity(model.canUndo ? 1 : 0.4)
                .help(L10n.tr("editor.undo.help"))

                Button {
                    model.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(ToolButtonStyle(isActive: false))
                .disabled(!model.canRedo)
                .opacity(model.canRedo ? 1 : 0.4)
                .help(L10n.tr("editor.redo.help"))
            }
        }
        .fixedSize()
        .inspectFrame("editor.top.content")
        .frame(maxWidth: .infinity)
        .frame(height: EditorWindow.topBarHeight)
        .background(WindowDragArea())
        .inspectFrame("editor.top.bar")
    }

    private var bottomBar: some View {
        CenteredBarLayout {
            HStack(spacing: 8) {
            texturesButton
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(BackgroundStyle.all, content: swatch)
                    ForEach(extraBackgrounds, content: swatch)
                    Button {
                        showsCreator.toggle()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 22, height: 22)
                            .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Theme.control))
                    }
                    .buttonStyle(ClickableButtonStyle())
                    .keyboardShortcut("n", modifiers: .command)
                    .help(L10n.tr("background.create") + " (⌘N)")
                    .popover(isPresented: $showsCreator, arrowEdge: .top) {
                        BackgroundCreator { style in
                            withAnimation(Theme.spring) { model.background = style }
                            showsCreator = false
                        }
                        .padding(14)
                        .frame(width: 300)
                    }
                    Rectangle().fill(Theme.hairline).frame(width: 1, height: 18).padding(.horizontal, 4)
                    BarIconButton(symbol: "cube.transparent", help: L10n.tr("editor.stickers") + " (⌘G)", isActive: !model.composition.stickers.isEmpty) {
                        showsStickers.toggle()
                    }
                    .keyboardShortcut("g", modifiers: .command)
                    .popover(isPresented: $showsStickers, arrowEdge: .top) {
                        StickerShelf(model: model, library: library)
                            .padding(14)
                            .frame(width: 300)
                    }
                }
            }
            .inspectFrame("editor.bottom.leading")
            }

            HStack(spacing: 16) {
            sliderControl(title: L10n.tr("background.frame.padding"), value: $model.padding, range: 0...160)
                .disabled(model.background.isNone)
                .opacity(model.background.isNone ? 0.4 : 1)
            Toggle(isOn: Binding(get: { model.proportionalPadding ?? false }, set: { model.proportionalPadding = $0 })) {
                Text(L10n.tr("background.frame.proportional.short"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)
            .clickableCursor()
            .help(L10n.tr("background.frame.proportional.help"))
            .disabled(model.background.isNone)
            .opacity(model.background.isNone ? 0.4 : 1)
            sliderControl(title: L10n.tr("background.frame.corners"), value: $model.cornerRadius, range: 0...40)
                .disabled(model.background.isNone)
                .opacity(model.background.isNone ? 0.4 : 1)

            Button {
                library.setDefaultFrame(model.frame)
                model.showToast(L10n.tr("editor.default_background.toast"))
            } label: {
                Image(systemName: library.defaultFrame == model.frame ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ClickableButtonStyle())
            .keyboardShortcut("d", modifiers: .command)
            .help(L10n.tr("editor.default_background.help") + " (⌘D)")

            BarIconButton(symbol: "aspectratio", help: L10n.tr("editor.format.help") + " (⌘F)", isActive: model.composition.aspect != .auto) {
                showsFormat.toggle()
            }
            .keyboardShortcut("f", modifiers: .command)
            .popover(isPresented: $showsFormat, arrowEdge: .top) {
                FormatPanel(model: model)
                    .padding(14)
                    .frame(width: 280)
            }
            }
            .fixedSize()
            .inspectFrame("editor.bottom.center")

            HStack(spacing: 8) {
            ZStack {
                Image(systemName: "hand.draw")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 34, height: 30)
                .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
                DragSourceRepresentable(model: model)
            }
            .fixedSize(horizontal: true, vertical: true)
            .help(L10n.tr("editor.drag.help"))

            BarIconButton(symbol: "rectangle.split.3x1", help: L10n.tr("editor.split.title") + " (⌘E)") {
                showsSplit.toggle()
            }
            .keyboardShortcut("e", modifiers: .command)
            .popover(isPresented: $showsSplit, arrowEdge: .top) {
                SplitPanel(model: model) {
                    showsSplit = false
                    onSlices()
                }
                .padding(14)
                .frame(width: 300)
            }

            Button(action: onSave) {
                Label(L10n.tr("editor.save"), systemImage: "square.and.arrow.down")
            }
            .buttonStyle(PillButtonStyle(prominent: false))
            .help(L10n.tr("editor.save.help"))

            BarIconButton(symbol: "sparkles", help: L10n.tr("editor.copy_agent.help"), action: onCopyForAgent)

            Button(action: onCopy) {
                Label(L10n.tr("common.copy"), systemImage: "doc.on.doc")
            }
            .buttonStyle(PillButtonStyle(prominent: true))
            .help(L10n.tr("editor.copy.help"))
            }
            .fixedSize()
            .inspectFrame("editor.bottom.trailing")
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .inspectFrame("editor.bottom.bar")
    }

    private var extraBackgrounds: [BackgroundStyle] {
        let list = library.customBackgrounds
        let isListed = model.background.texture != nil || library.backgrounds.contains { $0.id == model.background.id }
        return isListed ? list : list + [model.background]
    }

    private func swatch(_ style: BackgroundStyle) -> some View {
        BackgroundSwatch(style: style, isSelected: model.background.id == style.id, size: 22) {
            withAnimation(Theme.spring) { model.background = style }
        }
    }

    private var texturesButton: some View {
        let isSelected = model.background.texture != nil
        return Button {
            showsTextures.toggle()
        } label: {
            HStack(spacing: 5) {
                Color.clear
                    .frame(width: 35, height: 22)
                    .overlay { BackgroundFill(style: isSelected ? model.background : BackgroundStyle.texture(TextureSpec.all[0]), maxPixel: 240) }
                    .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                    .padding(3)
                    .background(RoundedRectangle(cornerRadius: Radius.sm + 3, style: .continuous).fill(isSelected ? Theme.ring : Color.clear))
                Image(systemName: "chevron.up")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ClickableButtonStyle())
        .keyboardShortcut("t", modifiers: .command)
        .help(L10n.tr("background.textures") + " (⌘T)")
        .accessibilityLabel(L10n.tr("background.textures"))
        .popover(isPresented: $showsTextures, arrowEdge: .top) {
            TextureGallery(selectedID: model.background.id) { style in
                withAnimation(Theme.spring) { model.background = style }
            }
            .localizedRoot()
        }
    }

    private func sliderControl(title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
            Slider(value: value, in: range)
                .controlSize(.small)
                .frame(width: 76)
                .clickableCursor()
        }
    }
}
