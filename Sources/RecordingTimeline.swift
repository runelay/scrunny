import AppKit
import SwiftUI

struct RecordingTimelineView: View {
    @ObservedObject var model: RecordingEditorModel
    @State private var blockDrag: (id: UUID, start: Double)?
    @State private var scrubbing = false
    @State private var hover = HoverTracker()

    private static let space = "recording.timeline"
    private let clipHeight: CGFloat = 58
    private let trackHeight: CGFloat = 30
    private let gap: CGFloat = 8

    private var tracksHeight: CGFloat { clipHeight + (gap + trackHeight) * 2 }

    var body: some View {
        VStack(spacing: 8) {
            toolbar
            GeometryReader { proxy in
                let width = max(1, proxy.size.width)
                ZStack(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: gap) {
                        clipTrack(width: width)
                        zoomTrack(width: width)
                        speedTrack(width: width)
                    }
                    TimelinePlayhead(clock: model.clock, duration: model.duration, width: width, height: tracksHeight)
                }
                .coordinateSpace(name: Self.space)
            }
            .frame(height: tracksHeight)
            .inspectFrame("recording.timeline")
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Button {
                model.togglePlay()
            } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(ToolButtonStyle(isActive: false))
            .inspectFrame("recording.play")
            .help(L10n.tr("video.timeline.play"))
            TimelineTimeLabel(model: model, clock: model.clock)
            Spacer()
            selectionActions
            BarIconButton(symbol: "scissors", help: L10n.tr("video.timeline.split")) { model.splitAtPlayhead() }
            BarIconButton(symbol: "plus.magnifyingglass", help: L10n.tr("video.timeline.add_zoom")) { model.addZoom() }
        }
        .frame(height: 32)
    }

    @ViewBuilder
    private var selectionActions: some View {
        switch model.selection {
        case .clip(let range):
            if let clip = model.clips.first(where: { $0.range == range }) {
                Button(clip.isCut ? L10n.tr("video.timeline.restore") : L10n.tr("video.timeline.cut")) { model.toggleClip(clip) }
                    .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                    .disabled(!clip.isCut && model.clips.filter { !$0.isCut }.count <= 1)
                    .inspectFrame("recording.timeline.cut")
                    .transition(.opacity)
            }
        case .zoom(let id):
            Button(L10n.tr("video.zoom.remove")) { model.deleteZoom(id) }
                .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                .transition(.opacity)
        case .speed(let id):
            Button(L10n.tr("video.speed.remove")) { model.deleteSpeed(id) }
                .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                .transition(.opacity)
        case nil:
            EmptyView()
        }
    }

    private func x(_ time: Double, _ width: CGFloat) -> CGFloat {
        guard model.duration > 0 else { return 0 }
        return CGFloat(time / model.duration) * width
    }

    private func time(_ x: CGFloat, _ width: CGFloat) -> Double {
        min(max(0, Double(x / width) * model.duration), model.duration)
    }

    private func clipTrack(width: CGFloat) -> some View {
        let trim = model.project.trimRange(duration: model.duration)
        return ZStack(alignment: .topLeading) {
            ThumbnailStrip(images: model.thumbnails)
                .frame(width: width, height: clipHeight)
            CursorRect(cursor: .pointingHand)
                .frame(width: max(0, x(trim.end, width) - x(trim.start, width) - 20), height: clipHeight)
                .offset(x: x(trim.start, width) + 10)
            ForEach(model.clips) { clip in
                clipOverlay(clip, width: width)
            }
            Rectangle()
                .fill(Color.black.opacity(0.55))
                .frame(width: x(trim.start, width), height: clipHeight)
            Rectangle()
                .fill(Color.black.opacity(0.55))
                .frame(width: max(0, width - x(trim.end, width)), height: clipHeight)
                .offset(x: x(trim.end, width))
            trimHandle(at: x(trim.start, width), edge: .leading, width: width)
            trimHandle(at: x(trim.end, width), edge: .trailing, width: width)
            if model.splitMode {
                SplitGuide(hover: hover, height: clipHeight)
            }
        }
        .frame(width: width, height: clipHeight, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .contentShape(Rectangle())
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let location): hover.x = min(max(0, location.x), width)
            case .ended: hover.x = nil
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                .onChanged { value in
                    guard !NSEvent.modifierFlags.contains(.option) else { return }
                    if !scrubbing {
                        scrubbing = true
                        model.pause()
                    }
                    model.seek(toSource: time(value.location.x, width))
                }
                .onEnded { value in
                    scrubbing = false
                    guard abs(value.translation.width) < 3 else { return }
                    let at = time(value.location.x, width)
                    if NSEvent.modifierFlags.contains(.option) {
                        model.selection = nil
                        model.split(at: at)
                        return
                    }
                    let clips = model.clips
                    if clips.count > 1, let clip = clips.first(where: { $0.range.contains(at) }) {
                        withAnimation(Theme.spring) { model.selection = .clip(clip.range) }
                    } else {
                        model.selection = nil
                    }
                }
        )
    }

    private func clipOverlay(_ clip: TimelineClip, width: CGFloat) -> some View {
        let start = x(clip.range.start, width)
        let length = max(2, x(clip.range.end, width) - start)
        let selected = model.selection == .clip(clip.range)
        return ZStack {
            if clip.isCut {
                Rectangle().fill(Color.black.opacity(0.62))
                Image(systemName: "scissors")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .opacity(length > 28 ? 1 : 0)
            }
            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                .strokeBorder(selected ? Theme.emphasis : Color.white.opacity(0.18), lineWidth: selected ? 2 : 1)
        }
        .frame(width: length, height: clipHeight)
        .offset(x: start)
        .allowsHitTesting(false)
    }

    private func trimHandle(at position: CGFloat, edge: ZoomEdge, width: CGFloat) -> some View {
        let handleWidth: CGFloat = 10
        return RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
            .fill(Theme.emphasis)
            .overlay(
                Capsule()
                    .fill(Theme.window)
                    .frame(width: 2, height: 18)
            )
            .frame(width: handleWidth, height: clipHeight)
            .overlay(CursorRect(cursor: .resizeLeftRight))
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        model.pause()
                        let at = time(value.location.x, width)
                        if edge == .leading {
                            model.setTrim(start: at)
                            model.seek(toSource: model.project.trimRange(duration: model.duration).start)
                        } else {
                            model.setTrim(end: at)
                            model.seek(toSource: max(0, model.project.trimRange(duration: model.duration).end - 0.02))
                        }
                    }
            )
            .offset(x: edge == .leading ? position : position - handleWidth)
            .help(L10n.tr("video.timeline.trim"))
    }

    private func zoomTrack(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .fill(Theme.control)
                .frame(width: width, height: trackHeight)
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(count: 2, coordinateSpace: .named(Self.space))
                        .onEnded { value in model.addZoom(at: time(value.location.x, width)) }
                        .exclusively(before: TapGesture().onEnded { model.selection = nil })
                )
            if model.segments.isEmpty {
                emptyLabel(L10n.tr("video.timeline.zoom_empty"), width: width)
            }
            ForEach(model.segments) { segment in
                segmentBlock(
                    id: segment.id,
                    range: segment.range,
                    selection: .zoom(segment.id),
                    symbol: "plus.magnifyingglass",
                    label: String(format: "%.1f×", segment.scale),
                    colors: (Theme.badgeText, Theme.badgeFill),
                    help: L10n.tr("video.timeline.zoom_help"),
                    width: width,
                    move: { model.moveZoom(segment.id, start: $0) },
                    resize: { model.resizeZoom(segment.id, edge: $0, to: $1) }
                )
            }
        }
        .frame(width: width, height: trackHeight, alignment: .topLeading)
    }

    private func speedTrack(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .fill(Theme.control)
                .frame(width: width, height: trackHeight)
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(count: 2, coordinateSpace: .named(Self.space))
                        .onEnded { value in model.addSpeed(at: time(value.location.x, width)) }
                        .exclusively(before: TapGesture().onEnded { model.selection = nil })
                )
            if model.speedSegments.isEmpty {
                emptyLabel(model.hasTypingData ? L10n.tr(model.project.speed.autoTyping ? "video.timeline.speed_none" : "video.timeline.speed_empty") : model.typingNotice, width: width)
            }
            ForEach(model.speedSegments) { segment in
                segmentBlock(
                    id: segment.id,
                    range: segment.range,
                    selection: .speed(segment.id),
                    symbol: "forward.fill",
                    label: SpeedSegment.label(segment.rate),
                    colors: (Theme.speedText, Theme.speedFill),
                    help: L10n.tr("video.timeline.speed_help"),
                    width: width,
                    move: { model.moveSpeed(segment.id, start: $0) },
                    resize: { model.resizeSpeed(segment.id, edge: $0, to: $1) }
                )
            }
        }
        .frame(width: width, height: trackHeight, alignment: .topLeading)
    }

    private func emptyLabel(_ text: String, width: CGFloat) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Theme.dimText)
            .frame(width: width, height: trackHeight)
            .allowsHitTesting(false)
    }

    private func segmentBlock(
        id: UUID,
        range: TimeRange,
        selection: TimelineSelection,
        symbol: String,
        label: String,
        colors: (text: Color, fill: Color),
        help: String,
        width: CGFloat,
        move: @escaping (Double) -> Void,
        resize: @escaping (ZoomEdge, Double) -> Void
    ) -> some View {
        let start = x(range.start, width)
        let length = max(12, x(range.end, width) - start)
        let selected = model.selection == selection
        let edgeWidth: CGFloat = min(8, length / 3)
        return ZStack {
            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                .fill(selected ? colors.text.opacity(0.42) : colors.fill)
            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                .strokeBorder(selected ? colors.text : Color.clear, lineWidth: 1.5)
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(label)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(colors.text)
            .opacity(length > 54 ? 1 : 0)
            .allowsHitTesting(false)
            HStack(spacing: 0) {
                edgeHandle(selection: selection, edge: .leading, width: width, resize: resize)
                    .frame(width: edgeWidth)
                CursorRect(cursor: .pointingHand)
                edgeHandle(selection: selection, edge: .trailing, width: width, resize: resize)
                    .frame(width: edgeWidth)
            }
        }
        .frame(width: length, height: trackHeight)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                .onChanged { value in
                    if blockDrag?.id != id {
                        blockDrag = (id, range.start)
                        model.selection = selection
                    }
                    guard let origin = blockDrag, abs(value.translation.width) >= 2 else { return }
                    move(origin.start + Double(value.translation.width / width) * model.duration)
                }
                .onEnded { value in
                    blockDrag = nil
                    if abs(value.translation.width) < 2 {
                        model.seek(toSource: range.start)
                    }
                }
        )
        .offset(x: start)
        .animation(blockDrag == nil ? Theme.spring : nil, value: range.start)
        .help(help)
    }

    private func edgeHandle(selection: TimelineSelection, edge: ZoomEdge, width: CGFloat, resize: @escaping (ZoomEdge, Double) -> Void) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .overlay(CursorRect(cursor: .resizeLeftRight))
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        model.selection = selection
                        resize(edge, time(value.location.x, width))
                    }
            )
    }
}

