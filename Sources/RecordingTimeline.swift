import AppKit
import SwiftUI

struct TimelineGrab: Equatable {
    enum Mode {
        case move, leading, trailing
    }

    let target: TimelineSelection
    let mode: Mode
    var origin: Double
    var excess: CGFloat = 0
}

struct TimelineBlock: Identifiable, Equatable {
    let id: UUID
    let range: TimeRange
    let selection: TimelineSelection
    let symbol: String
    let label: String
    let caption: String?
    let isAuto: Bool
    var detail: String?
    var audio: URL?
    var audioStart = 0.0
}

struct TimelineLane {
    let title: String
    let symbol: String
    let height: CGFloat
    let fill: Color
    let empty: String
    let help: String
    let add: (Double) -> Void
    let move: (UUID, Double) -> Void
    let resize: (UUID, ZoomEdge, Double) -> Void
    let range: (UUID) -> TimeRange?
}

private struct KeyedClip: Identifiable {
    let id: Double
    let clip: TimelineClip
}

struct RecordingTimelineView: View {
    @ObservedObject var model: RecordingEditorModel
    @ObservedObject private var waveforms = WaveformStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grab: TimelineGrab?
    @State private var scrubbing = false
    @State private var hover = HoverTracker()
    @State private var zoom: CGFloat = 1
    @State private var scroll: CGFloat = 0

    static let zoomRange: ClosedRange<CGFloat> = 1...12
    static let toolbarHeight: CGFloat = 28
    static let rulerHeight: CGFloat = 22
    static let clipHeight: CGFloat = 52
    static let zoomHeight: CGFloat = 34
    static let speedHeight: CGFloat = 22
    static let voiceHeight: CGFloat = 24
    static let gutter: CGFloat = 88
    static let gap: CGFloat = 6
    static let spacing: CGFloat = 12
    static let topGap: CGFloat = 8
    static let stageGap: CGFloat = 4
    static let inset: CGFloat = 10
    static let stageHeight: CGFloat = 22

    private enum LaneKind: Hashable {
        case zoom, speed, voice, layout, mask
    }

    static func laneCount(_ model: RecordingEditorModel) -> Int {
        var count = 0
        if !model.segments.isEmpty { count += 1 }
        if !model.speedSegments.isEmpty { count += 1 }
        if !model.project.voiceovers.isEmpty || model.voiceStart != nil || model.isRecordingVoiceover { count += 1 }
        if !model.project.layouts.isEmpty { count += 1 }
        if !model.project.masks.isEmpty { count += 1 }
        return count
    }

    private var shownLanes: [LaneKind] {
        var lanes: [LaneKind] = []
        if !model.segments.isEmpty { lanes.append(.zoom) }
        if !model.speedSegments.isEmpty { lanes.append(.speed) }
        if !model.project.voiceovers.isEmpty || model.voiceStart != nil || model.isRecordingVoiceover { lanes.append(.voice) }
        if !model.project.layouts.isEmpty { lanes.append(.layout) }
        if !model.project.masks.isEmpty { lanes.append(.mask) }
        return lanes
    }

    private func laneInfo(_ kind: LaneKind) -> TimelineLane {
        switch kind {
        case .zoom: return zoomLane
        case .speed: return speedLane
        case .voice: return voiceLane
        case .layout: return layoutLane
        case .mask: return maskLane
        }
    }

    private func laneBlocks(_ kind: LaneKind) -> [TimelineBlock] {
        switch kind {
        case .zoom: return zoomBlocks
        case .speed: return speedBlocks
        case .voice: return voiceBlocks
        case .layout: return layoutBlocks
        case .mask: return maskBlocks
        }
    }

    private var tracksHeight: CGFloat {
        shownLanes.reduce(Self.clipHeight) { $0 + laneInfo($1).height + Self.gap }
    }

