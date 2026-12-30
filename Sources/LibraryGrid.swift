import AppKit
import SwiftUI

extension NSPasteboard.PasteboardType {
    static let scrunnyCapture = NSPasteboard.PasteboardType("com.andersonbr.scrunny.capture")
}

final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, symbol: String? = nil, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
    }

    required init(coder: NSCoder) {
        fatalError()
    }

    @objc private func run() {
        handler()
    }
}

final class DragFileProvider: NSObject, NSPasteboardItemDataProvider {
    private let item: CaptureItem
    private var file: URL?

    init(item: CaptureItem) {
        self.item = item
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item pasteboardItem: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        guard type == .fileURL else { return }
        let item = item
        if file == nil {
            file = MainActor.assumeIsolated { Library.shared.dragFile(for: item) }
        }
        if let file {
            pasteboardItem.setString(file.absoluteString, forType: .fileURL)
        }
    }
}

final class CaptureCellView: NSView {
    private let highlight = CALayer()
    private let preview = CALayer()
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let badge = NSTextField(labelWithString: "")
    private let cloud = CloudBadgeView(overlay: true)
    private var imageSize = CGSize.zero
    private var isSelected = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        highlight.cornerRadius = Radius.lg
        highlight.cornerCurve = .continuous
        preview.cornerRadius = Radius.sm
        preview.cornerCurve = .continuous
        preview.masksToBounds = true
        preview.contentsGravity = .resize
        layer?.addSublayer(highlight)
        layer?.addSublayer(preview)
        title.font = .systemFont(ofSize: 11.5, weight: .medium)
        title.textColor = Theme.nsPrimaryText
        title.lineBreakMode = .byTruncatingTail
        detail.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        detail.textColor = Theme.nsSilver
        detail.alignment = .right
        badge.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        badge.textColor = .white
        badge.alignment = .center
        badge.wantsLayer = true
        badge.layer?.backgroundColor = NSColor(white: 0, alpha: 0.62).cgColor
        badge.layer?.cornerRadius = Radius.xs
        badge.layer?.cornerCurve = .continuous
        badge.isHidden = true
        addSubview(title)
        addSubview(detail)
        addSubview(badge)
        addSubview(cloud)
        updateColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors(animated: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        highlight.backgroundColor = (isSelected ? Theme.nsCellSelected : Theme.nsCell).resolved(for: effectiveAppearance)
        CATransaction.commit()
    }

    required init?(coder: NSCoder) {
        fatalError()
    }

    override var isFlipped: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    func setTexts(title: String, detail: String, duration: String? = nil) {
        self.title.stringValue = title
        self.detail.stringValue = detail
        badge.stringValue = duration.map { "▶ \($0)" } ?? ""
        badge.isHidden = duration == nil
        setAccessibilityLabel([duration, title, detail].compactMap { $0 }.joined(separator: ", "))
        needsLayout = true
    }

    func setCloud(_ badge: CloudBadge?) {
        guard cloud.badge != badge else { return }
        cloud.badge = badge
        needsLayout = true
    }

    func setImage(_ image: CGImage?, animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        preview.contents = image
        CATransaction.commit()
        imageSize = image.map { CGSize(width: $0.width, height: $0.height) } ?? .zero
        needsLayout = true
    }

    func setSelected(_ selected: Bool) {
        isSelected = selected
        updateColors(animated: true)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlight.frame = bounds
        let area = CGRect(x: 10, y: 10, width: bounds.width - 20, height: bounds.height - 44)
        if imageSize.width > 0, imageSize.height > 0 {
            let fit = min(area.width / imageSize.width, area.height / imageSize.height)
            let size = CGSize(width: imageSize.width * fit, height: imageSize.height * fit)
            preview.frame = CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
        } else {
            preview.frame = area
        }
        CATransaction.commit()
        if !badge.isHidden {
            let width = ceil(badge.intrinsicContentSize.width) + 10
            badge.frame = NSRect(x: preview.frame.maxX - width - 6, y: preview.frame.maxY - 22, width: width, height: 16)
        }
        if !cloud.isHidden {
            let width = cloud.fittingWidth
            cloud.frame = NSRect(x: preview.frame.maxX - width - 6, y: preview.frame.minY + 6, width: width, height: 16)
        }
        let detailWidth = min(ceil(detail.intrinsicContentSize.width) + 4, 84)
        let y = bounds.height - 27
        detail.frame = NSRect(x: bounds.width - 12 - detailWidth, y: y, width: detailWidth, height: 16)
        title.frame = NSRect(x: 10, y: y, width: max(0, bounds.width - 30 - detailWidth), height: 16)
    }
}

