import AVFoundation
import AppKit
import CoreImage
import SwiftUI
import UniformTypeIdentifiers

struct ColorGrade: Codable, Equatable {
    static let range: ClosedRange<Double> = -1...1
    static let sharpenRange: ClosedRange<Double> = 0...1

    var warmth = 0.0
    var contrast = 0.0
    var intensity = 0.0
    var sharpen = 0.0
    var pop = 0.0
    var lutFile: String?
    var presetID: UUID?
    var presetName: String?

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        warmth = Placement.finite(try? container.decode(Double.self, forKey: .warmth), Self.range, 0)
        contrast = Placement.finite(try? container.decode(Double.self, forKey: .contrast), Self.range, 0)
        intensity = Placement.finite(try? container.decode(Double.self, forKey: .intensity), Self.range, 0)
        sharpen = Placement.finite(try? container.decode(Double.self, forKey: .sharpen), Self.sharpenRange, 0)
        pop = Placement.finite(try? container.decode(Double.self, forKey: .pop), Self.sharpenRange, 0)
        if let name = try? container.decode(String.self, forKey: .lutFile), ColorLUT.isSafeName(name) {
            lutFile = name
        }
        presetID = try? container.decode(UUID.self, forKey: .presetID)
        presetName = try? container.decode(String.self, forKey: .presetName)
    }

    var isNeutral: Bool {
        abs(warmth) < 0.001 && abs(contrast) < 0.001 && abs(intensity) < 0.001 && sharpen < 0.001 && pop < 0.001 && lutFile == nil
    }
}

enum ColorLUTError: LocalizedError {
    case tooLarge, unreadable, unsupported, badSize, badEntry(Int), wrongCount(Int, Int)

    var errorDescription: String? {
        switch self {
        case .tooLarge: return L10n.tr("video.grade.lut.error.large")
        case .unreadable: return L10n.tr("video.grade.lut.error.unreadable")
        case .unsupported: return L10n.tr("video.grade.lut.error.unsupported")
        case .badSize: return L10n.tr("video.grade.lut.error.size")
        case .badEntry(let line): return L10n.tr("video.grade.lut.error.entry", line)
        case .wrongCount(let found, let expected): return L10n.tr("video.grade.lut.error.count", found, expected)
        }
    }
}

final class ColorLUT: @unchecked Sendable {
    static let maximumBytes = 24 * 1024 * 1024
    static let dimensions = 2...64

    let dimension: Int
    let data: Data

    init(dimension: Int, data: Data) {
        self.dimension = dimension
        self.data = data
    }

    static func isSafeName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 80 && name.hasSuffix(".cube") && !name.contains("/") && !name.contains("..")
    }

    static func load(_ url: URL) throws -> ColorLUT {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size > 0 else { throw ColorLUTError.unreadable }
        guard size <= maximumBytes else { throw ColorLUTError.tooLarge }
        guard let raw = try? Data(contentsOf: url), let text = String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) else {
            throw ColorLUTError.unreadable
        }
        return try parse(text)
    }

    static func parse(_ text: String) throws -> ColorLUT {
        var dimension: Int?
        var low: [Float] = [0, 0, 0]
        var high: [Float] = [1, 1, 1]
        var values: [Float] = []
        var number = 0
        for line in text.split(whereSeparator: \.isNewline) {
            number += 1
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard let head = parts.first else { continue }
            switch head.uppercased() {
            case "TITLE":
                continue
            case "LUT_1D_SIZE", "LUT_1D_INPUT_RANGE":
                throw ColorLUTError.unsupported
            case "LUT_3D_SIZE":
                guard parts.count == 2, let value = Int(parts[1]), dimensions.contains(value) else { throw ColorLUTError.badSize }
                dimension = value
                values.reserveCapacity(value * value * value * 4)
            case "DOMAIN_MIN", "DOMAIN_MAX":
                let numbers = parts.dropFirst().compactMap { Float($0) }
                guard numbers.count == 3, numbers.allSatisfy(\.isFinite) else { throw ColorLUTError.badEntry(number) }
                if head.uppercased() == "DOMAIN_MIN" {
                    low = numbers
                } else {
                    high = numbers
                }
            case "LUT_3D_INPUT_RANGE":
                let numbers = parts.dropFirst().compactMap { Float($0) }
                guard numbers.count == 2, numbers.allSatisfy(\.isFinite) else { throw ColorLUTError.badEntry(number) }
                low = [numbers[0], numbers[0], numbers[0]]
                high = [numbers[1], numbers[1], numbers[1]]
            default:
                guard let dimension else { throw ColorLUTError.badSize }
                let numbers = parts.compactMap { Float($0) }
                guard parts.count == 3, numbers.count == 3, numbers.allSatisfy(\.isFinite) else { throw ColorLUTError.badEntry(number) }
                guard values.count < dimension * dimension * dimension * 4 else {
                    throw ColorLUTError.wrongCount(values.count / 4 + 1, dimension * dimension * dimension)
                }
                for channel in 0..<3 {
                    let span = high[channel] - low[channel]
                    guard span > 0 else { throw ColorLUTError.badEntry(number) }
                    values.append(min(max((numbers[channel] - low[channel]) / span, 0), 1))
                }
                values.append(1)
            }
        }
        guard let dimension else { throw ColorLUTError.badSize }
        let expected = dimension * dimension * dimension
        guard values.count == expected * 4 else { throw ColorLUTError.wrongCount(values.count / 4, expected) }
        return ColorLUT(dimension: dimension, data: values.withUnsafeBufferPointer { Data(buffer: $0) })
    }
}

