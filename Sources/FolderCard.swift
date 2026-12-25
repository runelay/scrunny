import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(nsColor: BackgroundStyle.rgb(hex))
    }

    static func mix(_ hex: UInt32, with other: UInt32, _ amount: Double) -> Color {
        let channel = { (shift: UInt32) -> Double in
            let a = Double((hex >> shift) & 0xFF), b = Double((other >> shift) & 0xFF)
            return (a + (b - a) * amount) / 255
        }
        return Color(.sRGB, red: channel(16), green: channel(8), blue: channel(0))
    }
}

struct FolderBackShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = 11
        let tabHeight: CGFloat = 13
        let tabWidth = rect.width * 0.36
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + tabWidth - 8, y: rect.minY))
        path.addCurve(
            to: CGPoint(x: rect.minX + tabWidth + 16, y: rect.minY + tabHeight),
            control1: CGPoint(x: rect.minX + tabWidth + 4, y: rect.minY),
            control2: CGPoint(x: rect.minX + tabWidth + 4, y: rect.minY + tabHeight)
        )
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY + tabHeight))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + tabHeight + radius),
            control: CGPoint(x: rect.maxX, y: rect.minY + tabHeight)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - radius), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct FolderFrontShape: Shape {
    var tilt: CGFloat = 0

    var animatableData: CGFloat {
        get { tilt }
        set { tilt = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = 11
        let step: CGFloat = 7
        let turn = rect.width * 0.5
        let top = rect.minY + 11 * tilt
        let left = rect.minX - 5 * tilt
        let right = rect.maxX + 5 * tilt
        var path = Path()
        path.move(to: CGPoint(x: left, y: top + step + radius))
        path.addQuadCurve(to: CGPoint(x: left + radius, y: top + step), control: CGPoint(x: left, y: top + step))
        path.addLine(to: CGPoint(x: rect.minX + turn, y: top + step))
        path.addCurve(
            to: CGPoint(x: rect.minX + turn + 26, y: top),
            control1: CGPoint(x: rect.minX + turn + 13, y: top + step),
            control2: CGPoint(x: rect.minX + turn + 13, y: top)
        )
        path.addLine(to: CGPoint(x: right - radius, y: top))
        path.addQuadCurve(to: CGPoint(x: right, y: top + radius), control: CGPoint(x: right, y: top))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius - 2))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - radius - 2, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + radius + 2, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - radius - 2), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct FolderGlyph: View {
    let color: UInt32

    var body: some View {
        Image(systemName: "folder.fill")
            .font(.system(size: 12.5))
            .foregroundStyle(LinearGradient(
                colors: [Color.mix(color, with: 0xFFFFFF, 0.18), Color(hex: color)],
                startPoint: .top,
                endPoint: .bottom
            ))
            .frame(width: 16)
    }
}

struct PaperThumbnail: View {
    let item: CaptureItem
    let defaultFrame: FrameSettings
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Color(hex: 0xE9EBEF)
            if let image {
                Image(decorative: image, scale: 2).resizable().scaledToFill()
            }
        }
        .frame(width: 78, height: 62)
        .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .padding(1.5)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Color.white.opacity(0.92)))
        .task(id: item.thumbnailKey) {
            if let cached = ThumbnailLoader.shared.cached(item) {
                image = cached
            } else {
                image = await ThumbnailLoader.shared.image(for: item, defaultFrame: defaultFrame)
            }
        }
    }
}

struct FolderArt: View {
    private static let bleed: CGFloat = 24

    let color: UInt32
    let papers: [CaptureItem]
    let bundleID: String?
    let pill: String
    let isOpen: Bool
    let defaultFrame: FrameSettings

    private let rest: [(x: CGFloat, y: CGFloat, angle: Double)] = [(-29, -36, -12), (33, -31, 10), (2, -42, -2)]
    private let open: [(x: CGFloat, y: CGFloat, angle: Double)] = [(-40, -43, -18), (43, -38, 16), (2, -54, -2)]

    private var muted: UInt32 {
        let channels = [16, 8, 0].map { Double((color >> UInt32($0)) & 0xFF) }
        let gray = channels.reduce(0, +) / 3
        let mixed = channels.map { UInt32(($0 + (gray - $0) * 0.26) * 0.94) }
        return mixed[0] << 16 | mixed[1] << 8 | mixed[2]
    }

