import SwiftUI

struct LibraryDialogView: View {
    @ObservedObject var library: Library
    let dialog: LibraryDialog

    var body: some View {
        ZStack {
            Theme.scrim
                .contentShape(Rectangle())
                .onTapGesture { library.dismissDialog() }
            content
                .padding(18)
                .frame(width: isSettings ? 440 : 380)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.panel).shadow(color: Theme.shadow, radius: 10, y: 5))
                .transition(.scale(scale: 0.95).combined(with: .opacity))
        }
        .transition(.opacity)
    }

    private var isSettings: Bool {
        if case .settings = dialog { return true }
        return false
    }

    @ViewBuilder
    private var content: some View {
        switch dialog {
        case .newFolder(let moving):
            FolderNameDialog(
                title: "Nova pasta",
                detail: moving.isEmpty ? nil : "\(Format.captures(moving.count)) vão para ela.",
                confirm: "Criar",
                initial: "",
                onCancel: library.dismissDialog
            ) { name in
                library.createFolder(named: name, moving: moving)
                library.dismissDialog()
            }
        case .renameFolder(let folder):
            FolderNameDialog(title: "Renomear pasta", detail: nil, confirm: "Renomear", initial: (folder as NSString).lastPathComponent, onCancel: library.dismissDialog) { name in
                library.renameFolder(folder, to: name)
                library.dismissDialog()
            }
        case .deleteFolder(let folder, let items):
            VStack(alignment: .leading, spacing: 14) {
                heading(
                    "Apagar a pasta \(folder)?",
                    items.isEmpty ? "Ela está vazia e vai para o Lixo." : "Ela tem \(Format.summary(items)). Escolha o destino das capturas."
                )
                if items.isEmpty {
                    actions {
                        Button("Apagar pasta") { delete(folder, trashing: false) }.buttonStyle(PillButtonStyle(prominent: true))
                    }
                } else {
                    VStack(spacing: 6) {
                        wide("Mover para Sem pasta", prominent: true) { delete(folder, trashing: false) }
                        wide("Enviar tudo para o Lixo") { delete(folder, trashing: true) }
                        wide("Cancelar", action: library.dismissDialog)
                    }
                }
            }
        case .confirmTrash(let title, let items):
            VStack(alignment: .leading, spacing: 14) {
                heading(title, "\(Format.summary(items)) \(items.count == 1 ? "vai" : "vão") para o Lixo do macOS.")
                actions {
                    Button("Enviar para o Lixo") {
                        library.dismissDialog()
                        library.trash(items)
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))
                }
            }
        case .background(let items):
            VStack(alignment: .leading, spacing: 14) {
                heading("Mudar fundo", Format.captures(items.count))
                BackgroundPicker(library: library, selectedID: nil) { style in
                    library.applyBackground(style, to: items.map(\.url))
                }
                actions(cancel: "Fechar") { EmptyView() }
            }
        case .organize(let plan):
            VStack(alignment: .leading, spacing: 14) {
                heading("Organizar agora", "\(Format.captures(plan.moves.count)) de Sem pasta vão para \(plan.summary.count == 1 ? "1 pasta" : "\(plan.summary.count) pastas").")
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(plan.summary, id: \.path) { entry in
                            HStack {
                                Text(entry.path.replacingOccurrences(of: "/", with: " / ")).lineLimit(1)
                                Spacer(minLength: 8)
                                Text("\(entry.count)").monospacedDigit().foregroundStyle(Theme.dimText)
                            }
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.primaryText)
                        }
                    }
                }
                .frame(height: min(CGFloat(plan.summary.count) * 22, 200))
                actions {
                    Button("Organizar") {
                        library.dismissDialog()
                        library.organize(plan)
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))
                }
            }
        case .settings:
            SettingsDialog(library: library)
        }
    }

    private func delete(_ folder: String, trashing: Bool) {
        library.dismissDialog()
        library.deleteFolder(folder, trashingCaptures: trashing)
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        DialogHeading(title: title, detail: detail)
    }

    private func actions<Content: View>(cancel: String = "Cancelar", @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            Button(cancel, action: library.dismissDialog).buttonStyle(PillButtonStyle())
            content()
        }
    }

    private func wide(_ title: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(PillButtonStyle(prominent: prominent))
    }
}

struct DialogHeading: View {
    let title: String
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            if let detail {
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct FolderNameDialog: View {
    let title: String
    let detail: String?
    let confirm: String
    let onCancel: () -> Void
    let onConfirm: (String) -> Void
    @State private var name: String
    @FocusState private var isFocused: Bool

    init(
        title: String,
        detail: String?,
        confirm: String,
        initial: String,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping (String) -> Void
    ) {
        self.title = title
        self.detail = detail
        self.confirm = confirm
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        _name = State(initialValue: initial)
    }

    private var isValid: Bool { LibraryDisk.sanitizedFolderName(name) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DialogHeading(title: title, detail: detail)
            TextField("Nome da pasta", text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isFocused)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.control))
                .onSubmit(submit)
                .onAppear { isFocused = true }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Cancelar", action: onCancel).buttonStyle(PillButtonStyle())
                Button(confirm, action: submit).buttonStyle(PillButtonStyle(prominent: true)).disabled(!isValid)
            }
        }
    }

    private func submit() {
        if isValid { onConfirm(name) }
    }
}

