import AppKit
import SwiftUI

final class CaptureRowView: NSView {
    private let surface = CAShapeLayer()
    private let highlight = CALayer()
    private let separator = CALayer()
    private let preview = CALayer()
    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let app = NSTextField(labelWithString: "")
    private let size = NSTextField(labelWithString: "")
    private let date = NSTextField(labelWithString: "")
    private let cloud = CloudBadgeView(overlay: false)
    private var isLast = false
    private var isSelected = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        highlight.cornerRadius = Radius.md
        highlight.cornerCurve = .continuous
        preview.cornerRadius = Radius.xs
        preview.masksToBounds = true
        preview.contentsGravity = .resizeAspectFill
        [surface, highlight, separator, preview].forEach { layer?.addSublayer($0) }
        name.font = .systemFont(ofSize: 12.5)
        name.textColor = Theme.nsPrimaryText
        for label in [app, size, date] {
            label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            label.textColor = Theme.nsSilver
        }
        for label in [name, app, size, date] {
            label.lineBreakMode = .byTruncatingTail
            addSubview(label)
        }
        addSubview(icon)
        addSubview(cloud)
        updateColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors(animated: Bool = false) {
        let appearance = effectiveAppearance
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        surface.fillColor = Theme.nsTable.resolved(for: appearance)
        separator.backgroundColor = Theme.nsHairline.resolved(for: appearance)
        preview.backgroundColor = Theme.nsControl.resolved(for: appearance)
        highlight.backgroundColor = isSelected ? Theme.nsSelection.resolved(for: appearance) : NSColor.clear.cgColor
        CATransaction.commit()
    }

    required init?(coder: NSCoder) {
        fatalError()
    }

    override var isFlipped: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    func configure(_ item: CaptureItem, isLast: Bool) {
        self.isLast = isLast
        name.stringValue = item.name
        app.stringValue = item.appName ?? "—"
        icon.image = item.appBundleID.flatMap(AppIcons.icon)
        size.stringValue = item.duration.map { "\(Format.duration($0)) · \(Format.bytes(item.bytes))" } ?? Format.bytes(item.bytes)
        date.stringValue = Format.date(item.createdAt)
        setAccessibilityLabel("\(item.name), \(app.stringValue), \(size.stringValue), \(date.stringValue)")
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
    }

    func setSelected(_ selected: Bool) {
        isSelected = selected
        updateColors(animated: true)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let columns = TableColumns(width: bounds.width)
        let radius: CGFloat = isLast ? 12 : 0
        let path = CGMutablePath()
        path.move(to: .zero)
        path.addLine(to: CGPoint(x: bounds.maxX, y: 0))
        path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY - radius))
        path.addQuadCurve(to: CGPoint(x: bounds.maxX - radius, y: bounds.maxY), control: CGPoint(x: bounds.maxX, y: bounds.maxY))
        path.addLine(to: CGPoint(x: radius, y: bounds.maxY))
        path.addQuadCurve(to: CGPoint(x: 0, y: bounds.maxY - radius), control: CGPoint(x: 0, y: bounds.maxY))
        path.closeSubpath()
        surface.frame = bounds
        surface.path = path
        highlight.frame = bounds.insetBy(dx: 5, dy: 4)
        separator.isHidden = isLast
        separator.frame = CGRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1)
        preview.frame = CGRect(x: columns.thumbnail, y: (bounds.height - 32) / 2, width: 48, height: 32)
        CATransaction.commit()
        let y = (bounds.height - 17) / 2
        let cloudWidth = cloud.isHidden ? 0 : cloud.fittingWidth
        let nameWidth = columns.app - columns.name - 16 - (cloudWidth > 0 ? cloudWidth + 6 : 0)
        name.frame = NSRect(x: columns.name - 2, y: y, width: max(0, min(nameWidth, ceil(name.intrinsicContentSize.width) + 4)), height: 17)
        cloud.frame = NSRect(x: name.frame.maxX + 4, y: (bounds.height - 16) / 2, width: cloudWidth, height: 16)
        icon.isHidden = icon.image == nil
        icon.frame = NSRect(x: columns.app, y: (bounds.height - 18) / 2, width: 18, height: 18)
        let appX = columns.app + (icon.image == nil ? -2 : 24)
        app.frame = NSRect(x: appX, y: y, width: columns.size - appX - 12, height: 17)
        size.frame = NSRect(x: columns.size - 2, y: y, width: columns.date - columns.size - 10, height: 17)
        date.frame = NSRect(x: columns.date - 2, y: y, width: max(0, bounds.width - columns.date - 10), height: 17)
    }
}

final class CaptureRow: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("CaptureRow")

    private var request: ThumbnailLoader.Request?
    private var key: String?

    private var row: CaptureRowView { view as! CaptureRowView }

    override func loadView() {
        view = CaptureRowView(frame: .zero)
    }

    override var isSelected: Bool {
        didSet { row.setSelected(isSelected) }
    }

    func configure(_ item: CaptureItem, isLast: Bool, defaultFrame: FrameSettings) {
        row.configure(item, isLast: isLast)
        row.setCloud(Cloud.shared.badge(for: item))
        row.setSelected(isSelected)
        guard key != item.thumbnailKey else { return }
        key = item.thumbnailKey
        request?.cancel()
        request = nil
        if let cached = ThumbnailLoader.shared.cached(item) {
            row.setImage(cached, animated: false)
            return
        }
        row.setImage(nil, animated: false)
        request = ThumbnailLoader.shared.load(item, defaultFrame: defaultFrame) { [weak self] image in
            guard let self, self.key == item.thumbnailKey else { return }
            self.row.setImage(image, animated: true)
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        request?.cancel()
        request = nil
        key = nil
        row.setImage(nil, animated: false)
    }
}

final class LibraryHeaderView: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("LibraryHeader")

    private var hosting: NSView?

    func show(_ library: Library) {
        guard hosting == nil else { return }
        let view = NSHostingView(rootView: LibraryHeader(library: library).localizedRoot().demoPace())
        view.sizingOptions = []
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        hosting = view
    }
}