    var body: some View {
        let color = muted
        return ZStack(alignment: .bottom) {
            FolderBackShape()
                .fill(LinearGradient(
                    colors: [Color.mix(color, with: 0x000000, 0.28), Color.mix(color, with: 0x000000, 0.52)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .frame(width: 156, height: 116)
            ForEach(Array(papers.prefix(3).enumerated()), id: \.element.id) { index, item in
                let place = (isOpen ? open : rest)[papers.count == 1 ? 2 : index]
                PaperThumbnail(item: item, defaultFrame: defaultFrame)
                    .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
                    .rotationEffect(.degrees(place.angle))
                    .offset(x: place.x, y: place.y - 22)
            }
            front
        }
        .frame(width: 176, height: 146, alignment: .bottom)
        .padding(Self.bleed)
        .drawingGroup()
        .padding(-Self.bleed)
    }

    private var front: some View {
        let glassy = !papers.isEmpty
        let shape = FolderFrontShape(tilt: isOpen ? 1 : 0)
        let color = muted
        return ZStack(alignment: .bottom) {
            shape
                .fill(LinearGradient(
                    colors: [
                        Color.mix(color, with: 0xFFFFFF, glassy ? 0.3 : 0.08).opacity(glassy ? 0.93 : 1),
                        Color.mix(color, with: 0x000000, glassy ? 0.06 : 0.12).opacity(glassy ? 0.97 : 1),
                        Color.mix(color, with: 0x000000, 0.34)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ))
            if glassy {
                shape
                    .fill(RadialGradient(
                        colors: [Color.white.opacity(0.42), Color.white.opacity(0)],
                        center: UnitPoint(x: 0.36, y: 0.02),
                        startRadius: 2,
                        endRadius: 74
                    ))
                shape
                    .fill(RadialGradient(
                        colors: [Color.white.opacity(0.26), Color.white.opacity(0)],
                        center: UnitPoint(x: 0.74, y: 0),
                        startRadius: 2,
                        endRadius: 58
                    ))
            }
            shape
                .fill(LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.5)))
                .mask(
                    ZStack {
                        shape.fill(Color.white)
                        shape.fill(Color.black).offset(y: 1.2).blendMode(.destinationOut)
                    }
                    .compositingGroup()
                )
            HStack(spacing: 4) {
                if let icon = bundleID.flatMap(AppIcons.icon) {
                    Image(nsImage: icon).resizable().frame(width: 22, height: 22)
                }
                Spacer(minLength: 0)
                Text(pill)
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.95))
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Color.white.opacity(0.2)))
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 9)
        }
        .frame(width: 166, height: 80)
    }
}

@MainActor
enum LiveScroll {
    private(set) static var isActive = false

    static let observe: Void = {
        for (name, active) in [(NSScrollView.willStartLiveScrollNotification, true), (NSScrollView.didEndLiveScrollNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { isActive = active }
            }
        }
    }()
}

struct FolderCard: View {
    static let width: CGFloat = 214
    static let height: CGFloat = 212

    @ObservedObject var library: Library
    let folder: FolderInfo
    var forcesHover = false
    @State private var isHovered = false
    @State private var hoverTask: Task<Void, Never>?

    private var isLit: Bool { isHovered || forcesHover }

    private var detail: String {
        let prints = Format.prints(library.folderTotals[folder.path] ?? 0)
        let children = library.subfolders(of: folder.path).count
        guard children > 0 else { return prints }
        return L10n.tr("library.folder.detail", prints, children == 1 ? L10n.tr("library.folder.subfolders.one") : L10n.tr("library.folder.subfolders.other", children))
    }

    var body: some View {
        let papers = library.folderLatest[folder.path] ?? []
        Button {
            library.section = .folder(folder.path)
        } label: {
            VStack(spacing: 0) {
                FolderArt(
                    color: folder.color,
                    papers: papers,
                    bundleID: folder.marker.bundleID ?? papers.first?.appBundleID,
                    pill: papers.first.map { Format.age($0.createdAt) } ?? L10n.tr("library.folder.empty"),
                    isOpen: isLit && !papers.isEmpty,
                    defaultFrame: library.defaultFrame
                )
                Text(folder.name)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)
                    .padding(.top, 12)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.dimText)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 14)
            .frame(width: Self.width, height: Self.height)
            .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(isLit ? Theme.hover : Color.clear))
        }
        .buttonStyle(ClickableButtonStyle())
        .onHover { hovering in
            LiveScroll.observe
            hoverTask?.cancel()
            guard hovering != isHovered else { return }
            hoverTask = Task {
                if hovering { try? await Task.sleep(nanoseconds: 70_000_000) }
                while LiveScroll.isActive, !Task.isCancelled { try? await Task.sleep(nanoseconds: 50_000_000) }
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.38, dampingFraction: 0.68)) { isHovered = hovering }
            }
        }
        .contextMenu { FolderMenu(library: library, folder: folder) }
    }
}

struct FolderMenu: View {
    let library: Library
    let folder: FolderInfo

    private var names: [String] {
        ["lilac", "blue", "yellow", "orange", "green", "pink", "silver"].map { L10n.tr("library.color.\($0)") }
    }

    var body: some View {
        Button(L10n.tr("common.rename")) { library.present(.renameFolder(folder.path)) }
        Menu(L10n.tr("library.folder.color")) {
            Button(L10n.tr("library.color.automatic")) { library.setFolderColor(nil, folder: folder.path) }
            Divider()
            ForEach(Array(FolderInfo.palette.enumerated()), id: \.offset) { index, color in
                Button(names[index]) { library.setFolderColor(color, folder: folder.path) }
            }
        }
        Button(L10n.tr("library.folder.delete")) { library.present(.deleteFolder(folder.path, library.itemsUnder(folder: folder.path))) }
    }
}
