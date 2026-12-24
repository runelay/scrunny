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
                .frame(width: 380)
                .background(RoundedRectangle(cornerRadius: Radius.xl, style: .continuous).fill(Theme.panel).shadow(color: Theme.shadow, radius: 10, y: 5))
                .transition(.scale(scale: 0.95).combined(with: .opacity))
        }
        .transition(.opacity)
    }

    @ViewBuilder
    private var content: some View {
        switch dialog {
        case .newFolder(let moving):
            FolderNameDialog(
                title: L10n.tr("dialog.newfolder.title"),
                detail: moving.isEmpty ? nil : L10n.tr("dialog.newfolder.detail", Format.captures(moving.count)),
                confirm: L10n.tr("common.create"),
                initial: "",
                onCancel: library.dismissDialog
            ) { name in
                library.createFolder(named: name, moving: moving)
                library.dismissDialog()
            }
        case .renameFolder(let folder):
            FolderNameDialog(title: L10n.tr("dialog.renamefolder.title"), detail: nil, confirm: L10n.tr("common.rename"), initial: (folder as NSString).lastPathComponent, onCancel: library.dismissDialog) { name in
                library.renameFolder(folder, to: name)
                library.dismissDialog()
            }
        case .deleteFolder(let folder, let items):
            VStack(alignment: .leading, spacing: 14) {
                heading(
                    L10n.tr("dialog.deletefolder.title", folder),
                    items.isEmpty ? L10n.tr("dialog.deletefolder.empty") : L10n.tr("dialog.deletefolder.detail", Format.summary(items))
                )
                if items.isEmpty {
                    actions {
                        Button(L10n.tr("dialog.deletefolder.confirm")) { delete(folder, trashing: false) }.buttonStyle(PillButtonStyle(prominent: true))
                    }
                } else {
                    VStack(spacing: 6) {
                        wide(L10n.tr("dialog.deletefolder.keep"), prominent: true) { delete(folder, trashing: false) }
                        wide(L10n.tr("dialog.deletefolder.trashall")) { delete(folder, trashing: true) }
                        wide(L10n.tr("common.cancel"), action: library.dismissDialog)
                    }
                }
            }
        case .confirmTrash(let title, let items):
            VStack(alignment: .leading, spacing: 14) {
                heading(title, L10n.tr(items.count == 1 ? "dialog.trash.detail.one" : "dialog.trash.detail.other", Format.summary(items)))
                actions {
                    Button(L10n.tr("dialog.trash.confirm")) {
                        library.dismissDialog()
                        library.trash(items)
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))
                }
            }
        case .background(let items):
            VStack(alignment: .leading, spacing: 14) {
                heading(L10n.tr("dialog.background.title"), Format.captures(items.count))
                BackgroundPicker(library: library, selectedID: nil, textureColumns: 5) { style in
                    library.applyBackground(style, to: items.map(\.url))
                }
                actions(cancel: L10n.tr("common.close")) { EmptyView() }
            }
        case .organize(let plan):
            VStack(alignment: .leading, spacing: 14) {
                heading(
                    L10n.tr("dialog.organize.title"),
                    plan.summary.count == 1
                        ? L10n.tr("dialog.organize.detail.one", Format.captures(plan.moves.count))
                        : L10n.tr("dialog.organize.detail.other", Format.captures(plan.moves.count), plan.summary.count)
                )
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
                    Button(L10n.tr("dialog.organize.confirm")) {
                        library.dismissDialog()
                        library.organize(plan)
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))
                }
            }
        }
    }

    private func delete(_ folder: String, trashing: Bool) {
        library.dismissDialog()
        library.deleteFolder(folder, trashingCaptures: trashing)
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        DialogHeading(title: title, detail: detail)
    }

    private func actions<Content: View>(cancel: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            Button(cancel ?? L10n.tr("common.cancel"), action: library.dismissDialog).buttonStyle(PillButtonStyle())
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
            TextField(L10n.tr("dialog.folder.placeholder"), text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isFocused)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
                .onSubmit(submit)
                .onAppear { isFocused = true }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button(L10n.tr("common.cancel"), action: onCancel).buttonStyle(PillButtonStyle())
                Button(confirm, action: submit).buttonStyle(PillButtonStyle(prominent: true)).disabled(!isValid)
            }
        }
    }

    private func submit() {
        if isValid { onConfirm(name) }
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
                    SettingsIcon(symbol: rule.kind == .app ? "app.dashed" : "textformat")
                        .help(rule.kind.title)
                    Text(rule.pattern)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.primaryText)
                        .lineLimit(1)
                    Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.dimText)
                    Label(rule.folder, systemImage: "folder.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.primaryText)
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Theme.control))
                    Spacer(minLength: 4)
                    Button {
                        withAnimation(Theme.spring) { library.setRules(library.rules.filter { $0.id != rule.id }) }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.secondaryText).frame(width: 20, height: 20)
                    }
                    .buttonStyle(ClickableButtonStyle())
                    .accessibilityLabel(L10n.tr("settings.rules.remove"))
                }
            }
            HStack(spacing: 6) {
                Button(kind.title) { kind = kind == .app ? .titleContains : .app }
                    .buttonStyle(PillButtonStyle(height: 28, fontSize: 11.5))
                    .fixedSize()
                    .help(L10n.tr("settings.rules.kind.help"))
                field(kind == .app ? "Figma" : L10n.tr("settings.rules.example"), text: $pattern)
                Image(systemName: "arrow.right").font(.system(size: 9)).foregroundStyle(Theme.dimText)
                field(L10n.tr("settings.rules.folder"), text: $folder)
                Button(L10n.tr("common.create")) {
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
            .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
    }
}

struct LoginToggle: View {
    @ObservedObject private var health = SetupHealth.shared

    var body: some View {
        Toggle(L10n.tr("settings.general.login"), isOn: Binding(get: { health.loginEnabled }, set: { health.setLogin($0) }))
            .toggleStyle(SwitchToggleStyle())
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
                    .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(selection == option ? Theme.controlActive : .clear))
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
        .animation(Theme.spring, value: selection)
    }
}