    private func laneFade(delay: Double = 0) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let rise = AnyTransition.modifier(active: LaneReveal(progress: 0), identity: LaneReveal(progress: 1))
        return .asymmetric(
            insertion: rise.animation(Theme.spring.delay(delay)),
            removal: rise.animation(.easeOut(duration: 0.18))
        )
    }

    private static let space = "recording.timeline"

    private var elastic: Animation? { reduceMotion ? nil : Theme.elastic }
    private var settle: Animation? { reduceMotion ? nil : Theme.settle }
    private var pop: AnyTransition { reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity) }

    var body: some View {
        GeometryReader { proxy in
            let viewport = max(1, proxy.size.width - Self.inset * 2 - Self.gutter)
            VStack(spacing: Self.spacing) {
                toolbar(viewport: viewport)
                HStack(alignment: .top, spacing: 0) {
                    laneNames
                    tracks(viewport: viewport)
                }
            }
        }
        .frame(height: Self.toolbarHeight + Self.spacing + Self.rulerHeight + tracksHeight, alignment: .top)
        .animation(reduceMotion ? nil : Theme.spring, value: shownLanes)
    }

    private var laneNames: some View {
        let rows: [(String, String, CGFloat)] = [(L10n.tr("video.timeline.lane.clips"), "film", Self.clipHeight)]
            + shownLanes.map { kind in
                let lane = laneInfo(kind)
                return (lane.title, lane.symbol, lane.height)
            }
        return VStack(alignment: .leading, spacing: Self.gap) {
            ForEach(rows, id: \.0) { row in
                let icon = Image(systemName: row.1)
                    .font(.system(size: 9.5, weight: .medium))
                    .frame(width: 14)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        icon
                        Text(row.0)
                            .font(.system(size: 10.5, weight: .medium))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    icon
                }
                .foregroundStyle(Theme.dimText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: row.2)
                .help(row.0)
                .transition(laneFade(delay: 0.05))
            }
        }
        .padding(.top, Self.rulerHeight)
        .padding(.leading, Self.inset)
        .frame(width: Self.gutter, alignment: .leading)
        .accessibilityHidden(true)
    }

    private func toolbar(viewport: CGFloat) -> some View {
        let leading = Self.inset
        let actions: CGFloat
        switch model.selection {
        case nil: actions = 0
        case .layout, .mask: actions = 340
        default: actions = 130
        }
        let reserved = max(leading + 64 + actions, Self.inset + 170)
        let budget = max(120, viewport + Self.gutter + Self.inset * 2 - reserved * 2 - 16)
        return ZStack {
            HStack(spacing: 6) {
                TimelineAddButton(model: model)
                Button {
                    model.splitAtPlayhead()
                } label: {
                    Image(systemName: "scissors")
                        .rotationEffect(.degrees(model.splitMode && !reduceMotion ? -18 : 0))
                }
                .buttonStyle(GhostIconButtonStyle(isActive: model.splitMode))
                .background(GlassMaterial(color: Theme.violet).opacity(model.splitMode ? 1 : 0))
                .animation(reduceMotion ? nil : Theme.elastic, value: model.splitMode)
                .help(L10n.tr("video.timeline.split"))
                .accessibilityLabel(L10n.tr("video.timeline.split"))
                selectionActions
                Spacer(minLength: 8)
                zoomControl(viewport: viewport)
            }
            .padding(.leading, leading)
            .padding(.trailing, Self.inset)
            ViewThatFits(in: .horizontal) {
                transport(side: 150, showsTotal: true, showsSpeed: true)
                transport(side: 92, showsTotal: true, showsSpeed: false)
                transport(side: 56, showsTotal: false, showsSpeed: false)
            }
            .frame(maxWidth: budget)
        }
        .frame(height: Self.toolbarHeight)
        .animation(reduceMotion ? nil : Theme.spring, value: model.selection)
    }

    private func transport(side: CGFloat, showsTotal: Bool, showsSpeed: Bool) -> some View {
        HStack(spacing: 10) {
            TimelineClockLabel(model: model, clock: model.clock)
                .frame(width: side, alignment: .trailing)
            HStack(spacing: 2) {
                Button {
                    model.step(frames: -1)
                } label: {
                    Image(systemName: "backward.frame.fill")
                }
                .buttonStyle(GhostIconButtonStyle(iconSize: 11))
                .help(L10n.tr("video.timeline.previous_frame"))
                .accessibilityLabel(L10n.tr("video.timeline.previous_frame"))
                Button {
                    model.togglePlay()
                } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .symbolSwap()
                        .animation(reduceMotion ? nil : Theme.settle, value: model.isPlaying)
                }
                .buttonStyle(GhostIconButtonStyle(iconSize: 14))
                .inspectFrame("recording.play")
                .help(L10n.tr("video.timeline.play"))
                .accessibilityLabel(L10n.tr("video.timeline.play"))
                Button {
                    model.step(frames: 1)
                } label: {
                    Image(systemName: "forward.frame.fill")
                }
                .buttonStyle(GhostIconButtonStyle(iconSize: 11))
                .help(L10n.tr("video.timeline.next_frame"))
                .accessibilityLabel(L10n.tr("video.timeline.next_frame"))
            }
            HStack(spacing: 8) {
                if showsTotal {
                    Text(total)
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.dimText)
                        .lineLimit(1)
                        .fixedSize()
                }
                if showsSpeed {
                    Menu {
                        ForEach(RecordingEditorModel.playbackRates, id: \.self) { rate in
                            Button {
                                model.playbackRate = rate
                            } label: {
                                if rate == model.playbackRate {
                                    Label(SpeedSegment.label(Double(rate)), systemImage: "checkmark")
                                } else {
                                    Text(SpeedSegment.label(Double(rate)))
                                }
                            }
                        }
                    } label: {
                        Label(SpeedSegment.label(Double(model.playbackRate)), systemImage: "gauge.with.dots.needle.33percent")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .clickableCursor()
                    .help(L10n.tr("video.timeline.playback_speed"))
                    .accessibilityLabel(L10n.tr("video.timeline.playback_speed"))
                }
                Spacer(minLength: 0)
            }
            .frame(width: side, alignment: .leading)
        }
        .fixedSize()
    }

    private var total: String {
        let map = model.timeMap
        guard map.isSpedUp else { return Format.duration(map.duration) }
        return "\(Format.duration(map.sourceDuration)) → \(Format.duration(map.duration))"
    }

    @ViewBuilder
    private var selectionActions: some View {
        switch model.selection {
        case .clip(let range):
            if let clip = model.clips.first(where: { $0.range == range }) {
                Button(clip.isCut ? L10n.tr("video.timeline.restore") : L10n.tr("video.timeline.cut")) { model.toggleClip(clip) }
                    .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
                    .disabled(!clip.isCut && model.clips.filter { !$0.isCut }.count <= 1)
                    .inspectFrame("recording.timeline.cut")
                    .transition(pop)
            }
        case .zoom(let id):
            Button(L10n.tr("video.zoom.remove")) { model.deleteZoom(id) }
                .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
                .transition(pop)
        case .speed(let id):
            Button(L10n.tr("video.speed.remove")) { model.deleteSpeed(id) }
                .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
                .transition(pop)
        case .voice(let id):
            Button(L10n.tr("video.voiceover.remove")) { model.deleteVoiceover(id) }
                .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
                .transition(pop)
        case .layout, .mask:
            StageSelectionActions(model: model)
                .transition(pop)
        case nil:
            EmptyView()
        }
    }

    private func zoomControl(viewport: CGFloat) -> some View {
        let span = log(Double(Self.zoomRange.upperBound))
        return HStack(spacing: 4) {
            Button {
                setZoom(zoom / 1.5, viewport: viewport, anchor: nil, animation: elastic)
            } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            .buttonStyle(GhostIconButtonStyle(iconSize: 12))
            .disabled(zoom <= Self.zoomRange.lowerBound)
            .accessibilityLabel(L10n.tr("video.timeline.zoom_out"))
            Slider(
                value: Binding(
                    get: { log(Double(zoom)) / span },
                    set: { setZoom(CGFloat(exp($0 * span)), viewport: viewport, anchor: nil, animation: settle) }
                ),
                in: 0...1
            )
            .controlSize(.mini)
            .tint(.accentColor)
            .frame(width: 96)
            .clickableCursor()
            .accessibilityLabel(L10n.tr("video.timeline.zoom"))
            Button {
                setZoom(zoom * 1.5, viewport: viewport, anchor: nil, animation: elastic)
            } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            .buttonStyle(GhostIconButtonStyle(iconSize: 12))
            .disabled(zoom >= Self.zoomRange.upperBound)
            .accessibilityLabel(L10n.tr("video.timeline.zoom_in"))
        }
        .help(L10n.tr("video.timeline.zoom"))
    }

    private func tracks(viewport: CGFloat) -> some View {
        let width = viewport * zoom
        let offset = limit(scroll, viewport: viewport, zoom: zoom)
        let height = Self.rulerHeight + tracksHeight
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                ruler(width: width)
                VStack(alignment: .leading, spacing: Self.gap) {
                    clipTrack(width: width)
                    ForEach(shownLanes, id: \.self) { kind in
                        lane(laneBlocks(kind), laneInfo(kind), width: width)
                            .overlay(alignment: .topLeading) {
                                if kind == .voice, let start = model.voiceStart {
                                    LiveVoiceClip(
                                        model: model,
                                        clock: model.clock,
                                        start: start,
                                        pointsPerSecond: model.duration > 0 ? width / CGFloat(model.duration) : 0,
                                        height: Self.voiceHeight
                                    )
                                    .offset(x: x(start, width) + 1)
                                    .transition(pop)
                                }
                            }
                            .transition(laneFade())
                    }
                }
                .inspectFrame("recording.timeline")
            }
            TimelinePlayhead(clock: model.clock, duration: model.duration, width: width, height: height, isDragging: scrubbing && !reduceMotion)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .coordinateSpace(name: Self.space)
        .offset(x: Self.inset - offset)
        .frame(width: viewport + Self.inset * 2, height: height, alignment: .topLeading)
        .clipped()
        .background(
            TimelineScrollMonitor(
                onScroll: { delta in scrollBy(delta, viewport: viewport) },
                onMagnify: { amount, position in
                    setZoom(zoom * (1 + amount), viewport: viewport, anchor: min(max(0, position - Self.inset), viewport), animation: nil)
                }
            )
        )
        .onReceive(model.clock.$time) { follow($0, viewport: viewport) }
    }

    private func limit(_ value: CGFloat, viewport: CGFloat, zoom: CGFloat) -> CGFloat {
        min(max(0, value), max(0, viewport * (zoom - 1)))
    }

    private func scrollBy(_ delta: CGFloat, viewport: CGFloat) -> Bool {
        guard zoom > 1 else { return false }
        scroll = limit(limit(scroll, viewport: viewport, zoom: zoom) - delta, viewport: viewport, zoom: zoom)
        return true
    }

    private func setZoom(_ value: CGFloat, viewport: CGFloat, anchor: CGFloat?, animation: Animation?) {
        let next = min(max(value, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        guard next != zoom else { return }
        let current = limit(scroll, viewport: viewport, zoom: zoom)
        var pin = viewport / 2
        if let anchor {
            pin = anchor
        } else {
            let position = x(model.clock.time, viewport * zoom) - current
            if position >= 0, position <= viewport {
                pin = position
            }
        }
        let target = limit((current + pin) / zoom * next - pin, viewport: viewport, zoom: next)
        withAnimation(animation) {
            zoom = next
            scroll = target
        }
    }

    private func follow(_ time: Double, viewport: CGFloat) {
        guard zoom > 1, !scrubbing, grab == nil, model.duration > 0 else { return }
        let position = x(time, viewport * zoom)
        let visible = position - limit(scroll, viewport: viewport, zoom: zoom)
        guard visible < 0 || visible > viewport else { return }
        let target = limit(position - viewport * 0.15, viewport: viewport, zoom: zoom)
        withAnimation(reduceMotion ? nil : Theme.spring) { scroll = target }
    }

    private func x(_ time: Double, _ width: CGFloat) -> CGFloat {
        guard model.duration > 0 else { return 0 }
        return CGFloat(time / model.duration) * width
    }

    private func rawTime(_ x: CGFloat, _ width: CGFloat) -> Double {
        Double(x / width) * model.duration
    }

    private func time(_ x: CGFloat, _ width: CGFloat) -> Double {
        min(max(0, rawTime(x, width)), model.duration)
    }

    private func scrub(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if !scrubbing {
                    scrubbing = true
                    model.pause()
                }
                model.seek(toSource: time(value.location.x, width))
            }
            .onEnded { _ in scrubbing = false }
    }

    private func tickStep(_ width: CGFloat) -> Double {
        guard model.duration > 0 else { return 1 }
        let perSecond = Double(width) / model.duration
        return [1, 2, 5, 10, 15, 30, 60, 120, 300, 600].first { $0 * perSecond >= 64 } ?? 1200
    }

    private func ruler(width: CGFloat) -> some View {
        let step = tickStep(width)
        let count = model.duration > 0 ? Int(model.duration / step) : 0
        let labels = count >= 1 ? (1...count).map { Double($0) * step } : []
        let splits = model.clips.dropFirst().map(\.range.start)
        return ZStack(alignment: .topLeading) {
            Color.clear
            RulerTicks(step: step, duration: model.duration)
                .stroke(Theme.dimText.opacity(0.55), lineWidth: 1)
                .frame(width: width, height: Self.rulerHeight)
            ForEach(labels, id: \.self) { at in
                Text(Format.duration(at))
                    .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.dimText)
                    .fixedSize()
                    .frame(width: 44)
                    .offset(x: x(at, width) - 22, y: 1)
                    .transition(.opacity)
            }
            ForEach(splits, id: \.self) { at in
                Image(systemName: "scissors")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Theme.primaryText)
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(Theme.segment))
                    .offset(x: x(at, width) - 8, y: Self.rulerHeight - 18)
                    .transition(pop)
            }
        }
        .frame(width: width, height: Self.rulerHeight, alignment: .topLeading)
        .contentShape(Rectangle())
        .pointer(.link)
        .gesture(scrub(width: width))
        .animation(elastic, value: splits)
        .allowsHitTesting(model.duration > 0)
    }

    private func clipTrack(width: CGFloat) -> some View {
        let trim = model.project.trimRange(duration: model.duration)
        let clips = model.clips
        let keyed = clips.enumerated().map { KeyedClip(id: $0.offset == 0 ? -1 : $0.element.range.start, clip: $0.element) }
        return ZStack(alignment: .topLeading) {
            GlassWell()
                .frame(width: width, height: Self.clipHeight)
            Color.clear
                .contentShape(Rectangle())
                .pointer(model.splitMode ? .crosshair : .link)
                .frame(width: max(0, x(trim.end, width) - x(trim.start, width) - 28), height: Self.clipHeight)
                .offset(x: x(trim.start, width) + 14)
            ForEach(keyed) { item in
                clipBlock(item.clip, width: width)
            }
            trimHandle(at: x(trim.start, width), edge: .leading, dimmed: clips.first?.isCut ?? false, width: width)
            trimHandle(at: x(trim.end, width), edge: .trailing, dimmed: clips.last?.isCut ?? false, width: width)
            if model.splitMode {
                SplitGuide(hover: hover, height: Self.clipHeight)
            }
        }
        .frame(width: width, height: Self.clipHeight, alignment: .topLeading)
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
                        withAnimation(settle) { model.selection = .clip(clip.range) }
                    } else {
                        model.selection = nil
                    }
                }
        )
        .animation(elastic, value: model.project.splits)
        .animation(elastic, value: model.project.cuts)
    }

    private func clipLabel(_ range: TimeRange) -> String {
        let seconds = range.duration
        if seconds >= 60 {
            return Format.duration(seconds)
        }
        return seconds < 10 ? String(format: "%.1fs", seconds) : "\(Int(seconds.rounded()))s"
    }

    private func clipRate(_ range: TimeRange) -> String {
        var output = range.duration
        for segment in model.speedSegments where segment.rate > 0 {
            let overlap = min(range.end, segment.end) - max(range.start, segment.start)
            if overlap > 0 {
                output -= overlap * (1 - 1 / segment.rate)
            }
        }
        return SpeedSegment.label(output > 0 ? range.duration / output : 1)
    }

    private func clipBlock(_ clip: TimelineClip, width: CGFloat) -> some View {
        let start = x(clip.range.start, width)
        let length = max(4, x(clip.range.end, width) - start)
        let selected = model.selection == .clip(clip.range)
        let inset: CGFloat = clip.isCut ? 8 : 0
        let shape = RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
        return ZStack {
            if clip.isCut {
                shape.fill(Theme.control)
            } else {
                Color.clear
                    .overlay(alignment: .topLeading) {
                        ThumbnailStrip(images: model.thumbnails)
                            .frame(width: width, height: Self.clipHeight)
                            .offset(x: -(start + 1))
                    }
                    .saturation(0.35)
                GlassMaterial(color: Theme.clip, tint: 0.66, isSelected: selected)
                if let peaks = waveforms.peaks(for: LibraryDisk.video(in: model.captureURL)) {
                    WaveformShape(peaks: peaks, start: clip.range.start, end: clip.range.end)
                        .fill(Theme.waveform)
                        .padding(.vertical, 6)
                        .transition(.opacity)
                }
            }
            HStack(spacing: 4) {
                if clip.isCut {
                    Image(systemName: "scissors")
                        .font(.system(size: 10, weight: .semibold))
                }
                Text(clipLabel(clip.range))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize()
                if !clip.isCut, length > 96 {
                    Text("· \(clipRate(clip.range))")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .opacity(0.85)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .foregroundStyle(clip.isCut ? Theme.dimText : Theme.blockText)
            .shadow(color: Theme.blockShadow.opacity(clip.isCut ? 0 : 1), radius: 1.5, y: 0.5)
            .opacity(length > 44 ? 1 : 0)
            shape.strokeBorder(Theme.emphasis, lineWidth: 1).opacity(selected && clip.isCut ? 1 : 0)
        }
        .frame(width: max(2, length - 2), height: Self.clipHeight - inset * 2)
        .clipShape(shape)
        .offset(x: start + 1, y: inset)
        .allowsHitTesting(false)
        .transition(reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
    }

    private func trimHandle(at position: CGFloat, edge: ZoomEdge, dimmed: Bool, width: CGFloat) -> some View {
        let handleWidth: CGFloat = 12
        return Capsule()
            .fill(dimmed ? Theme.secondaryText : Theme.clipText)
            .frame(width: 3, height: 20)
            .frame(width: handleWidth, height: Self.clipHeight)
            .pointer(.resize)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        scrubbing = true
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
                    .onEnded { _ in scrubbing = false }
            )
            .offset(x: edge == .leading ? position + 2 : position - handleWidth - 2)
            .help(L10n.tr("video.timeline.trim"))
    }

    private var zoomBlocks: [TimelineBlock] {
        model.segments.sorted { $0.start < $1.start }.map { segment in
            TimelineBlock(
                id: segment.id,
                range: segment.range,
                selection: .zoom(segment.id),
                symbol: segment.style == .loupe ? ZoomStyle.loupe.symbol : "plus.magnifyingglass",
                label: String(format: "%.1f×", segment.scale),
                caption: L10n.tr("video.section.zoom"),
                isAuto: segment.isAuto,
                detail: L10n.tr(segment.focus == nil ? "video.zoom.position.auto" : "video.zoom.position.manual")
                    + (segment.style == .loupe ? " · \(ZoomStyle.loupe.title)" : "")
            )
        }
    }

    private var speedBlocks: [TimelineBlock] {
        model.speedSegments.sorted { $0.start < $1.start }.map { segment in
            TimelineBlock(
                id: segment.id,
                range: segment.range,
                selection: .speed(segment.id),
                symbol: "forward.fill",
                label: SpeedSegment.label(segment.rate),
                caption: nil,
                isAuto: segment.isAuto,
                detail: segment.isAuto ? L10n.tr("video.timeline.auto") : nil
            )
        }
    }

    private var voiceBlocks: [TimelineBlock] {
        model.project.voiceovers.sorted { $0.start < $1.start }.map { clip in
            TimelineBlock(
                id: clip.id,
                range: clip.range,
                selection: .voice(clip.id),
                symbol: "mic.fill",
                label: Format.duration(clip.duration),
                caption: nil,
                isAuto: false,
                audio: model.captureURL.appendingPathComponent(clip.file),
                audioStart: clip.offset
            )
        }
    }

    private var layoutBlocks: [TimelineBlock] {
        model.project.layouts.sorted { $0.start < $1.start }.map { block in
            TimelineBlock(
                id: block.id, range: block.range, selection: .layout(block.id),
                symbol: block.mode.symbol, label: block.mode.title, caption: nil, isAuto: false
            )
        }
    }

    private var maskBlocks: [TimelineBlock] {
        model.project.masks.sorted { $0.start < $1.start }.map { block in
            TimelineBlock(
                id: block.id, range: block.range, selection: .mask(block.id),
                symbol: block.style == .blur ? "drop.halffull" : "rectangle.fill", label: block.style.title, caption: nil, isAuto: false
            )
        }
    }

    private var layoutLane: TimelineLane {
        TimelineLane(
            title: L10n.tr("video.timeline.lane.layout"),
            symbol: "rectangle.3.group",
            height: Self.stageHeight,
            fill: Theme.layoutBlock,
            empty: L10n.tr("video.timeline.layout_help"),
            help: L10n.tr("video.timeline.zoom_help"),
            add: { model.addLayout(at: $0) },
            move: { model.moveLayout($0, start: $1) },
            resize: { model.resizeLayout($0, edge: $1, to: $2) },
            range: { id in model.project.layouts.first { $0.id == id }?.range }
        )
    }

    private var maskLane: TimelineLane {
        TimelineLane(
            title: L10n.tr("video.timeline.lane.mask"),
            symbol: "eye.slash",
            height: Self.stageHeight,
            fill: Theme.maskBlock,
            empty: L10n.tr("video.timeline.mask_help"),
            help: L10n.tr("video.timeline.zoom_help"),
            add: { model.addMask(at: $0) },
            move: { model.moveMask($0, start: $1) },
            resize: { model.resizeMask($0, edge: $1, to: $2) },
            range: { id in model.project.masks.first { $0.id == id }?.range }
        )
    }

    private var voiceLane: TimelineLane {
        TimelineLane(
            title: L10n.tr("video.timeline.lane.voice"),
            symbol: "mic",
            height: Self.voiceHeight,
            fill: Theme.voiceBlock,
            empty: L10n.tr("video.timeline.voice_empty"),
            help: L10n.tr("video.timeline.voice_help"),
            add: { time in
                guard !model.isRecordingVoiceover, model.voiceStart == nil else { return }
                model.pause()
                model.seek(toSource: time)
                model.showsVoiceover = true
            },
            move: { model.moveVoiceover($0, start: $1) },
            resize: { model.resizeVoiceover($0, edge: $1, to: $2) },
            range: { id in model.project.voiceovers.first { $0.id == id }?.range }
        )
    }

    private var zoomLane: TimelineLane {
        TimelineLane(
            title: L10n.tr("video.section.zoom"),
            symbol: "plus.magnifyingglass",
            height: Self.zoomHeight,
            fill: Theme.zoomBlock,
            empty: L10n.tr("video.timeline.zoom_empty"),
            help: L10n.tr("video.timeline.zoom_help"),
            add: { model.addZoom(at: $0) },
            move: { model.moveZoom($0, start: $1) },
            resize: { model.resizeZoom($0, edge: $1, to: $2) },
            range: { id in model.segments.first { $0.id == id }?.range }
        )
    }

    private var speedLane: TimelineLane {
        TimelineLane(
            title: L10n.tr("video.timeline.lane.speed"),
            symbol: "forward",
            height: Self.speedHeight,
            fill: Theme.speedBlock,
            empty: model.hasTypingData ? L10n.tr(model.project.speed.autoTyping ? "video.timeline.speed_none" : "video.timeline.speed_empty") : model.typingNotice,
            help: L10n.tr("video.timeline.speed_help"),
            add: { model.addSpeed(at: $0) },
            move: { model.moveSpeed($0, start: $1) },
            resize: { model.resizeSpeed($0, edge: $1, to: $2) },
            range: { id in model.speedSegments.first { $0.id == id }?.range }
        )
    }

    private func lane(_ blocks: [TimelineBlock], _ lane: TimelineLane, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            GlassWell()
                .frame(width: width, height: lane.height)
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(count: 2, coordinateSpace: .named(Self.space))
                        .onEnded { value in lane.add(time(value.location.x, width)) }
                        .exclusively(before: TapGesture().onEnded { model.selection = nil })
                )
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                blockView(block, index: index, in: blocks, lane: lane, width: width)
            }
        }
        .frame(width: width, height: lane.height, alignment: .topLeading)
        .animation(grab == nil ? elastic : nil, value: blocks.map(\.id))
    }

    private static func rubber(_ excess: CGFloat) -> CGFloat {
        let limit: CGFloat = 22
        let value = limit * (1 - 1 / (abs(excess) * 0.55 / limit + 1))
        return excess < 0 ? -value : value
    }

    private func stretch(_ block: TimelineBlock, index: Int, in blocks: [TimelineBlock], perSecond: CGFloat) -> (dx: CGFloat, dw: CGFloat) {
        guard let grab, !reduceMotion, grab.excess != 0 else { return (0, 0) }
        let pull = Self.rubber(grab.excess)
        if grab.target == block.selection {
            switch grab.mode {
            case .move: return (pull, 0)
            case .leading: return (pull, -pull)
            case .trailing: return (0, pull)
            }
        }
        guard let held = blocks.firstIndex(where: { $0.selection == grab.target }) else { return (0, 0) }
        let touches = { (a: Double, b: Double) in abs(a - b) * Double(perSecond) < 1.5 }
        if pull < 0, grab.mode != .trailing, index == held - 1, touches(block.range.end, blocks[held].range.start) {
            return (pull / 2, pull / 2)
        }
        if pull > 0, grab.mode != .leading, index == held + 1, touches(block.range.start, blocks[held].range.end) {
            return (pull, -pull / 2)
        }
        return (0, 0)
    }

    private func release() {
        withAnimation(elastic) { grab = nil }
    }

    private func blockView(_ block: TimelineBlock, index: Int, in blocks: [TimelineBlock], lane: TimelineLane, width: CGFloat) -> some View {
        let perSecond = model.duration > 0 ? width / CGFloat(model.duration) : 0
        let start = x(block.range.start, width)
        let length = max(10, x(block.range.end, width) - start)
        let pull = stretch(block, index: index, in: blocks, perSecond: perSecond)
        let selected = model.selection == block.selection
        let lifted = grab?.target == block.selection
        let edgeWidth: CGFloat = min(8, length / 3)
        return ZStack {
            GlassMaterial(color: lane.fill, isSelected: selected, isLifted: lifted)
            if let url = block.audio, let peaks = waveforms.peaks(for: url) {
                WaveformShape(peaks: peaks, start: block.audioStart, end: block.audioStart + block.range.duration)
                    .fill(Theme.waveform)
                    .padding(.vertical, 3)
                    .allowsHitTesting(false)
            }
            blockLabel(block, length: length, tall: lane.height >= 34)
            HStack(spacing: 0) {
                Capsule().fill(Theme.blockText).frame(width: 3, height: lane.height * 0.42)
                Spacer(minLength: 0)
                Capsule().fill(Theme.blockText).frame(width: 3, height: lane.height * 0.42)
            }
            .padding(.horizontal, 4)
            .opacity(selected && length > 30 ? 1 : 0)
            .allowsHitTesting(false)
            HStack(spacing: 0) {
                edgeHandle(block, edge: .leading, lane: lane, width: width, perSecond: perSecond)
                    .frame(width: edgeWidth)
                Color.clear
                    .contentShape(Rectangle())
                    .pointer(lifted ? .grabbing : .grab)
                edgeHandle(block, edge: .trailing, lane: lane, width: width, perSecond: perSecond)
                    .frame(width: edgeWidth)
            }
        }
        .frame(width: max(6, length - 2 + pull.dw), height: lane.height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                .onChanged { value in
                    if grab?.target != block.selection || grab?.mode != .move {
                        grab = TimelineGrab(target: block.selection, mode: .move, origin: block.range.start)
                        model.selection = block.selection
                    }
                    guard let origin = grab?.origin, abs(value.translation.width) >= 2 else { return }
                    let raw = origin + Double(value.translation.width / width) * model.duration
                    lane.move(block.id, raw)
                    let actual = lane.range(block.id)?.start ?? raw
                    grab?.excess = CGFloat(raw - actual) * perSecond
                }
                .onEnded { value in
                    release()
                    if abs(value.translation.width) < 2 {
                        model.seek(toSource: block.range.start)
                    }
                }
        )
        .scaleEffect(x: 1, y: lifted && !reduceMotion ? 1.08 : 1)
        .shadow(color: Theme.shadow.opacity(lifted ? 1 : 0), radius: 6, y: 3)
        .offset(x: start + 1 + pull.dx)
        .zIndex(lifted ? 1 : 0)
        .animation(grab == nil ? settle : nil, value: block.range)
        .animation(elastic, value: lifted)
        .animation(settle, value: selected)
        .transition(pop)
        .help(lane.help)
    }

    private func blockLabel(_ block: TimelineBlock, length: CGFloat, tall: Bool) -> some View {
        let factor = HStack(spacing: 3) {
            Image(systemName: block.symbol)
                .font(.system(size: 9, weight: .semibold))
            Text(block.label)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .fixedSize()
        }
        return ViewThatFits(in: .horizontal) {
            VStack(spacing: 1) {
                if tall, let caption = block.caption {
                    Text(caption)
                        .font(.system(size: 9, weight: .medium))
                        .opacity(0.72)
                        .lineLimit(1)
                        .fixedSize()
                }
                HStack(spacing: 3) {
                    factor
                    if let detail = block.detail {
                        Text("· \(detail)")
                            .font(.system(size: 10, weight: .medium))
                            .opacity(0.8)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
            factor
            Text(block.label)
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .fixedSize()
            Color.clear.frame(width: 0, height: 0)
        }
        .padding(.horizontal, 6)
        .frame(width: max(0, length - 2))
        .foregroundStyle(Theme.blockText)
        .shadow(color: Theme.blockShadow.opacity(0.6), radius: 1, y: 0.5)
        .allowsHitTesting(false)
    }

    private func edgeHandle(_ block: TimelineBlock, edge: ZoomEdge, lane: TimelineLane, width: CGFloat, perSecond: CGFloat) -> some View {
        let mode: TimelineGrab.Mode = edge == .leading ? .leading : .trailing
        return Color.clear
            .contentShape(Rectangle())
            .pointer(.resize)
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        if grab?.target != block.selection || grab?.mode != mode {
                            grab = TimelineGrab(target: block.selection, mode: mode, origin: block.range.start)
                            model.selection = block.selection
                        }
                        let raw = rawTime(value.location.x, width)
                        lane.resize(block.id, edge, raw)
                        guard let actual = lane.range(block.id) else { return }
                        grab?.excess = CGFloat(raw - (edge == .leading ? actual.start : actual.end)) * perSecond
                    }
                    .onEnded { _ in release() }
            )
    }
}

