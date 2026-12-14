import CoreImage
import Foundation
import SwiftUI

protocol StageItem: Identifiable where ID == UUID {
    var id: UUID { get }
    var start: Double { get set }
    var end: Double { get set }
}

extension StageItem {
    static var minimumDuration: Double { 0.4 }
    static var fade: Double { 0.35 }

    var range: TimeRange { TimeRange(start: start, end: end) }

    func amount(at time: Double) -> Double {
        guard time >= start, time <= end else { return 0 }
        let edge = min(Self.fade, (end - start) / 2)
        guard edge > 0 else { return 1 }
        let value = min(1, max(0, min(time - start, end - time) / edge))
        return value * value * (3 - 2 * value)
    }
}

enum LayoutMode: String, Codable, CaseIterable, Identifiable {
    case screenOnly, cameraFull

    var id: String { rawValue }
    var title: String { L10n.tr("video.layout.\(rawValue)") }
    var symbol: String { self == .screenOnly ? "rectangle" : "person.crop.rectangle" }
}

struct LayoutBlock: Codable, Equatable, StageItem {
    var id = UUID()
    var start: Double
    var end: Double
    var mode = LayoutMode.cameraFull

    init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        start = try container.decode(Double.self, forKey: .start)
        end = try container.decode(Double.self, forKey: .end)
        mode = (try? container.decode(LayoutMode.self, forKey: .mode)) ?? .cameraFull
        guard start.isFinite, end.isFinite, start >= 0, end > start else {
            throw DecodingError.dataCorruptedError(forKey: .start, in: container, debugDescription: "bad range")
        }
    }
}

enum MaskStyle: String, Codable, CaseIterable, Identifiable {
    case blur, cover

    var id: String { rawValue }
    var title: String { L10n.tr("video.mask.\(rawValue)") }
}

struct MaskBlock: Codable, Equatable, StageItem {
    var id = UUID()
    var start: Double
    var end: Double
    var rect = CropRect(x: 0.35, y: 0.4, width: 0.3, height: 0.2)
    var style = MaskStyle.blur

    init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        start = try container.decode(Double.self, forKey: .start)
        end = try container.decode(Double.self, forKey: .end)
        rect = try container.decode(CropRect.self, forKey: .rect)
        style = (try? container.decode(MaskStyle.self, forKey: .style)) ?? .blur
        guard start.isFinite, end.isFinite, start >= 0, end > start else {
            throw DecodingError.dataCorruptedError(forKey: .start, in: container, debugDescription: "bad range")
        }
    }
}

enum StageRenderer {
    static func masked(_ screen: CIImage, masks: [MaskBlock], time: Double) -> CIImage {
        let extent = screen.extent
        var result = screen
        for mask in masks where time >= mask.start && time <= mask.end {
            let area = mask.rect.rect(in: extent)
            let cover: CIImage
            switch mask.style {
            case .blur:
                let radius = max(14, Double(max(extent.width, extent.height)) * 0.022)
                cover = screen.clampedToExtent()
                    .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: radius, kCIInputCenterKey: CIVector(x: area.midX, y: area.midY)])
                    .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
                    .cropped(to: area)
            case .cover:
                cover = CIImage(color: CIColor(red: 0.08, green: 0.08, blue: 0.09)).cropped(to: area)
            }
            result = cover.composited(over: result)
        }
        return result.cropped(to: extent)
    }
}

extension RecordingEditorModel {
    private func bounds<Item: StageItem>(_ list: [Item], excluding id: UUID?) -> (Double) -> (lower: Double, upper: Double) {
        let trim = project.trimRange(duration: duration)
        let others = list.filter { $0.id != id }.sorted { $0.start < $1.start }
        return { time in
            var lower = trim.start
            var upper = trim.end
            for item in others {
                if item.end <= time + 0.0001 {
                    lower = max(lower, item.end)
                } else if item.start >= time - 0.0001 {
                    upper = min(upper, item.start)
                    break
                }
            }
            return (lower, upper)
        }
    }

    private func slot<Item: StageItem>(in list: [Item], at time: Double) -> TimeRange? {
        guard !list.contains(where: { $0.range.contains(time) }) else { return nil }
        let room = bounds(list, excluding: nil)(time)
        let length = min(3, room.upper - room.lower)
        guard length >= Item.minimumDuration, time >= room.lower, time <= room.upper else { return nil }
        let start = min(max(room.lower, time - 0.2), room.upper - length)
        return TimeRange(start: start, end: start + length)
    }