struct SettingsDialog: View {
    @ObservedObject var library: Library
    @ObservedObject private var hotKey = HotKeyCenter.shared
    @ObservedObject private var health = SetupHealth.shared
    @ObservedObject private var preferences = AppPreferences.shared
    @State private var message: String?

    private var frame: Binding<FrameSettings> {
        Binding(get: { library.defaultFrame }, set: { library.setDefaultFrame($0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
            UpdateCard()
            DialogHeading(title: "Fundo padrão", detail: "Vale para as novas capturas.")
            BackgroundPicker(library: library, selectedID: library.defaultFrame.background.id) { style in
                frame.wrappedValue.background = style
            }
            FrameSliders(frame: frame)
            DialogHeading(title: "Depois da captura", detail: nil)
            SegmentedChoice(options: AfterCapture.allCases, selection: library.afterCapture, title: \.title) { library.afterCapture = $0 }
            Toggle("Copiar sem a moldura", isOn: $library.copiesOriginal)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Theme.silver)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.primaryText)
                .clickableCursor()
            DialogHeading(title: "Atalho", detail: message)
            HStack(spacing: 8) {
                HotKeyRecorder { message = ShortcutActions.use($0) }
                if hotKey.spec == HotKeyConfig.standard, health.shortcutReady {
                    Button("Devolver ⌘⇧4 ao macOS") { message = ShortcutActions.returnStandardToSystem() }
                        .buttonStyle(PillButtonStyle())
                } else {
                    Button("Usar ⌘⇧4 no Scrunny") { message = ShortcutActions.useStandard() }
                        .buttonStyle(PillButtonStyle())
                }
            }
            DialogHeading(title: "Organização", detail: "Cada captura vai para a pasta do app ou do site.")
            Toggle("Organizar sozinho", isOn: Binding(get: { library.autoOrganize }, set: { library.setAutoOrganize($0) }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Theme.silver)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.primaryText)
                .clickableCursor()
            RulesEditor(library: library)
            DialogHeading(title: "Aparência", detail: nil)
            SegmentedChoice(options: AppearanceMode.allCases, selection: preferences.appearance, title: \.title) { mode in
                withAnimation(Theme.spring) { preferences.appearance = mode }
            }
            Toggle("Mostrar no Dock", isOn: $preferences.showsInDock)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Theme.silver)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.primaryText)
                .clickableCursor()
            Text("Desligado, o Scrunny fica só na barra de menus e aparece no Dock enquanto uma janela dele está aberta.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.dimText)
                .fixedSize(horizontal: false, vertical: true)
            DialogHeading(title: "Atualizações", detail: nil)
            UpdateSettings()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: Inspector.tallSettings ? 1100 : 430)
            HStack {
                LoginToggle()
                Spacer(minLength: 0)
                Button("Fechar", action: library.dismissDialog).buttonStyle(PillButtonStyle(prominent: true))
            }
        }
    }
}

struct RulesEditor: View {
    @ObservedObject var library: Library
    @State private var kind: OrganizeRule.Kind = .titleContains
    @State private var pattern = ""
    @State private var folder = ""

    private var isValid: Bool {
        !pattern.trimmingCharacters(in: .whitespaces).isEmpty && !Organizer.folderComponents(folder).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(library.rules) { rule in
                HStack(spacing: 6) {
                    Text("\(rule.kind.title) “\(rule.pattern)” → \(rule.folder)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.primaryText)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button {
                        withAnimation(Theme.spring) { library.setRules(library.rules.filter { $0.id != rule.id }) }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.secondaryText).frame(width: 20, height: 20)
                    }
                    .buttonStyle(ClickableButtonStyle())
                    .accessibilityLabel("Remover regra")
                }
            }
            HStack(spacing: 6) {
                Button(kind.title) { kind = kind == .app ? .titleContains : .app }
                    .buttonStyle(PillButtonStyle(height: 28, fontSize: 11.5))
                    .fixedSize()
                    .help("Alternar entre título e app")
                field(kind == .app ? "Figma" : "fatura", text: $pattern)
                Image(systemName: "arrow.right").font(.system(size: 9)).foregroundStyle(Theme.dimText)
                field("Pasta", text: $folder)
                Button("Criar") {
                    withAnimation(Theme.spring) {
                        library.setRules(library.rules + [OrganizeRule(
                            kind: kind,
                            pattern: pattern.trimmingCharacters(in: .whitespaces),
                            folder: Organizer.folderComponents(folder).joined(separator: "/")
                        )])
                    }
                    pattern = ""
                    folder = ""
                }
                .buttonStyle(PillButtonStyle(height: 28, fontSize: 11.5))
                .fixedSize()
                .disabled(!isValid)
            }
        }
    }

    private func field(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.control))
    }
}

struct LoginToggle: View {
    @ObservedObject private var health = SetupHealth.shared

    var body: some View {
        Toggle("Abrir na inicialização", isOn: Binding(get: { health.loginEnabled }, set: { health.setLogin($0) }))
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(Theme.silver)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Theme.primaryText)
            .clickableCursor()
    }
}

struct SegmentedChoice<Option: Hashable & Identifiable>: View {
    let options: [Option]
    let selection: Option
    let title: KeyPath<Option, String>
    let onSelect: (Option) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                Button(option[keyPath: title]) { onSelect(option) }
                    .buttonStyle(ClickableButtonStyle())
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(selection == option ? Theme.primaryText : Theme.secondaryText)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(selection == option ? Theme.controlActive : .clear))
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.control))
        .animation(Theme.spring, value: selection)
    }
}