final class TimelineScrollView: NSView {
    var onScroll: ((CGFloat) -> Bool)?
    var onMagnify: ((CGFloat, CGFloat) -> Void)?
    private var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        detach()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return handled ? nil : event
        }
    }

    func detach() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, window.attachedSheet == nil else { return false }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return false }
        if event.type == .magnify {
            onMagnify?(event.magnification, point.x)
            return true
        }
        let horizontal = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY)
        let delta = horizontal ? event.scrollingDeltaX : event.scrollingDeltaY
        guard delta != 0 else { return false }
        return onScroll?(event.hasPreciseScrollingDeltas ? delta : delta * 8) ?? false
    }
}

struct TimelineScrollMonitor: NSViewRepresentable {
    let onScroll: (CGFloat) -> Bool
    let onMagnify: (CGFloat, CGFloat) -> Void

    func makeNSView(context: Context) -> TimelineScrollView {
        let view = TimelineScrollView()
        view.onScroll = onScroll
        view.onMagnify = onMagnify
        return view
    }

    func updateNSView(_ nsView: TimelineScrollView, context: Context) {
        nsView.onScroll = onScroll
        nsView.onMagnify = onMagnify
    }

    static func dismantleNSView(_ nsView: TimelineScrollView, coordinator: ()) {
        nsView.detach()
    }
}