final class ColorLUTCache: @unchecked Sendable {
    static let shared = ColorLUTCache()

    private let lock = NSLock()
    private var entries: [String: (stamp: Double, lut: ColorLUT?)] = [:]

    func lut(at url: URL) -> ColorLUT? {
        let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? -1
        lock.lock()
        if let hit = entries[url.path], hit.stamp == stamp {
            lock.unlock()
            return hit.lut
        }
        lock.unlock()
        let lut = stamp < 0 ? nil : try? ColorLUT.load(url)
        lock.lock()
        if entries.count > 12 {
            entries.removeAll()
        }
        entries[url.path] = (stamp, lut)
        lock.unlock()
        return lut
    }
}

enum ColorGradeRenderer {
    private static let context = CIContext(options: [.name: "ScrunnyGradePreview"])

    static func apply(_ grade: ColorGrade, lut: ColorLUT?, to image: CIImage, time: Double? = nil, accurate: Bool = false) -> CIImage {
        guard !grade.isNeutral else { return image }
        let extent = image.extent
        var result = image
        if abs(grade.warmth) >= 0.001 {
            result = result.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500 + CGFloat(grade.warmth) * 2400, y: 0),
                "inputTargetNeutral": CIVector(x: 6500, y: 0)
            ])
        }
        if abs(grade.contrast) >= 0.001 || abs(grade.intensity) >= 0.001 {
            result = result.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: 1 + grade.contrast * 0.35,
                kCIInputSaturationKey: 1 + grade.intensity
            ])
        }
        if let lut {
            result = result.applyingFilter("CIColorCubeWithColorSpace", parameters: [
                "inputCubeDimension": lut.dimension,
                "inputCubeData": lut.data,
                "inputColorSpace": RecordingRenderer.colorSpace
            ])
        }
        if grade.sharpen >= 0.001 {
            result = result.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: grade.sharpen * 1.4])
        }
        if grade.pop >= 0.001, let time, !extent.isInfinite, let mask = PersonMask.mask(for: image, time: time, accurate: accurate) {
            let background = result.applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1 - 0.6 * grade.pop,
                kCIInputBrightnessKey: -0.1 * grade.pop
            ])
            let subject = result.applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1 + 0.15 * grade.pop,
                kCIInputContrastKey: 1 + 0.08 * grade.pop
            ])
            result = subject.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: background,
                kCIInputMaskImageKey: mask
            ])
        }
        return extent.isInfinite ? result : result.cropped(to: extent)
    }

    static func still(_ image: CGImage, grade: ColorGrade, lut: ColorLUT?) -> CGImage? {
        let source = CIImage(cgImage: image)
        return context.createCGImage(apply(grade, lut: lut, to: source), from: source.extent, format: .RGBA8, colorSpace: RecordingRenderer.colorSpace)
    }
}

struct GradePreset: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var warmth = 0.0
    var contrast = 0.0
    var intensity = 0.0
    var lutFile: String?

    var grade: ColorGrade {
        var grade = ColorGrade()
        grade.warmth = min(max(warmth, -1), 1)
        grade.contrast = min(max(contrast, -1), 1)
        grade.intensity = min(max(intensity, -1), 1)
        return grade
    }
}

@MainActor
final class GradePresetStore: ObservableObject {
    static let shared = GradePresetStore()

    @Published private(set) var presets: [GradePreset] = []

