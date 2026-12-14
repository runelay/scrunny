import AVFoundation
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

private final class ExportFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }
}

private final class SessionBox: @unchecked Sendable {
    let session: AVAssetExportSession

    init(_ session: AVAssetExportSession) {
        self.session = session
    }
}

private final class GeneratorBox: @unchecked Sendable {
    let generator: AVAssetImageGenerator

    init(_ generator: AVAssetImageGenerator) {
        self.generator = generator
    }
}

enum RecordingExporter {
    @MainActor
    static func mp4(
        _ composition: RecordingComposition,
        plan: RenderPlan,
        fps: Int,
        to url: URL,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws {
        guard let session = AVAssetExportSession(asset: composition.asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw RecordingMediaError.exportFailed
        }
        session.videoComposition = composition.videoComposition(plan: plan, fps: fps)
        session.audioTimePitchAlgorithm = .spectral
        session.outputURL = url
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        let box = SessionBox(session)
        let done = ExportFlag()
        await withTaskCancellationHandler {
            session.exportAsynchronously { done.set() }
            while !done.isSet {
                progress(Double(session.progress))
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        } onCancel: {
            box.session.cancelExport()
        }
        if Task.isCancelled || session.status == .cancelled {
            throw CancellationError()
        }
        guard session.status == .completed else {
            throw session.error ?? RecordingMediaError.exportFailed
        }
        progress(1)
    }

    @MainActor
    static func gif(
        _ composition: RecordingComposition,
        plan: RenderPlan,
        fps: Int,
        to url: URL,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws {
        let generator = AVAssetImageGenerator(asset: composition.asset)
        generator.videoComposition = composition.videoComposition(plan: plan, fps: fps)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let count = max(1, Int((composition.duration.seconds * Double(fps)).rounded(.down)))
        let times = (0..<count).map { CMTime(value: CMTimeValue($0), timescale: CMTimeScale(fps)) }
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, count, nil) else {
            throw RecordingMediaError.exportFailed
        }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]
        ] as CFDictionary)
        let delay = 1 / Double(fps)
        let frame = [
            kCGImagePropertyGIFDictionary as String: [
                kCGImagePropertyGIFDelayTime as String: delay,
                kCGImagePropertyGIFUnclampedDelayTime as String: delay
            ]
        ] as CFDictionary
        let box = GeneratorBox(generator)
        try await withTaskCancellationHandler {
            var written = 0
            for await result in generator.images(for: times) {
                try Task.checkCancellation()
                if let image = try? result.image {
                    CGImageDestinationAddImage(destination, image, frame)
                }
                written += 1
                progress(Double(written) / Double(count))
            }
        } onCancel: {
            box.generator.cancelAllCGImageGeneration()
        }
        try Task.checkCancellation()
        guard CGImageDestinationFinalize(destination) else { throw RecordingMediaError.exportFailed }
    }
}