struct ThumbnailStrip: View {
    let images: [CGImage]

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(images.indices, id: \.self) { index in
                    Image(decorative: images[index], scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width / CGFloat(images.count), height: proxy.size.height)
                        .clipped()
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct TimelinePlayhead: View {
    @ObservedObject var clock: PlaybackClock
    let duration: Double
    let width: CGFloat
    let height: CGFloat
    var isDragging = false

    var body: some View {
        let position = duration > 0 ? CGFloat(min(max(clock.time / duration, 0), 1)) * width : 0
        ZStack(alignment: .top) {
            Capsule()
                .fill(Theme.emphasis)
                .frame(width: 1.5, height: height - 6)
                .offset(y: 6)
            Circle()
                .fill(Theme.emphasis)
                .frame(width: 9, height: 9)
                .scaleEffect(isDragging ? 1.4 : 1)
                .animation(Theme.settle, value: isDragging)
                .offset(y: 2)
        }
        .frame(width: 10)
        .offset(x: position - 5)
        .allowsHitTesting(false)
    }
}

struct TimelineClockLabel: View {
    @ObservedObject var model: RecordingEditorModel
    @ObservedObject var clock: PlaybackClock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let label = Format.duration(model.timeMap.output(at: clock.time))
        Text(label)
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(Theme.primaryText)
            .lineLimit(1)
            .contentTransition(.numericText())
            .animation(reduceMotion ? nil : Theme.settle, value: label)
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

struct RulerTicks: Shape {
    let step: Double
    let duration: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard duration > 0, step > 0 else { return path }
        let minor = step / 5
        let count = min(Int(duration / minor), 6000)
        guard count > 0 else { return path }
        for index in 0...count {
            let x = (rect.minX + CGFloat(Double(index) * minor / duration) * rect.width).rounded() + 0.5
            path.move(to: CGPoint(x: x, y: rect.maxY - (index.isMultiple(of: 5) ? 7 : 3)))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        return path
    }
}

struct LaneReveal: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: (1 - progress) * 4)
            .offset(y: (1 - progress) * 6)
    }
}

