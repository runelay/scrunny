import AppKit
import SwiftUI

enum InspectorTab: String, CaseIterable, Identifiable {
    case background, frame, zoom, speed, cursor, camera, keystrokes

    nonisolated(unsafe) static var last = InspectorTab.background
    #if DEMO
    static let demoSelect = Notification.Name("ScrunnyDemoInspectorTab")
    #endif

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .background: return "paintpalette"
        case .frame: return "aspectratio"
        case .zoom: return "plus.magnifyingglass"
        case .speed: return "hare"
        case .cursor: return "cursorarrow"
        case .camera: return "video"
        case .keystrokes: return "keyboard"
        }
    }

    var title: String {
        switch self {
        case .background: return L10n.tr("video.section.background")
        case .frame: return L10n.tr("video.section.frame")
        case .zoom: return L10n.tr("video.section.zoom")
        case .speed: return L10n.tr("video.section.speed")
        case .cursor: return L10n.tr("video.section.cursor")
        case .camera: return L10n.tr("video.section.webcam")
        case .keystrokes: return L10n.tr("video.section.keystrokes")
        }
    }
}

enum InspectorMetrics {
    static let labelWidth: CGFloat = 72
    static let valueWidth: CGFloat = 40
    static let rowHeight: CGFloat = 24
    static let rowSpring = Animation.spring(response: 0.2, dampingFraction: 0.9)
}