    private func moved<Item: StageItem>(_ list: [Item], _ id: UUID, start: Double) -> [Item] {
        var list = list
        guard let index = list.firstIndex(where: { $0.id == id }) else { return list }
        let length = list[index].end - list[index].start
        let room = bounds(list, excluding: id)(list[index].start + length / 2)
        let clamped = min(max(room.lower, start), max(room.lower, room.upper - length))
        list[index].start = clamped
        list[index].end = clamped + length
        return list
    }

    private func resized<Item: StageItem>(_ list: [Item], _ id: UUID, edge: ZoomEdge, to time: Double) -> [Item] {
        var list = list
        guard let index = list.firstIndex(where: { $0.id == id }) else { return list }
        let room = bounds(list, excluding: id)((list[index].start + list[index].end) / 2)
        switch edge {
        case .leading:
            list[index].start = min(max(room.lower, time), list[index].end - Item.minimumDuration)
        case .trailing:
            list[index].end = max(min(room.upper, time), list[index].start + Item.minimumDuration)
        }
        return list
    }

    func addLayout(at time: Double) {
        guard hasWebcam else { return }
        if let inside = project.layouts.first(where: { $0.range.contains(time) }) {
            selection = .layout(inside.id)
            return
        }
        guard let range = slot(in: project.layouts, at: time) else { return }
        let block = LayoutBlock(start: range.start, end: range.end)
        project.layouts = (project.layouts + [block]).sorted { $0.start < $1.start }
        selection = .layout(block.id)
    }

    func moveLayout(_ id: UUID, start: Double) { project.layouts = moved(project.layouts, id, start: start) }
    func resizeLayout(_ id: UUID, edge: ZoomEdge, to time: Double) { project.layouts = resized(project.layouts, id, edge: edge, to: time) }

    func deleteLayout(_ id: UUID) {
        project.layouts.removeAll { $0.id == id }
        if selection == .layout(id) { selection = nil }
    }

    func setLayoutMode(_ id: UUID, _ mode: LayoutMode) {
        guard let index = project.layouts.firstIndex(where: { $0.id == id }) else { return }
        project.layouts[index].mode = mode
    }

    func addMask(at time: Double) {
        if let inside = project.masks.first(where: { $0.range.contains(time) }) {
            selection = .mask(inside.id)
            return
        }
        guard let range = slot(in: project.masks, at: time) else { return }
        let block = MaskBlock(start: range.start, end: range.end)
        project.masks = (project.masks + [block]).sorted { $0.start < $1.start }
        selection = .mask(block.id)
    }

    func moveMask(_ id: UUID, start: Double) { project.masks = moved(project.masks, id, start: start) }
    func resizeMask(_ id: UUID, edge: ZoomEdge, to time: Double) { project.masks = resized(project.masks, id, edge: edge, to: time) }

    func deleteMask(_ id: UUID) {
        project.masks.removeAll { $0.id == id }
        if selection == .mask(id) { selection = nil }
    }

    func updateMask(_ id: UUID, _ change: (inout MaskBlock) -> Void) {
        guard let index = project.masks.firstIndex(where: { $0.id == id }) else { return }
        change(&project.masks[index])
    }
}

struct StageSelectionActions: View {
    @ObservedObject var model: RecordingEditorModel
    @State private var editsArea = false

    var body: some View {
        switch model.selection {
        case .layout(let id):
            if let block = model.project.layouts.first(where: { $0.id == id }) {
                SegmentedPicker(values: LayoutMode.allCases, selected: block.mode, title: \.title, fontSize: 11) { model.setLayoutMode(id, $0) }
                    .frame(width: 190)
                Button(L10n.tr("video.layout.remove")) { model.deleteLayout(id) }
                    .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
            }
        case .mask(let id):
            if let block = model.project.masks.first(where: { $0.id == id }) {
                SegmentedPicker(values: MaskStyle.allCases, selected: block.style, title: \.title, fontSize: 11) { style in
                    model.updateMask(id) { $0.style = style }
                }
                .frame(width: 130)
                Button {
                    editsArea = true
                } label: {
                    Label(L10n.tr("video.mask.area"), systemImage: "rectangle.dashed")
                }
                .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
                .sheet(isPresented: $editsArea) {
                    CropSheet(
                        title: L10n.tr("video.mask.area"),
                        source: LibraryDisk.video(in: model.captureURL),
                        isMirrored: false,
                        initial: block.rect,
                        time: (block.start + block.end) / 2
                    ) { rect in
                        model.updateMask(id) { $0.rect = rect ?? .full }
                    }
                    .localizedRoot()
                }
                Button(L10n.tr("video.mask.remove")) { model.deleteMask(id) }
                    .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
            }
        default:
            EmptyView()
        }
    }
}