extension View {
    @ViewBuilder
    func symbolSwap() -> some View {
        if #available(macOS 14.0, *) {
            contentTransition(.symbolEffect(.replace))
        } else {
            self
        }
    }
}

struct TimelineAddRow: View {
    let symbol: String
    let title: String
    let index: Int
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    @State private var isShown = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .fixedSize()
                Spacer(minLength: 12)
            }
            .foregroundStyle(Theme.primaryText)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Theme.control.opacity(isHovered && isEnabled ? 1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(ClickableButtonStyle())
        .opacity(isShown ? (isEnabled ? 1 : 0.4) : 0)
        .offset(y: isShown || reduceMotion ? 0 : 5)
        .onHover { isHovered = $0 }
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : Theme.spring.delay(Double(index) * 0.03)) { isShown = true }
        }
    }
}

struct TimelineAddButton: View {
    @ObservedObject var model: RecordingEditorModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOpen = false
    @State private var isHovered = false

    private struct Item: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let isEnabled: Bool
        let action: () -> Void
    }

    private var playhead: Double { min(max(0, model.clock.time), model.duration) }

    private var items: [Item] {
        [
            Item(id: "zoom", symbol: "plus.magnifyingglass", title: L10n.tr("video.add.zoom"), isEnabled: true) { model.addZoom(at: playhead) },
            Item(id: "speed", symbol: "forward", title: L10n.tr("video.add.speed"), isEnabled: true) { model.addSpeed(at: playhead) },
            Item(id: "voice", symbol: "mic", title: L10n.tr("video.add.voice"), isEnabled: !model.isRecordingVoiceover && model.voiceStart == nil) {
                model.pause()
                model.showsVoiceover = true
            },
            Item(id: "layout", symbol: "rectangle.3.group", title: L10n.tr("video.add.layout"), isEnabled: model.hasWebcam) { model.addLayout(at: playhead) },
            Item(id: "mask", symbol: "eye.slash", title: L10n.tr("video.add.mask"), isEnabled: true) { model.addMask(at: playhead) }
        ]
    }

    var body: some View {
        Button {
            isOpen = true
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.blockText)
                .rotationEffect(.degrees(isOpen ? 45 : 0))
                .animation(reduceMotion ? nil : Theme.elastic, value: isOpen)
                .frame(width: 28, height: 28)
                .background(GlassMaterial(color: Theme.violet, radius: Radius.md, intensity: isHovered ? 1.2 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .onHover { isHovered = $0 }
        .help(L10n.tr("video.add.help"))
        .accessibilityLabel(L10n.tr("video.add.help"))
        .popover(isPresented: $isOpen, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    TimelineAddRow(symbol: item.symbol, title: item.title, index: index) {
                        isOpen = false
                        item.action()
                    }
                    .disabled(!item.isEnabled)
                }
            }
            .padding(6)
            .frame(minWidth: 190)
            .localizedRoot()
        }
    }
}
