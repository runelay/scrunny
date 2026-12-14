import AppKit
import SwiftUI

struct LookPreset: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var frame: FrameSettings
    var shadow: Double
    var cursor: CursorSettings
    var motionBlur: MotionBlurSettings
    var grade: ColorGrade
    var wallpaper: RecordingWallpaper?
    var zoomStyle: ZoomStyle?
    var loupeSize: Double?
}

@MainActor
final class LookPresetStore: ObservableObject {
    static let shared = LookPresetStore()

    @Published private(set) var presets: [LookPreset] = []

    private let file: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        file = base.appendingPathComponent("Scrunny/Presets/looks.json")
        if let data = try? Data(contentsOf: file), let stored = try? JSONDecoder().decode([Lenient<LookPreset>].self, from: data) {
            presets = stored.compactMap(\.value)
        }
    }

    func add(_ preset: LookPreset) {
        presets.append(preset)
        persist()
    }

    func remove(_ preset: LookPreset) {
        presets.removeAll { $0.id == preset.id }
        persist()
    }

    private func persist() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(presets) {
            try? data.write(to: file, options: .atomic)
        }
    }
}

extension RecordingEditorModel {
    func lookPreset(named name: String) -> LookPreset {
        let zoom = selectedZoom ?? segments.first
        return LookPreset(
            name: name,
            frame: project.frame,
            shadow: project.shadow,
            cursor: project.cursor,
            motionBlur: project.motionBlur,
            grade: project.webcam.grade,
            wallpaper: project.wallpaper?.file == nil ? project.wallpaper : nil,
            zoomStyle: zoom?.style,
            loupeSize: zoom?.loupeSize
        )
    }

    func apply(_ preset: LookPreset) {
        var next = project
        next.frame = preset.frame
        next.shadow = preset.shadow
        next.cursor = preset.cursor
        next.motionBlur = preset.motionBlur
        next.wallpaper = preset.wallpaper
        var grade = preset.grade
        if let name = grade.lutFile {
            let target = captureURL.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: target.path) {
                let stored = GradePresetStore.shared.presets.first { $0.id == grade.presetID }
                if let stored, let source = GradePresetStore.shared.lutURL(stored) {
                    try? FileManager.default.copyItem(at: source, to: target)
                }
            }
            if !FileManager.default.fileExists(atPath: target.path) {
                grade.lutFile = nil
            }
        }
        next.webcam.grade = grade
        if let style = preset.zoomStyle, let segments = next.zoomSegments {
            next.zoomSegments = segments.map { segment in
                var segment = segment
                segment.style = style
                if let size = preset.loupeSize {
                    segment.loupeSize = size
                }
                return segment
            }
        }
        project = next
    }
}

struct LookPresetButton: View {
    @ObservedObject var model: RecordingEditorModel
    @ObservedObject private var store = LookPresetStore.shared
    @State private var isOpen = false
    @State private var name = ""

    var body: some View {
        Button {
            isOpen = true
        } label: {
            Label(L10n.tr("video.presets"), systemImage: "slider.horizontal.3")
        }
        .buttonStyle(PillButtonStyle(height: 30, fontSize: 12))
        .help(L10n.tr("video.presets.help"))
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.tr("video.presets"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                if store.presets.isEmpty {
                    Text(L10n.tr("video.presets.empty"))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.dimText)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 2) {
                            ForEach(store.presets) { preset in
                                HStack(spacing: 6) {
                                    Button {
                                        model.apply(preset)
                                        isOpen = false
                                    } label: {
                                        Text(preset.name)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(Theme.primaryText)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 8)
                                            .frame(height: 28)
                                            .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Theme.control))
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(ClickableButtonStyle())
                                    Button {
                                        store.remove(preset)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(GhostIconButtonStyle(iconSize: 11))
                                    .accessibilityLabel(L10n.tr("video.presets.delete"))
                                    .help(L10n.tr("video.presets.delete"))
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 200)
                }
                HStack(spacing: 6) {
                    TextField(L10n.tr("video.presets.name"), text: $name)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Theme.control))
                        .onSubmit(save)
                    Button(L10n.tr("video.presets.save"), action: save)
                        .buttonStyle(PillButtonStyle(prominent: true, height: 28, fontSize: 12))
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(12)
            .frame(width: 280)
            .localizedRoot()
        }
    }

    private func save() {
        let trimmed = String(name.trimmingCharacters(in: .whitespaces).prefix(60))
        guard !trimmed.isEmpty else { return }
        store.add(model.lookPreset(named: trimmed))
        name = ""
    }
}
