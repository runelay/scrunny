import AppKit
import SwiftUI

struct SidebarFramesKey: PreferenceKey {
    static var defaultValue: [LibrarySection: CGRect] = [:]

    static func reduce(value: inout [LibrarySection: CGRect], nextValue: () -> [LibrarySection: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

final class SidebarDropView: NSView {
    var library: Library?
    var frames: [LibrarySection: CGRect] = [:]

    override var isFlipped: Bool { true }

    private var importSequence = -1
    private var importsFiles = false

    private func isImport(_ sender: NSDraggingInfo) -> Bool {
        guard let library, library.draggingIDs.isEmpty, library.dialog == nil else { return false }
        if sender.draggingSequenceNumber != importSequence {
            importSequence = sender.draggingSequenceNumber
            importsFiles = !Library.importableFiles(in: sender.draggingPasteboard).isEmpty
        }
        return importsFiles
    }

    private func target(for sender: NSDraggingInfo) -> LibrarySection? {
        guard let library, !library.draggingIDs.isEmpty || isImport(sender) else { return nil }
        let point = convert(sender.draggingLocation, from: nil)
        return frames.first { $0.value.contains(point) }?.key
    }

    private func update(_ sender: NSDraggingInfo) -> NSDragOperation {
        let section = target(for: sender)
        if library?.dropTarget != section {
            withAnimation(Theme.spring) { library?.dropTarget = section }
        }
        if isImport(sender) {
            return .copy
        }
        return section == nil ? [] : .move
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { update(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { update(sender) }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        withAnimation(Theme.spring) { library?.dropTarget = nil }
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let section = target(for: sender)
        withAnimation(Theme.spring) { library?.dropTarget = nil }
        if isImport(sender) {
            library?.importMedia(from: sender.draggingPasteboard, to: section)
            return true
        }
        guard let section else { return false }
        library?.moveDragged(to: section)
        return true
    }
}

struct SidebarContainer: NSViewRepresentable {
    let library: Library

    func makeNSView(context: Context) -> SidebarDropView {
        let view = SidebarDropView()
        view.library = library
        view.registerForDraggedTypes([.scrunnyCapture, .fileURL])
        let hosting = NSHostingView(rootView: Sidebar(library: library) { [weak view] in view?.frames = $0 }.localizedRoot().demoPace())
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        hosting.frame = view.bounds
        view.addSubview(hosting)
        return view
    }

    func updateNSView(_ nsView: SidebarDropView, context: Context) {}
}

struct Sidebar: View {
    @ObservedObject var library: Library
    let onFrames: ([LibrarySection: CGRect]) -> Void
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 34, height: 34)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.controlActive))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Scrunny")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.primaryText)
                    Text(L10n.tr("library.sidebar.stats", Format.prints(library.items.count), Format.bytes(library.totalBytes)))
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.dimText)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 14)

            searchField.padding(.bottom, 12)

