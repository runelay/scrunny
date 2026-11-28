import AppKit
import SwiftUI

struct EditorView: View {
    @ObservedObject var model: EditorModel
    let onCopy: () -> Void
    let onSave: () -> Void
    let onKeyCommand: (NSEvent) -> Bool
    let onCanvasCreated: (CanvasView) -> Void
    @ObservedObject private var library = Library.shared
    @State private var showsCreator = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack(alignment: .bottom) {
                CanvasRepresentable(model: model, onKeyCommand: onKeyCommand, onCreated: onCanvasCreated)
                    .background(Theme.canvas)
                if let toast = model.toast {
                    Text(toast)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.primaryText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.black.opacity(0.75)))
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .inspectFrame("editor.canvas")
            .padding(.horizontal, 10)
            bottomBar
        }
        .background(Theme.window)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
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
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.control))

            HStack(spacing: 6) {
                ForEach(PaletteColor.allCases) { color in
                    Button {
                        model.selectColor(color)
                    } label: {
                        Circle()
                            .fill(Color(nsColor: color.nsColor))
                            .frame(width: 16, height: 16)
                            .padding(1.5)
                            .background(Circle().fill(color == .black ? Color.white.opacity(0.34) : Color.clear))
                            .padding(1.5)
                            .background(
                                Circle().fill(model.color == color ? Color.white.opacity(0.28) : Color.clear)
                            )
                            .scaleEffect(model.color == color ? 1.08 : 1)
                            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: model.color)
                    }
                    .buttonStyle(ClickableButtonStyle())
                    .help(color.title)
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
                    .help(size.title)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.control))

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
                .help("Desfazer (⌘Z)")

                Button {
                    model.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(ToolButtonStyle(isActive: false))
                .disabled(!model.canRedo)
                .opacity(model.canRedo ? 1 : 0.4)
                .help("Refazer (⌘⇧Z)")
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
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(editorBackgrounds) { style in
                        BackgroundSwatch(style: style, isSelected: model.background.id == style.id, size: 22) {
                            withAnimation(Theme.spring) { model.background = style }
                        }
                    }
                    Button {
                        showsCreator.toggle()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 22, height: 22)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.control))
                    }
                    .buttonStyle(ClickableButtonStyle())
                    .help("Criar fundo")
                    .popover(isPresented: $showsCreator, arrowEdge: .top) {
                        BackgroundCreator { style in
                            withAnimation(Theme.spring) { model.background = style }
                            showsCreator = false
                        }
                        .padding(14)
                        .frame(width: 300)
                    }
                }
            }
            .inspectFrame("editor.bottom.leading")

            HStack(spacing: 16) {
            sliderControl(title: "Margem", value: $model.padding, range: 0...160)
                .disabled(model.background.isNone)
                .opacity(model.background.isNone ? 0.4 : 1)
            sliderControl(title: "Cantos", value: $model.cornerRadius, range: 0...40)
                .disabled(model.background.isNone)
                .opacity(model.background.isNone ? 0.4 : 1)

            Button {
                library.setDefaultFrame(model.frame)
                model.showToast("Fundo padrão das novas capturas")
            } label: {
                Image(systemName: library.defaultFrame == model.frame ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ClickableButtonStyle())
            .help("Usar como fundo padrão")
            }
            .fixedSize()
            .inspectFrame("editor.bottom.center")

            HStack(spacing: 8) {
            ZStack {
                Image(systemName: "hand.draw")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 34, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.control))
                DragSourceRepresentable(model: model)
            }
            .fixedSize(horizontal: true, vertical: true)
            .help("Arraste a imagem para outro app")

            Button(action: onSave) {
                Label("Salvar", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(PillButtonStyle(prominent: false))
            .help("Salvar na Mesa (⌘S)")

            Button(action: onCopy) {
                Label("Copiar", systemImage: "doc.on.doc")
            }
            .buttonStyle(PillButtonStyle(prominent: true))
            .help("Copiar e fechar (⌘C)")
            }
            .fixedSize()
            .inspectFrame("editor.bottom.trailing")
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .inspectFrame("editor.bottom.bar")
    }

    private var editorBackgrounds: [BackgroundStyle] {
        let list = library.backgrounds
        return list.contains { $0.id == model.background.id } ? list : list + [model.background]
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