struct RecordingInspector: View {
    @ObservedObject var model: RecordingEditorModel
    @ObservedObject var library: Library
    @State private var selected = InspectorTab.last
    @Namespace private var namespace

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            tabBar
                .padding(.horizontal, 12)
                .padding(.top, 4)
            Text(current.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 8)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    pane
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(current)
            .transition(.opacity)
        }
        #if DEMO
        .onReceive(NotificationCenter.default.publisher(for: InspectorTab.demoSelect)) { note in
            guard let tab = note.object as? InspectorTab else { return }
            withAnimation(Theme.spring) { selected = tab }
        }
        #endif
    }

    private var tabs: [InspectorTab] {
        InspectorTab.allCases.filter { tab in
            switch tab {
            case .camera: return model.hasWebcam
            case .keystrokes: return model.hasKeystrokes
            default: return true
            }
        }
    }

    private var current: InspectorTab {
        tabs.contains(selected) ? selected : .background
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                let isSelected = tab == current
                Button {
                    InspectorTab.last = tab
                    withAnimation(Theme.spring) { selected = tab }
                } label: {
                    Image(systemName: tab.symbol)
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isSelected ? Theme.primaryText : Theme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                    .fill(Theme.segment)
                                    .shadow(color: Color.black.opacity(0.18), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "tab", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(ClickableButtonStyle())
                .help(tab.title)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.control))
        .inspectFrame("recording.tabs")
    }

    @ViewBuilder
    private var pane: some View {
        switch current {
        case .background: background
        case .frame: frame
        case .zoom: zoom
        case .speed: speed
        case .cursor: cursor
        case .camera: webcam
        case .keystrokes: keystrokes
        }
    }

    private var project: Binding<RecordingProject> {
        $model.project
    }

    private var background: some View {
        InspectorCard {
            BackgroundPicker(library: library, selectedID: model.project.frame.background.id, columns: 5) { style in
                model.project.frame.background = style
            }
            .inspectFrame("recording.background")
        }
    }

    private var frame: some View {
        Group {
            InspectorCard(title: L10n.tr("video.aspect")) {
                SegmentedPicker(values: VideoAspect.allCases, selected: model.project.aspect, title: \.title, fontSize: 11) { model.project.aspect = $0 }
            }
            InspectorCard(title: L10n.tr("video.inspector.style")) {
                Group {
                    InspectorSlider(
                        title: L10n.tr("background.frame.padding"),
                        value: project.frame.padding,
                        range: 0...160,
                        label: { "\(Int($0.rounded()))" }
                    )
                    .inspectFrame("recording.frame.padding")
                    InspectorSlider(
                        title: L10n.tr("background.frame.corners"),
                        value: project.frame.cornerRadius,
                        range: 0...40,
                        label: { "\(Int($0.rounded()))" }
                    )
                    InspectorSlider(
                        title: L10n.tr("video.shadow"),
                        value: project.shadow,
                        range: RecordingProject.shadowRange,
                        label: { "\(Int(($0 * 100).rounded()))%" }
                    )
                }
                .disabled(model.project.frame.background.isNone)
                .opacity(model.project.frame.background.isNone ? 0.4 : 1)
            }
        }
    }

    private var zoom: some View {
        Group {
            InspectorCard {
                InspectorToggle(
                    title: L10n.tr("video.zoom.auto"),
                    detail: model.hasCursor ? L10n.tr("video.zoom.auto.detail") : L10n.tr("video.zoom.no_events"),
                    isOn: Binding(get: { model.project.autoZoom }, set: { model.setAutoZoom($0) })
                )
            }
            InspectorCard {
                InspectorToggle(title: L10n.tr("video.motion_blur"), isOn: project.motionBlur.enabled)
                if model.project.motionBlur.enabled {
                    InspectorSlider(
                        title: L10n.tr("video.motion_blur.amount"),
                        value: project.motionBlur.amount,
                        range: MotionBlurSettings.amountRange,
                        label: { "\(Int(($0 * 100).rounded()))%" }
                    )
                    .transition(.opacity)
                }
            }
            .animation(InspectorMetrics.rowSpring, value: model.project.motionBlur.enabled)
            InspectorCard(title: L10n.tr("video.zoom.selected")) {
                if let segment = model.selectedZoom {
                    InspectorSlider(
                        title: L10n.tr("video.zoom.level"),
                        value: Binding(get: { segment.scale }, set: { model.setZoomScale(segment.id, scale: $0) }),
                        range: ZoomSegment.scaleRange,
                        label: { String(format: "%.1f×", $0) }
                    )
                    .transition(.opacity)
                    HStack(spacing: 8) {
                        Text(L10n.tr("video.zoom.range", Format.duration(segment.start), Format.duration(segment.end)))
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(Theme.secondaryText)
                        Spacer(minLength: 8)
                        Button(L10n.tr("video.zoom.remove")) { model.deleteZoom(segment.id) }
                            .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
                    }
                    .transition(.opacity)
                } else {
                    Text(L10n.tr("video.zoom.hint"))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.dimText)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                    Button(L10n.tr("video.zoom.add")) { model.addZoom() }
                        .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
                        .transition(.opacity)
                }
            }
            .animation(InspectorMetrics.rowSpring, value: model.selectedZoom?.id)
        }
    }

    private var speed: some View {
        Group {
            InspectorCard {
                InspectorToggle(
                    title: L10n.tr("video.speed.auto"),
                    detail: model.hasTypingData ? L10n.tr("video.speed.auto.detail") : model.typingNotice,
                    isOn: Binding(get: { model.project.speed.autoTyping }, set: { model.setAutoTyping($0) })
                )
                if model.project.speed.autoTyping {
                    InspectorSlider(
                        title: L10n.tr("video.speed.typing_rate"),
                        value: Binding(get: { model.project.speed.typingRate }, set: { model.setTypingRate($0) }),
                        range: SpeedSettings.typingRange,
                        label: { SpeedSegment.label($0) }
                    )
                    .disabled(!model.hasTypingData)
                    .opacity(model.hasTypingData ? 1 : 0.4)
                    .transition(.opacity)
                }
            }
            .animation(InspectorMetrics.rowSpring, value: model.project.speed.autoTyping)
            InspectorCard(title: L10n.tr("video.speed.selected")) {
                if let segment = model.selectedSpeed {
                    InspectorSlider(
                        title: L10n.tr("video.speed.rate"),
                        value: Binding(get: { segment.rate }, set: { model.setSpeedRate(segment.id, rate: $0) }),
                        range: SpeedSegment.rateRange,
                        label: { SpeedSegment.label($0) }
                    )
                    .transition(.opacity)
                    HStack(spacing: 8) {
                        Text(L10n.tr("video.zoom.range", Format.duration(segment.start), Format.duration(segment.end)))
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(Theme.secondaryText)
                        Spacer(minLength: 8)
                        Button(L10n.tr("video.speed.remove")) { model.deleteSpeed(segment.id) }
                            .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
                    }
                    .transition(.opacity)
                } else {
                    Text(L10n.tr("video.speed.hint"))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.dimText)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                    Button(L10n.tr("video.speed.add")) { model.addSpeed() }
                        .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
                        .transition(.opacity)
                }
            }
            .animation(InspectorMetrics.rowSpring, value: model.selectedSpeed?.id)
        }
    }

    private var cursor: some View {
        Group {
            InspectorCard {
                InspectorToggle(
                    title: L10n.tr("video.cursor.show"),
                    detail: model.hasCursor ? nil : L10n.tr("video.cursor.no_events"),
                    isOn: project.cursor.visible
                )
            }
            Group {
                InspectorCard {
                    InspectorSlider(
                        title: L10n.tr("video.cursor.size"),
                        value: project.cursor.size,
                        range: CursorSettings.sizeRange,
                        label: { String(format: "%.1f×", $0) }
                    )
                    InspectorToggle(title: L10n.tr("video.cursor.smooth"), isOn: project.cursor.smooth)
                        .inspectFrame("recording.cursor.smooth")
                    InspectorToggle(title: L10n.tr("video.cursor.click"), isOn: project.cursor.clickEffect)
                }
                InspectorCard {
                    InspectorToggle(title: L10n.tr("video.cursor.idle"), isOn: project.cursor.hidesWhenIdle)
                    if model.project.cursor.hidesWhenIdle {
                        InspectorSlider(
                            title: L10n.tr("video.cursor.idle_after"),
                            value: project.cursor.idleDelay,
                            range: CursorSettings.idleRange,
                            label: { L10n.tr("video.seconds", String(format: "%.1f", $0)) }
                        )
                        .transition(.opacity)
                    }
                }
                .animation(InspectorMetrics.rowSpring, value: model.project.cursor.hidesWhenIdle)
            }
            .disabled(!model.hasCursor || !model.project.cursor.visible)
            .opacity(model.hasCursor && model.project.cursor.visible ? 1 : 0.4)
        }
    }

    private var webcam: some View {
        Group {
            InspectorCard {
                InspectorToggle(title: L10n.tr("video.webcam.show"), isOn: project.webcam.visible)
            }
            Group {
                InspectorCard {
                    VStack(alignment: .leading, spacing: 4) {
                        InspectorLabel(text: L10n.tr("video.webcam.shape"))
                        SegmentedPicker(values: WebcamShape.allCases, selected: model.project.webcam.shape, title: \.title, fontSize: 11) { model.project.webcam.shape = $0 }
                            .inspectFrame("recording.webcam.shape")
                    }
                    InspectorRow(title: L10n.tr("video.webcam.size")) {
                        SegmentedPicker(values: WebcamSize.allCases, selected: model.project.webcam.size, title: \.title, fontSize: 11) { model.project.webcam.size = $0 }
                            .inspectFrame("recording.webcam.size")
                    }
                    InspectorRow(title: L10n.tr("video.webcam.position"), alignment: .top) {
                        CornerPicker(selected: model.project.webcam.corner) { model.project.webcam.corner = $0 }
                    }
                }
                InspectorCard {
                    InspectorToggle(title: L10n.tr("video.webcam.mirror"), isOn: project.webcam.mirrored)
                    InspectorToggle(title: L10n.tr("video.webcam.shrink"), isOn: project.webcam.shrinksOnZoom)
                }
            }
            .disabled(!model.project.webcam.visible)
            .opacity(model.project.webcam.visible ? 1 : 0.4)
        }
    }

    private var keystrokes: some View {
        InspectorCard {
            InspectorToggle(title: L10n.tr("video.keystrokes.show"), detail: L10n.tr("video.keystrokes.detail"), isOn: project.showsKeystrokes)
        }
    }
}