final class CaptureCell: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("CaptureCell")

    private var request: ThumbnailLoader.Request?
    private var key: String?
    private var path: String?

    private var cell: CaptureCellView { view as! CaptureCellView }

    override func loadView() {
        view = CaptureCellView(frame: .zero)
    }

    override var isSelected: Bool {
        didSet { cell.setSelected(isSelected) }
    }

    func configure(_ item: CaptureItem, defaultFrame: FrameSettings) {
        cell.setTexts(title: Format.date(item.createdAt), detail: Format.bytes(item.bytes), duration: item.duration.map(Format.duration))
        cell.toolTip = item.name
        cell.setCloud(Cloud.shared.badge(for: item))
        cell.setSelected(isSelected)
        guard key != item.thumbnailKey else { return }
        let samePath = path == item.id
        key = item.thumbnailKey
        path = item.id
        request?.cancel()
        request = nil
        if let cached = ThumbnailLoader.shared.cached(item) {
            cell.setImage(cached, animated: samePath)
            return
        }
        if !samePath {
            cell.setImage(nil, animated: false)
        }
        request = ThumbnailLoader.shared.load(item, defaultFrame: defaultFrame) { [weak self] image in
            guard let self, self.key == item.thumbnailKey else { return }
            self.cell.setImage(image, animated: true)
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        request?.cancel()
        request = nil
        key = nil
        path = nil
        cell.setImage(nil, animated: false)
    }
}

final class GridScrollView: NSScrollView {
    var showsList = false {
        didSet {
            if showsList != oldValue {
                updateItemSize()
            }
        }
    }

    override func tile() {
        super.tile()
        updateItemSize()
    }

    static func cardSize(available: CGFloat, spacing: CGFloat) -> NSSize {
        let columns = max(1, floor((available + spacing) / (200 + spacing)))
        let width = floor((available - spacing * (columns - 1)) / columns)
        return NSSize(width: width, height: floor(width * 0.66) + 44)
    }

    private func updateItemSize() {
        guard let layout = (documentView as? NSCollectionView)?.collectionViewLayout as? NSCollectionViewFlowLayout else { return }
        let available = contentSize.width - layout.sectionInset.left - layout.sectionInset.right
        guard available > 0 else { return }
        if showsList {
            let size = NSSize(width: available, height: 50)
            layout.minimumLineSpacing = 0
            if layout.itemSize != size {
                layout.itemSize = size
            }
            return
        }
        layout.minimumLineSpacing = 10
        let spacing = layout.minimumInteritemSpacing
        let size = Self.cardSize(available: available, spacing: spacing)
        if layout.itemSize != size {
            layout.itemSize = size
        }
    }
}

final class GridCollectionView: NSCollectionView {
    var library: Library?
    var onSelectionChange: (() -> Void)?
    private var anchor: Int?

    override var acceptsFirstResponder: Bool { true }

    override func prepareContent(in rect: NSRect) {
        let visible = visibleRect
        super.prepareContent(in: rect.intersection(visible.insetBy(dx: 0, dy: -visible.height * 0.4)).union(visible))
    }