struct RecordingExportPopover: View {
    @ObservedObject var model: RecordingEditorModel
    @State private var preview: CGImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            switch model.exportPhase {
            case .idle:
                options
            case .running(let value):
                running(value)
            case .finished(let url):
                finished(url)
            case .failed(let message):
                failed(message)
            }
        }
        .padding(16)
        .frame(width: 360)
        .animation(Theme.spring, value: model.exportPhase)
        .task(id: model.project) {
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            let image = await model.framePreview(longSide: 640)
            guard !Task.isCancelled, let image else { return }
            preview = image
        }
        .onDisappear { model.resetExport() }
    }

    private var settings: Binding<ExportSettings> {
        Binding(get: { model.project.export }, set: { model.project.export = $0 })
    }

    private var header: some View {
        let size = model.exportSize(model.project.export)
        return VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .fill(Theme.canvas)
                if let preview {
                    Image(decorative: preview, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.xs, style: .continuous))
                        .padding(8)
                        .transition(.opacity)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(height: 168)
            .animation(.easeOut(duration: 0.2), value: preview != nil)
            HStack(spacing: 6) {
                Text("\(Int(size.width)) × \(Int(size.height)) · \(Format.duration(model.outputDuration))")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.primaryText)
                Spacer(minLength: 8)
                Text(L10n.tr("video.export.estimate", ByteCountFormatter.string(fromByteCount: model.estimatedBytes(model.project.export), countStyle: .file)))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.dimText)
                    .contentTransition(.numericText())
                    .animation(Theme.spring, value: model.project.export)
            }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            row(L10n.tr("video.export.format")) {
                SegmentedPicker(values: ExportFormat.allCases, selected: settings.wrappedValue.format, title: \.title) { settings.wrappedValue.format = $0 }
                    .inspectFrame("recording.export.format")
            }
            if settings.wrappedValue.format == .mp4 {
                row(L10n.tr("video.export.resolution")) {
                    SegmentedPicker(values: ExportResolution.allCases, selected: settings.wrappedValue.resolution, title: \.title) { settings.wrappedValue.resolution = $0 }
                        .inspectFrame("recording.export.resolution")
                }
                row(L10n.tr("video.export.fps")) {
                    SegmentedPicker(values: ExportSettings.videoRates, selected: settings.wrappedValue.fps, title: { "\($0) fps" }) { settings.wrappedValue.fps = $0 }
                }
            } else {
                row(L10n.tr("video.export.size")) {
                    SegmentedPicker(values: GIFSize.allCases, selected: settings.wrappedValue.gifSize, title: \.title) { settings.wrappedValue.gifSize = $0 }
                }
                row(L10n.tr("video.export.fps")) {
                    SegmentedPicker(values: ExportSettings.gifRates, selected: settings.wrappedValue.gifFPS, title: { "\($0) fps" }) { settings.wrappedValue.gifFPS = $0 }
                }
                Text(L10n.tr("video.export.gif_note"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.dimText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if Cloud.isAvailable {
                    Button {
                        if Cloud.shared.isConnected {
                            model.startExport(.link)
                        } else {
                            Cloud.shared.openSettings()
                        }
                    } label: {
                        Label(L10n.tr("cloud.action.copy_link"), systemImage: "link")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PillButtonStyle(height: 32))
                    .help(L10n.tr("video.export.link_help"))
                }
                Button {
                    model.startExport(.copy)
                } label: {
                    Label(L10n.tr("video.export.copy"), systemImage: "doc.on.clipboard")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PillButtonStyle(height: 32))
                .help(L10n.tr("video.export.copy_help"))
                Button {
                    saveAs()
                } label: {
                    Text(L10n.tr("video.export.save"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PillButtonStyle(prominent: true, height: 32))
                .keyboardShortcut(.defaultAction)
                .inspectFrame("recording.export.save")
            }
            .disabled(!model.canExport)
            .padding(.top, 4)
        }
    }

    private func running(_ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.tr(model.isUploading ? "video.export.uploading" : "video.export.running"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.primaryText)
                    .contentTransition(.numericText())
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.control)
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: max(6, proxy.size.width * value))
                        .animation(.linear(duration: 0.12), value: value)
                }
            }
            .frame(height: 6)
            HStack {
                if let left = remaining(value) {
                    Text(L10n.tr("video.export.remaining", left))
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.dimText)
                }
                Spacer()
                Button(L10n.tr("video.export.stop")) { model.cancelExport() }
                    .buttonStyle(PillButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
        }
        .transition(.opacity)
    }

    private func remaining(_ value: Double) -> String? {
        let elapsed = Date().timeIntervalSince(model.exportStarted)
        guard !model.isUploading, value > 0.04, value < 1, elapsed > 1 else { return nil }
        return Format.duration(max(1, elapsed * (1 - value) / value))
    }

    private func finished(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color(nsColor: .systemGreen))
                    .transition(.scale.combined(with: .opacity))
                VStack(alignment: .leading, spacing: 2) {
                    Text(finishedTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.primaryText)
                    Text(url.lastPathComponent)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.dimText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            HStack(spacing: 8) {
                Button(L10n.tr("video.export.reveal")) { model.revealExport() }
                    .buttonStyle(PillButtonStyle())
                Spacer()
                Button(L10n.tr("common.done")) {
                    model.showsExport = false
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .transition(.opacity)
    }

    private var finishedTitle: String {
        switch model.exportAction {
        case .copy: return L10n.tr("video.export.copied")
        case .link: return L10n.tr("cloud.toast.copied")
        case .save: return L10n.tr("video.export.saved")
        }
    }

    private func failed(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L10n.tr("common.close")) { model.showsExport = false }
                    .buttonStyle(PillButtonStyle())
                Button(L10n.tr("video.export.retry")) {
                    let action = model.exportAction
                    model.resetExport()
                    model.startExport(action)
                }
                .buttonStyle(PillButtonStyle(prominent: true))
            }
        }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ComposeTitle(text: title)
            content()
        }
    }

    private func saveAs() {
        let format = model.project.export.format
        let panel = NSSavePanel()
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        panel.nameFieldStringValue = "\(model.name).\(format.fileExtension)"
        panel.allowedContentTypes = [format == .mp4 ? .mpeg4Movie : .gif]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.startExport(.save(url))
        model.showsExport = true
    }
}
