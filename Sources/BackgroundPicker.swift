import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct BackgroundSwatch: View {
    let style: BackgroundStyle
    let isSelected: Bool
    var size: CGFloat = 34
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            fill
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: size * 0.3 + 3, style: .continuous)
                        .fill(isSelected ? Theme.ring : Color.clear)
                )
                .scaleEffect(isSelected ? 1.04 : 1)
                .animation(Theme.spring, value: isSelected)
                .contentShape(Rectangle())
        }
        .buttonStyle(ClickableButtonStyle())
        .help(style.displayName)
        .accessibilityLabel(style.displayName)
        .contextMenu {
            if style.isCustom {
                Button(L10n.tr("background.remove")) { Library.shared.removeCustomBackground(style) }
            }
        }
    }

    @ViewBuilder
    private var fill: some View {
        if style.isNone {
            ZStack {
                Theme.control
                Image(systemName: "nosign")
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
        } else if let file = style.imageFile {
            if let image = BackgroundImages.image(named: file, maxPixel: 96) {
                Image(decorative: image, scale: 2).resizable().scaledToFill()
            } else {
                Theme.controlActive
            }
        } else {
            style.swiftUIGradient
        }
    }
}

struct BackgroundPicker: View {
    @ObservedObject var library: Library
    let selectedID: String?
    var columns: Int?
    var styles: [BackgroundStyle]?
    var allowsCreate = true
    let onPick: (BackgroundStyle) -> Void
    @State private var showsCreator = false

    private var gridItems: [GridItem] {
        guard let columns else { return [GridItem(.adaptive(minimum: 40, maximum: 40), spacing: 6)] }
        return Array(repeating: GridItem(.flexible(), spacing: 6), count: columns)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: gridItems, alignment: .leading, spacing: 6) {
                ForEach(styles ?? library.backgrounds) { style in
                    BackgroundSwatch(style: style, isSelected: style.id == selectedID) { onPick(style) }
                }
                if allowsCreate {
                Button {
                    withAnimation(Theme.spring) { showsCreator.toggle() }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .rotationEffect(.degrees(showsCreator ? 45 : 0))
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
                        .padding(3)
                }
                .buttonStyle(ClickableButtonStyle())
                .help(L10n.tr("background.create"))
                }
            }
            if showsCreator {
                BackgroundCreator { style in
                    withAnimation(Theme.spring) { showsCreator = false }
                    onPick(style)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

struct BackgroundCreator: View {
    enum Mode: String, CaseIterable, Identifiable {
        case solid = "Cor"
        case gradient = "Gradiente"
        case image = "Imagem"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .solid: return L10n.tr("background.mode.solid")
            case .gradient: return L10n.tr("background.mode.gradient")
            case .image: return L10n.tr("background.mode.image")
            }
        }
    }

    let onCreate: (BackgroundStyle) -> Void
    @State private var mode: Mode = .solid
    @State private var first = Color(nsColor: BackgroundStyle.rgb(0x2B2F36))
    @State private var second = Color(nsColor: BackgroundStyle.rgb(0x9AA1AE))
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 2) {
                ForEach(Mode.allCases) { item in
                    Button(item.title) {
                        withAnimation(Theme.spring) { mode = item }
                    }
                    .buttonStyle(ClickableButtonStyle())
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(mode == item ? Theme.primaryText : Theme.secondaryText)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(mode == item ? Theme.controlActive : .clear))
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))

            HStack(spacing: 10) {
                switch mode {
                case .solid:
                    ColorPicker("", selection: $first, supportsOpacity: false).labelsHidden().clickableCursor()
                case .gradient:
                    ColorPicker("", selection: $first, supportsOpacity: false).labelsHidden().clickableCursor()
                    ColorPicker("", selection: $second, supportsOpacity: false).labelsHidden().clickableCursor()
                case .image:
                    Text(failed ? L10n.tr("background.open_failed") : L10n.tr("background.image_note"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
                Button(mode == .image ? L10n.tr("background.choose_image") : L10n.tr("background.add"), action: create)
                    .buttonStyle(PillButtonStyle())
            }
        }
    }

    private func create() {
        switch mode {
        case .solid:
            add(BackgroundStyle.custom(name: BackgroundStyle.solidName, hexColors: [BackgroundStyle.hex(NSColor(first))]))
        case .gradient:
            add(BackgroundStyle.custom(name: BackgroundStyle.gradientName, hexColors: [NSColor(first), NSColor(second)].map(BackgroundStyle.hex)))
        case .image:
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.image]
            panel.allowsMultipleSelection = false
            panel.prompt = L10n.tr("background.use")
            guard panel.runModal() == .OK, let url = panel.url else { return }
            if let style = Library.shared.importBackgroundImage(from: url) {
                failed = false
                onCreate(style)
            } else {
                failed = true
            }
        }
    }

    private func add(_ style: BackgroundStyle) {
        Library.shared.addCustomBackground(style)
        onCreate(style)
    }
}

struct FrameSliders: View {
    @Binding var frame: FrameSettings

    var body: some View {
        VStack(spacing: 8) {
            row(L10n.tr("background.frame.padding"), value: $frame.padding, range: 0...160)
            row(L10n.tr("background.frame.corners"), value: $frame.cornerRadius, range: 0...40)
            Toggle(isOn: Binding(get: { frame.isProportional }, set: { frame.proportionalPadding = $0 })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("background.frame.proportional"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                    Text(L10n.tr("background.frame.proportional.help"))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.dimText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .clickableCursor()
        }
        .disabled(frame.background.isNone)
        .opacity(frame.background.isNone ? 0.4 : 1)
    }

    private func row(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 52, alignment: .leading)
            Slider(value: value, in: range).controlSize(.small).clickableCursor()
        }
    }
}

struct HotKeyRecorder: View {
    @ObservedObject var center: HotKeyCenter = .shared
    let onRecord: (HotKeySpec) -> Void
    @State private var monitor: Any?
    @State private var hint = false

    var body: some View {
        Button {
            monitor == nil ? start() : stop()
        } label: {
            Text(monitor == nil ? center.spec.label : (hint ? L10n.tr("setup.hotkey.hint") : L10n.tr("setup.hotkey.prompt")))
                .frame(minWidth: 96)
        }
        .buttonStyle(PillButtonStyle())
        .help(L10n.tr("setup.hotkey.help"))
        .onDisappear(perform: stop)
    }

    private func start() {
        HotKeyCenter.all.forEach { $0.suspend() }
        hint = false
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stop()
            } else if let spec = HotKeySpec(event: event) {
                stop()
                onRecord(spec)
            } else {
                hint = true
            }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        HotKeyCenter.all.forEach { $0.register() }
    }
}