    private func indexPath(for event: NSEvent) -> IndexPath? {
        indexPathForItem(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let hit = indexPath(for: event)
        if event.modifierFlags.contains(.shift), let hit, let anchor, anchor < numberOfItems(inSection: 0) {
            let range = min(anchor, hit.item)...max(anchor, hit.item)
            selectionIndexPaths = Set(range.map { IndexPath(item: $0, section: 0) })
            onSelectionChange?()
            return
        }
        if let hit {
            anchor = hit.item
        }
        super.mouseDown(with: event)
        if event.clickCount == 2, let hit, let library, library.visible.indices.contains(hit.item) {
            library.open([library.visible[hit.item]])
        }
    }

    override func keyDown(with event: NSEvent) {
        guard let library else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 51, 117:
            if !library.selection.isEmpty {
                library.requestTrash(library.selectedItems, title: L10n.tr("library.action.delete_selection"))
            }
        case 36, 76:
            library.open(library.selectedItems)
        case 53:
            deselectAll(nil)
            onSelectionChange?()
        default:
            super.keyDown(with: event)
        }
    }

    override func selectAll(_ sender: Any?) {
        super.selectAll(sender)
        onSelectionChange?()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let library, let hit = indexPath(for: event) else { return nil }
        if !selectionIndexPaths.contains(hit) {
            selectionIndexPaths = [hit]
            anchor = hit.item
            onSelectionChange?()
        }
        let items = library.selectedItems
        guard !items.isEmpty else { return nil }
        let menu = NSMenu()
        let save = Library.saveAction(for: items)
        menu.addItem(ClosureMenuItem(L10n.tr("library.action.open"), symbol: "pencil.and.outline") { library.open(items) })
        menu.addItem(ClosureMenuItem(L10n.tr("library.action.copy"), symbol: "doc.on.doc") { library.copy(items) })
        menu.addItem(ClosureMenuItem(save.title, symbol: save.symbol) { library.saveToDesktop(items) })
        if Cloud.isAvailable {
            menu.addItem(.separator())
        }
        let cloud = Cloud.shared
        if Cloud.isAvailable {
            let copyLink = ClosureMenuItem(L10n.tr("cloud.action.copy_link"), symbol: "link.icloud") { cloud.copyLinks(items) }
            if #available(macOS 14, *) {
                copyLink.badge = NSMenuItemBadge(string: "Cloud")
            }
            menu.addItem(copyLink)
        }
        if Cloud.isAvailable, items.count == 1, let item = items.first, let link = cloud.link(of: item) {
            let anchor = self.item(at: hit)?.view ?? self
            menu.addItem(ClosureMenuItem(L10n.tr("cloud.action.open_link"), symbol: "safari") { cloud.open(link) })
            menu.addItem(ClosureMenuItem(L10n.tr("cloud.action.link_settings"), symbol: "slider.horizontal.3") {
                CloudLinkPopover.show(capture: item.url, link: link, relativeTo: anchor)
            })
            menu.addItem(ClosureMenuItem(L10n.tr("cloud.action.remove"), symbol: "icloud.slash") { cloud.remove(item) })
        }
        menu.addItem(.separator())
        let move = NSMenuItem(title: L10n.tr("library.action.move_to"), action: nil, keyEquivalent: "")
        move.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        let moveMenu = NSMenu()
        moveMenu.addItem(ClosureMenuItem(L10n.tr("library.section.unfiled")) { library.move(items, to: nil) })
        for folder in library.folders {
            moveMenu.addItem(ClosureMenuItem(folder.replacingOccurrences(of: "/", with: " / ")) { library.move(items, to: folder) })
        }
        moveMenu.addItem(.separator())
        moveMenu.addItem(ClosureMenuItem(L10n.tr("library.action.new_folder_ellipsis")) { library.present(.newFolder(moving: items)) })
        move.submenu = moveMenu
        menu.addItem(move)
        let images = items.filter { !$0.isVideo }
        if !images.isEmpty {
            menu.addItem(ClosureMenuItem(L10n.tr("library.action.change_background"), symbol: "paintpalette") { library.present(.background(images)) })
        }
        menu.addItem(ClosureMenuItem(L10n.tr("library.action.show_in_finder"), symbol: "magnifyingglass") { library.revealInFinder(items) })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(L10n.tr("library.action.delete"), symbol: "trash") { library.requestTrash(items, title: L10n.tr("library.action.delete_selection")) })
        return menu
    }
}