            Button {
                library.onRecord?()
            } label: {
                Label(L10n.tr("menu.record"), systemImage: "record.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(prominent: true, height: 30, fontSize: 12.5))
            .padding(.bottom, 12)

            nav(.all, title: L10n.tr("library.section.all"), symbol: "house")
            nav(.today, title: L10n.tr("library.section.today"), symbol: "clock", badge: library.todayCount)
            nav(.exports, title: L10n.tr("library.section.exports"), symbol: "square.and.arrow.up")
            nav(.unfiled, title: L10n.tr("library.section.unfiled"), symbol: "tray", badge: library.unfiledCount, droppable: true)
            rowButton(isActive: false, isTarget: false, height: 32) {
                SettingsWindowController.shared.show(library: library)
            } label: {
                navLabel(L10n.tr("library.sidebar.settings"), symbol: "slider.horizontal.3", badge: 0)
            }

            HStack {
                Text(L10n.tr("library.sidebar.folders_header"))
                    .font(.system(size: 10, weight: .medium))
                    .tracking(0.9)
                    .foregroundStyle(Theme.dimText)
                Spacer(minLength: 0)
                Button {
                    library.present(.newFolder(moving: []))
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(ClickableButtonStyle())
                .help(L10n.tr("library.new_folder"))
                .accessibilityLabel(L10n.tr("library.new_folder"))
            }
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .padding(.top, 18)
            .padding(.bottom, 4)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(library.subfolders(of: nil)) { folder in
                        let children = library.subfolders(of: folder.path)
                        treeRow(folder, hasChildren: !children.isEmpty)
                        if !children.isEmpty, !library.collapsed.contains(folder.path) {
                            VStack(spacing: 0) {
                                ForEach(children) { treeRow($0, hasChildren: false) }
                            }
                            .background(alignment: .leading) {
                                Rectangle()
                                    .fill(Theme.hairline)
                                    .frame(width: 1)
                                    .padding(.leading, 13)
                                    .padding(.bottom, 4)
                            }
                            .transition(.opacity)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 50)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .top) { WindowDragArea().frame(height: 46) }
        .background(Theme.sidebar)
        .coordinateSpace(name: "sidebar")
        .ignoresSafeArea()
        .onPreferenceChange(SidebarFramesKey.self, perform: onFrames)
    }

    private var searchHelp: String {
        L10n.tr(library.section == .exports ? "exports.search" : "library.search.help")
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(searchFocused ? Theme.emphasis : Theme.secondaryText)
                .frame(width: 14)
                .accessibilityHidden(true)
            TextField(L10n.tr(library.section == .exports ? "exports.search" : "library.search"), text: $library.query)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.primaryText)
                .focused($searchFocused)
                .accessibilityLabel(searchHelp)
                .help(searchHelp)
            Group {
                if library.query.isEmpty {
                    Text("⌘K")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.dimText)
                        .frame(width: 26, height: 16)
                        .background(RoundedRectangle(cornerRadius: Radius.xs, style: .continuous).fill(Theme.control))
                        .accessibilityHidden(true)
                } else {
                    Button {
                        library.query = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(ClickableButtonStyle())
                    .help(L10n.tr("library.search.clear"))
                    .accessibilityLabel(L10n.tr("library.search.clear"))
                }
            }
            .frame(width: 26)
        }
        .padding(.leading, 9)
        .padding(.trailing, 7)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.fill))
        .contentShape(Rectangle())
        .onTapGesture { searchFocused = true }
        .onChange(of: library.searchFocusRequests) { _ in searchFocused = true }
    }

    private func navLabel(_ title: String, symbol: String, badge: Int, highlighted: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .regular))
                .frame(width: 16)
            Text(title).lineLimit(1)
            Spacer(minLength: 4)
            if badge > 0 {
                let count = Text("\(badge)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .frame(minWidth: 18, minHeight: 15)
                if highlighted {
                    count
                        .foregroundStyle(Theme.badgeText)
                        .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Theme.badgeFill))
                } else {
                    count
                }
            }
        }
        .font(.system(size: 12.5, weight: .regular))
        .padding(.horizontal, 10)
    }

    private func nav(_ section: LibrarySection, title: String, symbol: String, badge: Int = 0, droppable: Bool = false) -> some View {
        rowButton(isActive: library.section == section, isTarget: library.dropTarget == section, height: 32) {
            library.section = section
        } label: {
            navLabel(title, symbol: symbol, badge: badge, highlighted: section == .unfiled)
        }
        .background(frameReader(section, droppable: droppable))
    }

    private func treeRow(_ folder: FolderInfo, hasChildren: Bool) -> some View {
        let section = LibrarySection.folder(folder.path)
        let isCollapsed = library.collapsed.contains(folder.path)
        return rowButton(isActive: library.section == section, isTarget: library.dropTarget == section, height: 29) {
            library.section = section
        } label: {
            HStack(spacing: 7) {
                Color.clear.frame(width: 10)
                FolderGlyph(color: folder.color)
                Text(folder.name).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(library.folderTotals[folder.path] ?? 0)")
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(Theme.dimText)
            }
            .font(.system(size: 12.5))
            .padding(.leading, 8 + CGFloat(folder.depth) * 14)
            .padding(.trailing, 9)
        }
        .overlay(alignment: .leading) {
            if hasChildren {
                Button {
                    withAnimation(Theme.spring) {
                        if isCollapsed { library.collapsed.remove(folder.path) } else { library.collapsed.insert(folder.path) }
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 7.5, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                        .frame(width: 18, height: 29)
                }
                .buttonStyle(ClickableButtonStyle())
                .padding(.leading, 4)
                .accessibilityLabel(isCollapsed ? L10n.tr("library.sidebar.expand") : L10n.tr("library.sidebar.collapse"))
            }
        }
        .background(frameReader(section, droppable: true))
        .contextMenu { FolderMenu(library: library, folder: folder) }
    }

    private func frameReader(_ section: LibrarySection, droppable: Bool) -> some View {
        GeometryReader { proxy in
            Color.clear.preference(key: SidebarFramesKey.self, value: droppable ? [section: proxy.frame(in: .named("sidebar"))] : [:])
        }
    }

    private func rowButton<Label: View>(
        isActive: Bool,
        isTarget: Bool,
        height: CGFloat,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            label()
                .foregroundStyle(isActive || isTarget ? Theme.primaryText : Theme.secondaryText)
                .frame(height: height)
                .background(
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .fill(isTarget ? Theme.rowTarget : (isActive ? Theme.rowActive : Color.clear))
                        .padding(.vertical, 1)
                )
                .scaleEffect(isTarget ? 1.02 : 1)
        }
        .buttonStyle(ClickableButtonStyle())
    }
}

