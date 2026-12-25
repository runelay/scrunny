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
        } else {
            BackgroundFill(style: style)
        }
    }
}

struct TextureFill: View {
    let spec: TextureSpec
    let maxPixel: Int
    @State private var loaded: (id: String, image: CGImage)?

    private var image: CGImage? {
        BackgroundImages.cachedTexture(spec, maxPixel: maxPixel) ?? (loaded?.id == spec.id ? loaded?.image : nil)
    }

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 2).resizable().scaledToFill()
            } else {
                BackgroundStyle.texture(spec).swiftUIGradient
            }
        }
        .task(id: spec.id) {
            guard image == nil else { return }
            let spec = spec
            let maxPixel = maxPixel
            let made = await Task.detached(priority: .userInitiated) { BackgroundImages.texture(spec, maxPixel: maxPixel) }.value
            loaded = made.map { (spec.id, $0) }
        }
    }
}

struct WideTile<Fill: View>: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let fill: () -> Fill

    var body: some View {
        Button(action: action) {
            Color.clear
                .aspectRatio(TextureArt.aspect, contentMode: .fit)
                .overlay { fill() }
                .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                .padding(3)
                .background(RoundedRectangle(cornerRadius: Radius.sm + 3, style: .continuous).fill(isSelected ? Theme.ring : Color.clear))
                .animation(Theme.spring, value: isSelected)
                .contentShape(Rectangle())
        }
        .buttonStyle(ClickableButtonStyle())
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct TextureTile: View {
    let style: BackgroundStyle
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        WideTile(title: style.displayName, isSelected: isSelected, action: action) {
            BackgroundFill(style: style, maxPixel: 240)
        }
    }
}

struct ColorsTile: View {
    let styles: [BackgroundStyle]
    let selectedID: String?
    let onPick: (BackgroundStyle) -> Void
    @State private var showsColors = false

    var body: some View {
        let selected = styles.first { $0.id == selectedID }
        WideTile(title: L10n.tr("background.colors"), isSelected: selected != nil) {
            showsColors.toggle()
        } fill: {
            ZStack(alignment: .bottomTrailing) {
                if let selected {
                    BackgroundFill(style: selected)
                } else {
                    HStack(spacing: 0) {
                        ForEach(BackgroundStyle.all.filter { !$0.isNone }.prefix(6)) { BackgroundFill(style: $0) }
                    }
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(Color.black.opacity(0.45)))
                    .padding(4)
            }
        }
        .popover(isPresented: $showsColors, arrowEdge: .bottom) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(40), spacing: 6), count: 4), spacing: 6) {
                ForEach(styles) { style in
                    BackgroundSwatch(style: style, isSelected: style.id == selectedID) { onPick(style) }
                }
            }
            .padding(12)
            .localizedRoot()
        }
    }
}

struct TextureGallery: View {
    let selectedID: String?
    let onPick: (BackgroundStyle) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2), alignment: .leading, spacing: 10) {
            ForEach(TextureFamily.allCases) { family in
                VStack(alignment: .leading, spacing: 3) {
                    Text(family.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.leading, 3)
                    HStack(spacing: 2) {
                        ForEach(BackgroundStyle.textures(family)) { style in
                            TextureTile(style: style, isSelected: style.id == selectedID) { onPick(style) }
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 620)
    }
}

extension TextureFamily {
    var title: String { L10n.tr("background.texture.family.\(rawValue)") }

    var symbol: String {
        switch self {
        case .liquid: return "drop"
        case .ascii: return "number"
        case .glass: return "square.split.2x1"
        case .chrome: return "sparkles"
        case .silk: return "wind"
        case .halftone: return "circle.grid.3x3"
        case .halo: return "sun.max"
        case .ray: return "line.diagonal"
        case .crystal: return "triangle"
        case .landscape: return "leaf"
        case .flow: return "point.topleft.down.curvedto.point.bottomright.up"
        case .cosmos: return "moon.stars"
        }
    }
}

struct BackgroundPicker: View {
    @ObservedObject var library: Library
    let selectedID: String?
    var columns: Int?
    var styles: [BackgroundStyle]?
    var textureColumns = 8
    let onPick: (BackgroundStyle) -> Void
    @State private var showsCreator = false

    private var gallery: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: textureColumns), alignment: .leading, spacing: 2) {
            ForEach(TextureFamily.allCases.flatMap(BackgroundStyle.textures)) { style in
                TextureTile(style: style, isSelected: style.id == selectedID) { onPick(style) }
            }
            WideTile(title: BackgroundStyle.none.displayName, isSelected: selectedID == BackgroundStyle.none.id) {
                onPick(.none)
            } fill: {
                symbol("nosign")
            }
            ColorsTile(styles: library.backgrounds.filter { !$0.isNone && $0.imageFile == nil }, selectedID: selectedID, onPick: onPick)
            ForEach(library.customBackgrounds.filter { $0.imageFile != nil }) { style in
                TextureTile(style: style, isSelected: style.id == selectedID) { onPick(style) }
                    .contextMenu {
                        Button(L10n.tr("background.remove")) { library.removeCustomBackground(style) }
                    }
            }
            WideTile(title: L10n.tr("background.create"), isSelected: false) {
                withAnimation(Theme.spring) { showsCreator.toggle() }
            } fill: {
                symbol(showsCreator ? "xmark" : "plus")
            }
        }
    }

    private func symbol(_ name: String) -> some View {
        ZStack {
            Theme.control
            Image(systemName: name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private var gridItems: [GridItem] {
        guard let columns else { return [GridItem(.adaptive(minimum: 40, maximum: 40), spacing: 6)] }
        return Array(repeating: GridItem(.flexible(), spacing: 6), count: columns)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let styles {
                LazyVGrid(columns: gridItems, alignment: .leading, spacing: 6) {
                    ForEach(styles) { style in
                        BackgroundSwatch(style: style, isSelected: style.id == selectedID) { onPick(style) }
                    }
                }
            } else {
                gallery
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
            .toggleStyle(SwitchToggleStyle())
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
    var showsKeys = false
    let onRecord: (HotKeySpec) -> Void
    @State private var monitor: Any?
    @State private var hint = false

    var body: some View {
        Button {
            monitor == nil ? start() : stop()
        } label: {
            if showsKeys, monitor == nil {
                KeyCaps(label: center.spec.label)
            } else {
                Text(monitor == nil ? center.spec.label : (hint ? L10n.tr("setup.hotkey.hint") : L10n.tr("setup.hotkey.prompt")))
                    .frame(minWidth: 96)
            }
        }
        .buttonStyle(PillButtonStyle(height: showsKeys ? 40 : 30))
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