    private let folder: URL
    private var index: URL { folder.appendingPathComponent("presets.json") }

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        folder = base.appendingPathComponent("Scrunny/ColorGrading", isDirectory: true)
        if let data = try? Data(contentsOf: index), let stored = try? JSONDecoder().decode([Lenient<GradePreset>].self, from: data) {
            presets = stored.compactMap(\.value).filter { $0.lutFile.map(ColorLUT.isSafeName) ?? true }
        }
    }

    func lutURL(_ preset: GradePreset) -> URL? {
        preset.lutFile.map { folder.appendingPathComponent($0) }
    }

    func lut(_ preset: GradePreset) -> ColorLUT? {
        lutURL(preset).flatMap { ColorLUTCache.shared.lut(at: $0) }
    }

    func add(_ preset: GradePreset) {
        presets.append(preset)
        persist()
    }

    func remove(_ preset: GradePreset) {
        presets.removeAll { $0.id == preset.id }
        if let url = lutURL(preset) {
            try? FileManager.default.removeItem(at: url)
        }
        persist()
    }

    func importLUT(_ url: URL) throws -> GradePreset {
        _ = try ColorLUT.load(url)
        var preset = GradePreset(name: String(url.deletingPathExtension().lastPathComponent.prefix(60)))
        let name = "\(preset.id.uuidString).cube"
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(name))
        preset.lutFile = name
        add(preset)
        return preset
    }

    private func persist() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(presets) {
            try? data.write(to: index, options: .atomic)
        }
    }
}

extension RecordingEditorModel {
    func applyGrade(_ preset: GradePreset?) {
        var grade = ColorGrade()
        grade.sharpen = project.webcam.grade.sharpen
        grade.pop = project.webcam.grade.pop
        if let preset {
            let sharpen = grade.sharpen
            let pop = grade.pop
            grade = preset.grade
            grade.sharpen = sharpen
            grade.pop = pop
            grade.presetID = preset.id
            grade.presetName = preset.name
            if let source = GradePresetStore.shared.lutURL(preset), let name = preset.lutFile {
                let target = captureURL.appendingPathComponent("grade-\(name)")
                if !FileManager.default.fileExists(atPath: target.path) {
                    try? FileManager.default.copyItem(at: source, to: target)
                }
                if FileManager.default.fileExists(atPath: target.path) {
                    grade.lutFile = target.lastPathComponent
                }
            }
        }
        project.webcam.grade = grade
    }

    var appliedLUT: ColorLUT? {
        project.webcam.grade.lutFile.flatMap { ColorLUTCache.shared.lut(at: captureURL.appendingPathComponent($0)) }
    }

    func webcamStill(maxSide: CGFloat = 640) async -> CGImage? {
        guard let media, let webcam = media.webcam else { return nil }
        let generator = AVAssetImageGenerator(asset: webcam.asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxSide, height: maxSide)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 2)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 2)
        let seconds = min(max(0, clock.time - media.webcamOffset), max(0, webcam.range.duration.seconds - 0.1))
        return try? await generator.image(at: webcam.range.start + CMTime(seconds: seconds, preferredTimescale: 600)).image
    }
}

struct GradeThumbnail: View {
    let still: CGImage?
    let grade: ColorGrade
    let lut: ColorLUT?
    var mirrored = false
    @State private var rendered: CGImage?

    private struct Key: Equatable {
        let grade: ColorGrade
        let lut: ObjectIdentifier?
        let still: ObjectIdentifier?
    }

    var body: some View {
        ZStack {
            Theme.control
            if let image = rendered ?? still {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(x: mirrored ? -1 : 1, y: 1)
            }
        }
        .clipped()
        .task(id: Key(grade: grade, lut: lut.map(ObjectIdentifier.init), still: still.map { ObjectIdentifier($0) })) {
            guard let still else {
                rendered = nil
                return
            }
            let grade = grade
            let lut = lut
            let image = await Task.detached(priority: .userInitiated) { ColorGradeRenderer.still(still, grade: grade, lut: lut) }.value
            guard !Task.isCancelled else { return }
            rendered = image
        }
    }
}

struct GradeCard: View {
    @ObservedObject var model: RecordingEditorModel
    @ObservedObject private var store = GradePresetStore.shared
    @State private var still: CGImage?
    @State private var showsPresets = false
    @State private var showsCreate = false
    @State private var failure: String?

    private var grade: ColorGrade { model.project.webcam.grade }

    private var currentName: String {
        guard let id = grade.presetID else { return L10n.tr("video.grade.none") }
        return store.presets.first { $0.id == id }?.name ?? grade.presetName ?? L10n.tr("video.grade.none")
    }