struct ThumbnailStrip: View {
    let images: [CGImage]

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                if images.isEmpty {
                    Theme.control
                } else {
                    ForEach(images.indices, id: \.self) { index in
                        Image(decorative: images[index], scale: 1)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width / CGFloat(images.count), height: proxy.size.height)
                            .clipped()
                    }
                }
            }
        }
        .background(Theme.control)
        .allowsHitTesting(false)
    }
}

struct TimelinePlayhead: View {
    @ObservedObject var clock: PlaybackClock
    let duration: Double
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let position = duration > 0 ? CGFloat(min(max(clock.time / duration, 0), 1)) * width : 0
        ZStack(alignment: .top) {
            Rectangle()
                .fill(Theme.emphasis)
                .frame(width: 2, height: height + 6)
            Circle()
                .fill(Theme.emphasis)
                .frame(width: 10, height: 10)
                .offset(y: -5)
        }
        .offset(x: position - 1, y: -3)
        .allowsHitTesting(false)
    }
}

struct TimelineTimeLabel: View {
    @ObservedObject var model: RecordingEditorModel
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        Text("\(Format.duration(model.timeMap.output(at: clock.time))) / \(total)")
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .foregroundStyle(Theme.secondaryText)
    }

    private var total: String {
        let map = model.timeMap
        guard map.isSpedUp else { return Format.duration(map.duration) }
        return "\(Format.duration(map.sourceDuration)) → \(Format.duration(map.duration))"
    }
}

final class HoverTracker: ObservableObject {
    @Published var x: CGFloat?
}

struct SplitGuide: View {
    @ObservedObject var hover: HoverTracker
    let height: CGFloat

    var body: some View {
        if let x = hover.x {
            ZStack(alignment: .top) {
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(width: 2, height: height)
                Image(systemName: "scissors")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.accentColor))
                    .offset(y: 4)
            }
            .frame(width: 20)
            .offset(x: x - 10)
            .allowsHitTesting(false)
        }
    }
}