struct LibraryHeader: View {
    static let foldersHeight: CGFloat = 52 + FolderCard.height + 16
    static let printsHeight: CGFloat = 60
    static let tableHeaderHeight: CGFloat = 40
    static let emptyHeight: CGFloat = 220

    @ObservedObject var library: Library
    @ObservedObject var hotKey = HotKeyCenter.shared

    var exportType: Binding<String>?
    var cleanupExports: ((Int?) -> Void)?
    var hasExports = false

    @MainActor
    static func height(for library: Library) -> CGFloat {
        var height = printsHeight
        if !library.cardFolders.isEmpty { height += foldersHeight }
        if library.visible.isEmpty {
            height += emptyHeight
        } else if library.showsList {
            height += tableHeaderHeight
        }
        return height
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let cards = library.cardFolders
            if !cards.isEmpty {
                title(L10n.tr("library.folders")).frame(height: 52)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 2) {
                        ForEach(Array(cards.enumerated()), id: \.element.id) { index, folder in
                            FolderCard(library: library, folder: folder, forcesHover: Inspector.forcesHover(index))
                        }
                    }
                    .padding(.horizontal, 19)
                }
                .frame(height: FolderCard.height)
                .padding(.bottom, 16)
            }
            HStack(spacing: 8) {
                title(L10n.tr(exportType == nil ? "library.prints" : "library.section.exports"))
                Spacer(minLength: 8)
                if let exportType {
                    pillMenu(exportType.wrappedValue.isEmpty ? L10n.tr("library.filter") : exportType.wrappedValue.uppercased(), symbol: "line.3.horizontal.decrease") {
                        Picker(L10n.tr("library.filter"), selection: exportType) {
                            Text(L10n.tr("library.filter.all")).tag("")
                            Text("MP4").tag("mp4")
                            Text("GIF").tag("gif")
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                } else {
                    pillMenu(L10n.tr("library.filter"), symbol: "line.3.horizontal.decrease") {
                        Picker(L10n.tr("library.filter"), selection: $library.filter) {
                            ForEach(MediaFilter.allCases) { filter in
                                Label(filter.title, systemImage: filter.symbol).tag(filter)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                }
                pillMenu(library.sort.title, symbol: "arrow.up.arrow.down") {
                    ForEach(SortOrder.allCases) { order in
                        Button(order.title) { library.sort = order }
                    }
                }
                pillMenu(L10n.tr("library.cleanup"), symbol: "sparkles") {
                    if let cleanupExports {
                        Button(L10n.tr("library.cleanup.older_than", 7)) { cleanupExports(7) }
                        Button(L10n.tr("library.cleanup.older_than", 30)) { cleanupExports(30) }
                        Divider()
                        Button(L10n.tr("exports.cleanup")) { cleanupExports(nil) }
                    } else {
                        Button(L10n.tr("library.cleanup.older_than", 7)) { library.requestCleanup(olderThanDays: 7) }
                        Button(L10n.tr("library.cleanup.older_than", 30)) { library.requestCleanup(olderThanDays: 30) }
                        Divider()
                        Button(L10n.tr("library.cleanup.this_folder")) {
                            library.requestTrash(library.items(in: library.section), title: L10n.tr("library.cleanup.this_folder_title", library.sectionTitle))
                        }
                        .disabled(library.section == .all || library.section == .today)
                        Button(L10n.tr("library.cleanup.everything")) { library.requestTrash(library.items, title: L10n.tr("library.cleanup.everything_title")) }
                    }
                }
                .disabled(exportType != nil && !hasExports)
                if exportType == nil && library.unfiledCount > 0 {
                    Button(L10n.tr("library.organize_now")) { library.requestOrganize() }
                        .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                }
                HStack(spacing: 2) {
                    modeButton("square.grid.2x2", L10n.tr("library.mode.grid"), list: false)
                    modeButton("list.bullet", L10n.tr("library.mode.list"), list: true)
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
            }
            .padding(.trailing, 19)
            .frame(height: Self.printsHeight)
            if exportType != nil {
                if hasExports && library.showsList { tableHeader }
            } else if library.visible.isEmpty {
                if library.hasLoaded {
                    emptyState.frame(height: Self.emptyHeight)
                }
            } else if library.showsList {
                tableHeader
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(Theme.primaryText)
            .padding(.leading, 19)
    }

    private func modeButton(_ symbol: String, _ label: String, list: Bool) -> some View {
        Button {
            library.showsList = list
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(library.showsList == list ? Theme.primaryText : Theme.secondaryText)
                .frame(width: 28, height: 24)
                .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(library.showsList == list ? Theme.controlActive : .clear))
        }
        .buttonStyle(ClickableButtonStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    private var tableHeader: some View {
        GeometryReader { proxy in
            let columns = TableColumns(width: proxy.size.width)
            ZStack(alignment: .leading) {
                UnevenTopShape(radius: 12).fill(Theme.table)
                Rectangle().fill(Theme.hairline).frame(height: 1).frame(maxHeight: .infinity, alignment: .bottom)
                Text(L10n.tr("library.column.name")).offset(x: columns.name)
                Text(L10n.tr(exportType == nil ? "library.column.app" : "library.filter")).offset(x: columns.app)
                Text(L10n.tr("library.column.size")).offset(x: columns.size)
                Text(L10n.tr("library.column.date")).offset(x: columns.date)
            }
            .font(.system(size: 12))
            .foregroundStyle(Theme.secondaryText)
        }
        .frame(height: Self.tableHeaderHeight)
        .padding(.horizontal, 19)
    }

    private func pillMenu<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        Menu(content: content) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
        .clickableCursor()
    }

    private var emptyState: some View {
        let search = emptySearch
        return VStack(spacing: 8) {
            Group {
                if library.items.isEmpty {
                    MarkView(size: 32)
                } else {
                    Image(systemName: search?.symbol ?? "square.dashed")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(Theme.silverGradient)
                }
            }
            .frame(height: 40)
            Text(search?.title ?? emptyTitle)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            Text(search?.hint ?? emptyHint)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.secondaryText)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private var emptySearch: (symbol: String, title: String, hint: String)? {
        guard !library.items.isEmpty, !library.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if library.searchUnavailable {
            return ("exclamationmark.circle", L10n.tr("library.search.unavailable"), L10n.tr("library.empty.unavailable_hint"))
        }
        if library.pendingSearchCount > 0, library.filter != .videos {
            return ("text.viewfinder", L10n.tr("library.empty.indexing"), L10n.tr("library.search.indexing_hint"))
        }
        if library.isSearching {
            return ("magnifyingglass", L10n.tr("library.search.searching"), "")
        }
        let hint = library.filter == .videos ? "library.empty.no_results_hint" : "library.empty.no_text_results_hint"
        return ("magnifyingglass", L10n.tr("library.empty.no_results"), L10n.tr(hint))
    }

    private var emptyTitle: String {
        if library.items.isEmpty { return L10n.tr("library.empty.no_captures") }
        if library.filter != .all { return L10n.tr("library.empty.nothing") }
        if case .folder = library.section { return L10n.tr("library.empty.folder") }
        return L10n.tr("library.empty.nothing")
    }

    private var emptyHint: String {
        if library.filter != .all, !library.items.isEmpty { return "" }
        if case .folder = library.section, !library.items.isEmpty {
            return L10n.tr("library.empty.folder_hint")
        }
        return L10n.tr("library.empty.capture_hint", hotKey.spec.label)
    }
}

struct TableColumns {
    let name: CGFloat = 76
    let app: CGFloat
    let size: CGFloat
    let date: CGFloat
    let thumbnail: CGFloat = 16

    init(width: CGFloat) {
        app = max(250, width * 0.46)
        size = max(400, width * 0.68)
        date = max(480, width * 0.8)
    }
}

struct UnevenTopShape: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct LibrarySearchStatus: View {
    let pending: Int
    let unavailable: Bool
    let searching: Bool
    @State private var showActivity = false

    var body: some View {
        HStack(spacing: 5) {
            if unavailable {
                Image(systemName: "exclamationmark.circle")
                Text(L10n.tr("library.search.unavailable"))
            } else if showActivity, pending > 0 {
                Image(systemName: "text.viewfinder")
                Text(pending == 1 ? L10n.tr("library.search.pending.one") : L10n.tr("library.search.pending.other", pending))
                    .monospacedDigit()
                    .help(L10n.tr("library.search.indexing_hint"))
            } else if showActivity, searching {
                Image(systemName: "magnifyingglass")
                Text(L10n.tr("library.search.searching"))
            }
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Theme.secondaryText)
        .accessibilityElement(children: .combine)
        .task(id: pending > 0 || searching) {
            guard pending > 0 || searching else {
                showActivity = false
                return
            }
            try? await Task.sleep(nanoseconds: 280_000_000)
            if !Task.isCancelled { showActivity = true }
        }
    }
}

struct LibraryView: View {
    @ObservedObject var library: Library
    @ObservedObject var health = SetupHealth.shared
    @ObservedObject var hotKey = HotKeyCenter.shared
    let onGridCreated: (NSView) -> Void
    let onRepair: (SetupStep) -> Void

    var body: some View {
        HStack(spacing: 0) {
            SidebarContainer(library: library)
                .frame(width: 222)
            Rectangle().fill(Theme.hairline).frame(width: 1)
            VStack(spacing: 0) {
                breadcrumb
                Rectangle().fill(Theme.hairline).frame(height: 1)
                if let failing = health.failingStep {
                    notice(failing).padding(.top, 10)
                }
                ZStack(alignment: .bottom) {
                    if library.section == .exports {
                        ExportLibraryView(library: library)
                    } else {
                        LibraryGrid(library: library, onCreated: onGridCreated)
                    }
                    VStack(spacing: 8) {
                        if let job = library.job {
                            jobView(job)
                        }
                        if let toast = library.toast {
                            toastView(toast)
                        }
                        if !library.selection.isEmpty {
                            selectionBar
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
            .background(Theme.content)
        }
        .background(Theme.sidebar)
        .overlay {
            if let dialog = library.dialog {
                LibraryDialogView(library: library, dialog: dialog)
            }
        }
        .ignoresSafeArea()
    }

    private var crumbs: [(title: String, section: LibrarySection?)] {
        guard case .folder(let path) = library.section else { return [(L10n.tr("library.title"), nil), (library.sectionTitle, nil)] }
        var result: [(String, LibrarySection?)] = [(L10n.tr("library.folders"), .all)]
        var current: [String] = []
        for component in path.components(separatedBy: "/") {
            current.append(component)
            result.append((component, .folder(current.joined(separator: "/"))))
        }
        return result
    }

    private var breadcrumb: some View {
        HStack(spacing: 9) {
            ForEach(Array(crumbs.enumerated()), id: \.offset) { index, crumb in
                let isLast = index == crumbs.count - 1
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.dimText)
                }
                if let section = crumb.section, !isLast {
                    Button(crumb.title) {
                        library.section = section
                    }
                    .buttonStyle(ClickableButtonStyle())
                    .foregroundStyle(Theme.secondaryText)
                } else {
                    Text(crumb.title).foregroundStyle(isLast ? Theme.primaryText : Theme.secondaryText)
                }
            }
            Spacer(minLength: 0)
            if library.section == .exports {
                Button { NotificationCenter.default.post(name: ExportLibrary.changed, object: nil) } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(GhostIconButtonStyle(size: 28))
                .help(L10n.tr("exports.refresh"))
                .accessibilityLabel(L10n.tr("exports.refresh"))
                Button { NSWorkspace.shared.open(Exporter.recordingsFolder) } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(GhostIconButtonStyle(size: 28))
                .help(L10n.tr("exports.folder"))
                .accessibilityLabel(L10n.tr("exports.folder"))
            }
            LibrarySearchStatus(
                pending: library.section == .exports ? 0 : library.pendingSearchCount,
                unavailable: library.section != .exports && library.searchUnavailable,
                searching: library.isSearching && !library.visible.isEmpty
            )
            .layoutPriority(1)
        }
        .font(.system(size: 12.5))
        .lineLimit(1)
        .padding(.horizontal, 19)
        .frame(height: 46)
        .background(WindowDragArea())
    }

    private func notice(_ step: SetupStep) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.silver)
            Text(step == .screen
                ? L10n.tr("library.notice.screen")
                : (health.systemOwnsShortcut
                    ? L10n.tr("library.notice.system_shortcut")
                    : L10n.tr("library.notice.shortcut_failed", hotKey.spec.label)))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.primaryText)
            Spacer(minLength: 8)
            Button(L10n.tr("library.notice.fix")) { onRepair(step) }
                .buttonStyle(PillButtonStyle(prominent: true))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.panel))
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func jobView(_ job: BackgroundJob) -> some View {
        HStack(spacing: 12) {
            Text(L10n.tr("library.job.background", job.done, job.total))
                .font(.system(size: 12.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.primaryText)
            Button(L10n.tr("common.cancel")) { library.cancelBackgroundJob() }
                .buttonStyle(ClickableButtonStyle())
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.emphasis)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.panel).shadow(color: Theme.shadow, radius: 6, y: 3))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func toastView(_ toast: LibraryToast) -> some View {
        HStack(spacing: 12) {
            Text(toast.message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.primaryText)
            if toast.canUndo {
                Button(L10n.tr("library.undo")) { library.undoLast() }
                    .buttonStyle(ClickableButtonStyle())
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.emphasis)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.panel).shadow(color: Theme.shadow, radius: 6, y: 3))
        .contentShape(Rectangle())
        .onTapGesture { library.dismissToast() }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var selectionBar: some View {
        let items = library.selectedItems
        let images = items.filter { !$0.isVideo }
        let save = Library.saveAction(for: items)
        return HStack(spacing: 4) {
            Text(Format.summary(items))
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 8)
            barButton("pencil.and.outline", L10n.tr("library.action.open")) { library.open(items) }
            barButton("doc.on.doc", L10n.tr("library.action.copy")) { library.copy(items) }
            barButton(save.symbol, save.title) { library.saveToDesktop(items) }
                .recordingExportAnchor()
            if Cloud.isAvailable {
                barButton("link.icloud", L10n.tr("cloud.action.copy_link.cloud")) { Cloud.shared.copyLinks(items) }
            }
            Menu {
                Button(L10n.tr("library.section.unfiled")) { library.move(items, to: nil) }
                ForEach(library.folders, id: \.self) { folder in
                    Button(folder.replacingOccurrences(of: "/", with: " / ")) { library.move(items, to: folder) }
                }
                Divider()
                Button(L10n.tr("library.action.new_folder_ellipsis")) { library.present(.newFolder(moving: items)) }
            } label: {
                Image(systemName: "folder").font(.system(size: 13, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 32, height: 30)
            .help(L10n.tr("library.action.move_to"))
            .clickableCursor()
            if !images.isEmpty {
                barButton("paintpalette", L10n.tr("library.action.change_background")) { library.present(.background(images)) }
            }
            barButton("magnifyingglass", L10n.tr("library.action.show_in_finder")) { library.revealInFinder(items) }
            barButton("trash", L10n.tr("library.action.delete")) { library.requestTrash(items, title: L10n.tr("library.action.delete_selection")) }
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.panel).shadow(color: Theme.shadow, radius: 6, y: 3))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func barButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
        }
        .buttonStyle(ToolButtonStyle(isActive: false))
        .help(title)
        .accessibilityLabel(title)
    }
}