    var body: some View {
        InspectorCard(title: L10n.tr("video.grade.title")) {
            Button {
                showsPresets = true
            } label: {
                HStack(spacing: 10) {
                    GradeThumbnail(still: still, grade: grade, lut: model.appliedLUT, mirrored: model.project.webcam.mirrored)
                        .frame(width: 44, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                    Text(currentName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.primaryText)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.dimText)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
                .contentShape(Rectangle())
            }
            .buttonStyle(ClickableButtonStyle())
            .popover(isPresented: $showsPresets, arrowEdge: .leading) {
                presetList
                    .localizedRoot()
            }
            HStack(spacing: 6) {
                Button {
                    showsCreate = true
                } label: {
                    Label(L10n.tr("video.grade.create"), systemImage: "plus")
                }
                .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
                Button {
                    importLUT()
                } label: {
                    Label(L10n.tr("video.grade.import"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
            }
            if let failure {
                Text(failure)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
            InspectorSlider(
                title: L10n.tr("video.grade.sharpen"),
                value: $model.project.webcam.grade.sharpen,
                range: ColorGrade.sharpenRange,
                label: { "\(Int(($0 * 100).rounded()))%" }
            )
            InspectorSlider(
                title: L10n.tr("video.grade.pop"),
                value: $model.project.webcam.grade.pop,
                range: ColorGrade.sharpenRange,
                label: { "\(Int(($0 * 100).rounded()))%" }
            )
        }
        .task { still = await model.webcamStill() }
        .sheet(isPresented: $showsCreate) {
            GradePresetSheet(still: still, mirrored: model.project.webcam.mirrored) { preset in
                store.add(preset)
                model.applyGrade(preset)
            }
            .localizedRoot()
        }
    }

    private var presetList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 2) {
                presetRow(nil)
                ForEach(store.presets) { preset in
                    presetRow(preset)
                }
            }
            .padding(6)
        }
        .frame(width: 260)
        .frame(maxHeight: 340)
        .task { still = await model.webcamStill() }
    }

    private func presetRow(_ preset: GradePreset?) -> some View {
        let isSelected = grade.presetID == preset?.id
        return HStack(spacing: 10) {
            Button {
                model.applyGrade(preset)
                showsPresets = false
            } label: {
                HStack(spacing: 10) {
                    GradeThumbnail(
                        still: still,
                        grade: preset?.grade ?? ColorGrade(),
                        lut: preset.flatMap { store.lut($0) },
                        mirrored: model.project.webcam.mirrored
                    )
                    .frame(width: 56, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                    Text(preset?.name ?? L10n.tr("video.grade.none"))
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(Theme.primaryText)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(ClickableButtonStyle())
            if let preset {
                Button {
                    store.remove(preset)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(GhostIconButtonStyle(size: 24, iconSize: 11))
                .help(L10n.tr("video.grade.delete"))
                .accessibilityLabel(L10n.tr("video.grade.delete"))
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(isSelected ? Theme.control : Color.clear))
    }

    private func importLUT() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if let type = UTType(filenameExtension: "cube") {
            panel.allowedContentTypes = [type]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let preset = try store.importLUT(url)
            failure = nil
            model.applyGrade(preset)
        } catch {
            failure = error.localizedDescription
        }
    }
}

struct GradePresetSheet: View {
    let still: CGImage?
    let mirrored: Bool
    let create: (GradePreset) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var preset = GradePreset(name: "")

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.tr("video.grade.sheet.title"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            HStack(alignment: .top, spacing: 16) {
                GradeThumbnail(still: still, grade: preset.grade, lut: nil, mirrored: mirrored)
                    .frame(width: 320, height: 200)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(L10n.tr("video.grade.name"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.primaryText)
                        TextField(L10n.tr("video.grade.name.placeholder"), text: $preset.name)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Theme.control))
                    }
                    slider(L10n.tr("video.grade.warmth"), $preset.warmth)
                    slider(L10n.tr("video.grade.contrast"), $preset.contrast)
                    slider(L10n.tr("video.grade.intensity"), $preset.intensity)
                }
                .frame(width: 240)
            }
            HStack(spacing: 8) {
                Spacer()
                Button(L10n.tr("common.cancel")) { dismiss() }
                    .buttonStyle(PillButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(L10n.tr("video.grade.sheet.create")) {
                    var saved = preset
                    let name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    saved.name = name.isEmpty ? L10n.tr("video.grade.name.placeholder") : String(name.prefix(60))
                    create(saved)
                    dismiss()
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .background(Theme.panel)
    }

    private func slider(_ title: String, _ value: Binding<Double>) -> some View {
        InspectorSlider(title: title, value: value, range: ColorGrade.range, label: { "\(Int(($0 * 100).rounded()))%" })
    }
}