struct LibraryGrid: NSViewRepresentable {
    @ObservedObject var library: Library
    @ObservedObject private var cloud = Cloud.shared
    let onCreated: (NSView) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(library: library)
    }

    func makeNSView(context: Context) -> GridScrollView {
        let layout = NSCollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 10
        layout.sectionInset = NSEdgeInsets(top: 0, left: 19, bottom: 76, right: 19)
        let collection = GridCollectionView()
        collection.collectionViewLayout = layout
        collection.library = library
        collection.isSelectable = true
        collection.allowsMultipleSelection = true
        collection.allowsEmptySelection = true
        collection.backgroundColors = [.clear]
        collection.register(CaptureCell.self, forItemWithIdentifier: CaptureCell.identifier)
        collection.register(CaptureRow.self, forItemWithIdentifier: CaptureRow.identifier)
        collection.register(
            LibraryHeaderView.self,
            forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
            withIdentifier: LibraryHeaderView.identifier
        )
        collection.delegate = context.coordinator
        collection.setDraggingSourceOperationMask([.move, .copy, .generic], forLocal: true)
        collection.setDraggingSourceOperationMask(.copy, forLocal: false)
        let scroll = GridScrollView()
        scroll.documentView = collection
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        context.coordinator.attach(collection)
        onCreated(collection)
        return scroll
    }

    func updateNSView(_ nsView: GridScrollView, context: Context) {
        context.coordinator.update()
    }

    @MainActor
    final class Coordinator: NSObject, NSCollectionViewDelegate {
        private let library: Library
        private weak var collection: GridCollectionView?
        private var dataSource: NSCollectionViewDiffableDataSource<Int, String>?
        private var shown: [CaptureItem] = []
        private var lookup: [String: CaptureItem] = [:]
        private var isApplying = false
        private var hasSnapshot = false
        private var shownSection: LibrarySection?
        private var shownQuery = ""
        private var showsSearch = false
        private var shownFolders: [FolderInfo] = []
        private var shownSelection: Set<String> = []
        private var showsList = false
        private var headerHeight: CGFloat = 0
        private var cloudStamp = 0

        init(library: Library) {
            self.library = library
        }

        func attach(_ collection: GridCollectionView) {
            self.collection = collection
            dataSource = NSCollectionViewDiffableDataSource(collectionView: collection) { [weak self] view, indexPath, id in
                let showsList = self?.showsList == true
                let cell = view.makeItem(withIdentifier: showsList ? CaptureRow.identifier : CaptureCell.identifier, for: indexPath)
                if let self, let item = self.lookup[id] {
                    self.configure(cell, item: item, index: indexPath.item)
                }
                return cell
            }
            dataSource?.supplementaryViewProvider = { [weak self] view, kind, indexPath in
                let header = view.makeSupplementaryView(ofKind: kind, withIdentifier: LibraryHeaderView.identifier, for: indexPath)
                guard let header = header as? LibraryHeaderView else { return LibraryHeaderView() }
                if let self {
                    header.show(self.library)
                }
                return header
            }
            showsList = library.showsList
            (collection.enclosingScrollView as? GridScrollView)?.showsList = showsList
            collection.onSelectionChange = { [weak self] in self?.publishSelection() }
        }

        private func configure(_ cell: NSCollectionViewItem, item: CaptureItem, index: Int) {
            (cell as? CaptureCell)?.configure(item, defaultFrame: library.defaultFrame)
            (cell as? CaptureRow)?.configure(item, isLast: index == shown.count - 1, defaultFrame: library.defaultFrame)
        }

        private func updateLayout() {
            guard let collection, let layout = collection.collectionViewLayout as? NSCollectionViewFlowLayout else { return }
            let height = LibraryHeader.height(for: library)
            if height != headerHeight {
                headerHeight = height
                layout.headerReferenceSize = NSSize(width: 0, height: height)
            }
            if showsList != library.showsList {
                showsList = library.showsList
                (collection.enclosingScrollView as? GridScrollView)?.showsList = showsList
                collection.reloadData()
            }
        }

        func update() {
            let changedSection = shownSection != library.section
            let changedMode = showsList != library.showsList
            shownSection = library.section
            let query = library.query.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasQuery = !query.isEmpty
            let searchUpdate = hasQuery || showsSearch || !shownQuery.isEmpty
            let changedQuery = query != shownQuery && !library.isSearching && (query.isEmpty || !library.searchUnavailable)
            let items = library.visible
            if !hasSnapshot || changedSection || changedMode || showsSearch != hasQuery
                || items.isEmpty != shown.isEmpty || shownFolders != library.folderInfos {
                showsSearch = hasQuery
                shownFolders = library.folderInfos
                updateLayout()
            }
            let changedItems = !hasSnapshot || items != shown
            if changedItems {
                let sameOrder = hasSnapshot && items.count == shown.count && items.elementsEqual(shown, by: { $0.id == $1.id })
                let animate = !changedSection && !searchUpdate && !shown.isEmpty && items.count < 400 && shown.count < 400
                shown = items
                lookup = Dictionary(items.lazy.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                if !sameOrder {
                    var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
                    snapshot.appendSections([0])
                    snapshot.appendItems(items.map(\.id))
                    hasSnapshot = true
                    isApplying = true
                    dataSource?.apply(snapshot, animatingDifferences: animate)
                    isApplying = false
                }
                reconfigureVisible()
            } else if Cloud.shared.stamp != cloudStamp {
                reconfigureVisible()
            }
            cloudStamp = Cloud.shared.stamp
            if changedItems || changedMode || changedSection || shownSelection != library.selection {
                syncSelection()
                shownSelection = library.selection
            }
            if changedQuery { shownQuery = query }
            if changedSection || changedQuery {
                collection?.scroll(.zero)
            }
        }

        private func reconfigureVisible() {
            guard let collection else { return }
            for indexPath in collection.indexPathsForVisibleItems() where shown.indices.contains(indexPath.item) {
                if let cell = collection.item(at: indexPath) {
                    configure(cell, item: shown[indexPath.item], index: indexPath.item)
                }
            }
        }

        private func syncSelection() {
            guard let collection else { return }
            let selection = library.selection
            var wanted = Set<IndexPath>()
            if !selection.isEmpty {
                for (index, item) in shown.enumerated() where selection.contains(item.id) {
                    wanted.insert(IndexPath(item: index, section: 0))
                }
            }
            if collection.selectionIndexPaths != wanted {
                collection.selectionIndexPaths = wanted
            }
        }

        private func publishSelection() {
            guard let collection, !isApplying else { return }
            let ids = Set(collection.selectionIndexPaths.compactMap { shown.indices.contains($0.item) ? shown[$0.item].id : nil })
            if ids != library.selection {
                withAnimation(Theme.spring) { library.selection = ids }
            }
        }

        func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
            publishSelection()
        }

        func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
            publishSelection()
        }

        func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool {
            true
        }

        func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
            guard shown.indices.contains(indexPath.item) else { return nil }
            return library.dragWriter(for: shown[indexPath.item])
        }

        func collectionView(
            _ collectionView: NSCollectionView,
            draggingSession session: NSDraggingSession,
            willBeginAt screenPoint: NSPoint,
            forItemsAt indexPaths: Set<IndexPath>
        ) {
            library.draggingIDs = indexPaths.compactMap { shown.indices.contains($0.item) ? shown[$0.item].id : nil }
        }

        func collectionView(
            _ collectionView: NSCollectionView,
            draggingSession session: NSDraggingSession,
            endedAt screenPoint: NSPoint,
            dragOperation operation: NSDragOperation
        ) {
            library.draggingIDs = []
            library.dropTarget = nil
        }
    }
}