struct InspectorCard<Content: View>: View {
    var title: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(Theme.dimText)
                    .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.fill))
        }
    }
}

struct InspectorRow<Control: View>: View {
    let title: String
    var alignment: VerticalAlignment = .center
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(alignment: alignment, spacing: 8) {
            InspectorLabel(text: title)
            control()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: InspectorMetrics.rowHeight)
    }
}

struct InspectorLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.primaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(width: InspectorMetrics.labelWidth, height: InspectorMetrics.rowHeight, alignment: .leading)
    }
}

struct InspectorToggle: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.primaryText)
                    .frame(minHeight: InspectorMetrics.rowHeight)
                if let detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.dimText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(.accentColor)
                .frame(height: InspectorMetrics.rowHeight)
                .clickableCursor()
        }
    }
}

struct InspectorSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let label: (Double) -> String

    var body: some View {
        HStack(spacing: 8) {
            InspectorLabel(text: title)
            Slider(value: $value, in: range)
                .controlSize(.small)
                .tint(.accentColor)
                .clickableCursor()
            Text(label(value))
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .frame(width: InspectorMetrics.valueWidth, alignment: .trailing)
        }
        .frame(minHeight: InspectorMetrics.rowHeight)
    }
}

struct SegmentedPicker<Value: Hashable>: View {
    let values: [Value]
    let selected: Value
    let title: (Value) -> String
    var fontSize: CGFloat = 12
    let pick: (Value) -> Void
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(values, id: \.self) { value in
                let isSelected = value == selected
                Button {
                    withAnimation(Theme.spring) { pick(value) }
                } label: {
                    Text(title(value))
                        .font(.system(size: fontSize, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Theme.primaryText : Theme.secondaryText)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                    .fill(Theme.segment)
                                    .shadow(color: Color.black.opacity(0.18), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "segment", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(ClickableButtonStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
    }
}

struct CornerPicker: View {
    let selected: WebcamCorner
    let pick: (WebcamCorner) -> Void

    var body: some View {
        Grid(horizontalSpacing: 2, verticalSpacing: 2) {
            GridRow {
                cell(.topLeft)
                cell(.topRight)
            }
            GridRow {
                cell(.bottomLeft)
                cell(.bottomRight)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
    }

    private func cell(_ corner: WebcamCorner) -> some View {
        let isSelected = corner == selected
        return Button {
            withAnimation(Theme.spring) { pick(corner) }
        } label: {
            ZStack(alignment: alignment(corner)) {
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .fill(isSelected ? Theme.segment : Color.clear)
                    .shadow(color: Color.black.opacity(isSelected ? 0.18 : 0), radius: 2, y: 1)
                RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                    .fill(isSelected ? Theme.primaryText : Theme.dimText)
                    .frame(width: 10, height: 7)
                    .padding(5)
            }
            .frame(width: 44, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(ClickableButtonStyle())
        .help(corner.title)
        .accessibilityLabel(corner.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func alignment(_ corner: WebcamCorner) -> Alignment {
        switch corner {
        case .topLeft: return .topLeading
        case .topRight: return .topTrailing
        case .bottomLeft: return .bottomLeading
        case .bottomRight: return .bottomTrailing
        }
    }
}
