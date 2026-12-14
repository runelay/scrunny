import AVFoundation
import AppKit
import SwiftUI

struct VoiceoverClip: Codable, Equatable, Identifiable {
    static let minimumDuration = 0.3

    var id = UUID()
    var file: String
    var start: Double
    var offset = 0.0
    var duration: Double
    var length: Double

    init(file: String, start: Double, duration: Double, length: Double) {
        self.file = file
        self.start = start
        self.duration = duration
        self.length = length
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        file = try container.decode(String.self, forKey: .file)
        let start = try container.decode(Double.self, forKey: .start)
        let length = try container.decode(Double.self, forKey: .length)
        guard Self.isSafeName(file), start.isFinite, length.isFinite, length >= Self.minimumDuration else {
            throw DecodingError.dataCorruptedError(forKey: .file, in: container, debugDescription: "invalid voiceover")
        }
        self.start = max(0, start)
        self.length = length
        let offset = (try? container.decode(Double.self, forKey: .offset)) ?? 0
        self.offset = offset.isFinite ? min(max(0, offset), length - Self.minimumDuration) : 0
        let duration = (try? container.decode(Double.self, forKey: .duration)) ?? length
        self.duration = duration.isFinite ? min(max(Self.minimumDuration, duration), length - self.offset) : length - self.offset
    }

    var range: TimeRange { TimeRange(start: start, end: start + duration) }

    static func isSafeName(_ name: String) -> Bool {
        name.hasPrefix("voiceover-") && name.hasSuffix(".m4a") && name.count <= 80 && !name.contains("/") && !name.contains("..")
    }
}

final class VoiceoverPeaks: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    static let sampleRate = 8000.0

    private let lock = NSLock()
    private var peaks: [Float] = []
    private var origin: Double?
    private var isActive = false
    private var samples: [Int16] = []

    func begin() {
        lock.lock()
        peaks = []
        origin = nil
        isActive = true
        lock.unlock()
    }

    func end() {
        lock.lock()
        isActive = false
        lock.unlock()
    }

    func snapshot() -> [Float] {
        lock.lock()
        let copy = peaks
        lock.unlock()
        let top = max(copy.max() ?? 0, 0.05)
        return copy.map { min(1, $0 / top) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let block = CMSampleBufferGetDataBuffer(sampleBuffer),
              let format = CMSampleBufferGetFormatDescription(sampleBuffer),
              let description = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              description.mFormatID == kAudioFormatLinearPCM,
              description.mBitsPerChannel == 16,
              description.mFormatFlags & kAudioFormatFlagIsFloat == 0,
              description.mSampleRate > 0
        else { return }
        let channels = max(1, Int(description.mChannelsPerFrame))
        let count = CMBlockBufferGetDataLength(block) / MemoryLayout<Int16>.size
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard count > 0, time.isFinite else { return }
        lock.lock()
        defer { lock.unlock() }
        guard isActive else { return }
        if samples.count < count {
            samples = [Int16](repeating: 0, count: count)
        }
        let copied = samples.withUnsafeMutableBytes {
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * MemoryLayout<Int16>.size, destination: $0.baseAddress!)
        }
        guard copied == kCMBlockBufferNoErr else { return }
        let start = origin ?? time
        origin = start
        let elapsed = time - start
        guard elapsed >= 0, elapsed < 6 * 3600 else { return }
        let perBucket = description.mSampleRate / WaveformReader.perSecond
        let frames = count / channels
        let base = elapsed * description.mSampleRate
        let last = Int((base + Double(frames)) / perBucket)
        if peaks.count <= last {
            peaks.append(contentsOf: [Float](repeating: 0, count: last + 1 - peaks.count))
        }
        for frame in 0..<frames {
            let value = Float(abs(Int32(samples[frame * channels]))) / 32768
            let bucket = Int((base + Double(frame)) / perBucket)
            if value > peaks[bucket] {
                peaks[bucket] = value
            }
        }
    }
}

@MainActor
final class VoiceoverRecorder: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    enum Access {
        case unknown, granted, denied
    }

    struct Device: Identifiable, Equatable {
        let id: String
        let name: String
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var deviceID: String?
    @Published private(set) var level = 0.0
    @Published private(set) var access = Access.unknown
    @Published private(set) var isRecording = false

    var onStarted: (() -> Void)?
    var onFinished: ((URL, Bool) -> Void)?

    private let session = AVCaptureSession()
    private let output = AVCaptureAudioFileOutput()
    private let tap = AVCaptureAudioDataOutput()
    private let peaks = VoiceoverPeaks()
    private let tapQueue = DispatchQueue(label: "com.andersonbr.scrunny.voiceover.peaks")
    private var latched = 0.0
    private let queue = DispatchQueue(label: "com.andersonbr.scrunny.voiceover")
    private var input: AVCaptureDeviceInput?
    private var meter: Timer?
    private var isPrepared = false

    private static func discover() -> [AVCaptureDevice] {
        let types: [AVCaptureDevice.DeviceType]
        if #available(macOS 14.0, *) {
            types = [.microphone, .external]
        } else {
            types = [.builtInMicrophone, .externalUnknown]
        }
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .audio, position: .unspecified).devices
    }

    func prepare() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            access = .granted
            configure()
        case .notDetermined:
            Task { [weak self] in
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                self?.access = granted ? .granted : .denied
                if granted {
                    self?.configure()
                }
            }
        default:
            access = .denied
        }
    }

    private func configure() {
        let found = Self.discover()
        devices = found.map { Device(id: $0.uniqueID, name: $0.localizedName) }
        let preferred = deviceID.flatMap { id in found.first { $0.uniqueID == id } }
            ?? AVCaptureDevice.default(for: .audio)
            ?? found.first
        guard let preferred else {
            deviceID = nil
            return
        }
        attach(preferred)
        if !isPrepared {
            isPrepared = true
            let session = session
            queue.async { session.startRunning() }
        }
        meter?.invalidate()
        meter = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
    }

    private func attach(_ device: AVCaptureDevice) {
        guard !isRecording else { return }
        session.beginConfiguration()
        if let input {
            session.removeInput(input)
        }
        input = nil
        if let next = try? AVCaptureDeviceInput(device: device), session.canAddInput(next) {
            session.addInput(next)
            input = next
            deviceID = device.uniqueID
        }
        if !session.outputs.contains(output), session.canAddOutput(output) {
            session.addOutput(output)
        }
        if !session.outputs.contains(tap), session.canAddOutput(tap) {
            tap.audioSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: VoiceoverPeaks.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
            tap.setSampleBufferDelegate(peaks, queue: tapQueue)
            session.addOutput(tap)
        }
        session.commitConfiguration()
    }

    var recordedSeconds: Double {
        if isRecording {
            let seconds = output.recordedDuration.seconds
            if seconds.isFinite, seconds > latched {
                latched = seconds
            }
        }
        return latched
    }

    func livePeaks() -> [Float] {
        peaks.snapshot()
    }

    func select(_ id: String) {
        guard id != deviceID, let device = Self.discover().first(where: { $0.uniqueID == id }) else { return }
        attach(device)
    }

    private func sample() {
        let power = output.connections.first?.audioChannels.map(\.averagePowerLevel).max() ?? -160
        let value = Double(min(max((power + 50) / 50, 0), 1))
        level = level + (value - level) * 0.5
    }

    var canRecord: Bool { access == .granted && input != nil && !isRecording }

    func record(to url: URL) -> Bool {
        guard canRecord else { return false }
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 44100,
            AVEncoderBitRateKey: 128_000
        ]
        isRecording = true
        latched = 0
        output.startRecording(to: url, outputFileType: .m4a, recordingDelegate: self)
        return true
    }

    func stop() {
        guard isRecording else { return }
        output.stopRecording()
    }

    func shutdown() {
        guard !isRecording else { return }
        meter?.invalidate()
        meter = nil
        level = 0
        if isPrepared {
            isPrepared = false
            let session = session
            queue.async { session.stopRunning() }
        }
    }

    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        peaks.begin()
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.onStarted?() }
        }
    }

    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        peaks.end()
        let finished = (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? (error == nil)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                _ = self.recordedSeconds
                self.isRecording = false
                self.onFinished?(outputFileURL, finished)
                self.shutdown()
            }
        }
    }
}

struct VoiceoverSheet: View {
    @ObservedObject var model: RecordingEditorModel
    @ObservedObject var recorder: VoiceoverRecorder
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.tr("video.voiceover.title"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            if recorder.access == .denied {
                Text(L10n.tr("video.voiceover.denied"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L10n.tr("video.voiceover.open_settings")) {
                    SystemChecks.openPrivacySettings("Privacy_Microphone")
                }
                .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
            } else {
                row(L10n.tr("video.voiceover.microphone")) {
                    Picker(L10n.tr("video.voiceover.microphone"), selection: Binding(get: { recorder.deviceID ?? "" }, set: { recorder.select($0) })) {
                        if recorder.devices.isEmpty {
                            Text(L10n.tr("video.voiceover.no_device")).tag("")
                        }
                        ForEach(recorder.devices) { device in
                            Text(device.name).tag(device.id)
                        }
                    }
                    .labelsHidden()
                    .disabled(recorder.devices.isEmpty)
                    .clickableCursor()
                }
                row(L10n.tr("video.voiceover.level")) {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.control)
                            Capsule()
                                .fill(Theme.voiceBlock)
                                .frame(width: max(0, proxy.size.width * recorder.level))
                        }
                    }
                    .frame(height: 8)
                    .accessibilityValue("\(Int((recorder.level * 100).rounded()))%")
                }
                Text(L10n.tr("video.voiceover.detail"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Spacer()
                Button(L10n.tr("common.cancel")) { dismiss() }
                    .buttonStyle(PillButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button {
                    model.startVoiceover()
                } label: {
                    Label(L10n.tr("video.voiceover.start"), systemImage: "record.circle")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(!recorder.canRecord)
            }
        }
        .padding(18)
        .frame(width: 400)
        .background(Theme.panel)
        .onAppear { recorder.prepare() }
        .onDisappear {
            if !model.isRecordingVoiceover {
                recorder.shutdown()
            }
        }
    }

    private func row<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.primaryText)
                .frame(width: 96, alignment: .leading)
            control()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct VoiceoverBanner: View {
    @ObservedObject var model: RecordingEditorModel

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Theme.danger)
                .frame(width: 8, height: 8)
            Text(L10n.tr("video.voiceover.recording"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.primaryText)
            Button(L10n.tr("video.voiceover.stop")) { model.stopVoiceover() }
                .buttonStyle(PillButtonStyle(height: 26, fontSize: 12))
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: Radius.xl, style: .continuous)
                .fill(Theme.floating)
                .shadow(color: Theme.shadow, radius: 10, y: 4)
        )
    }
}

struct LiveVoiceClip: View {
    let model: RecordingEditorModel
    @ObservedObject var clock: PlaybackClock
    let start: Double
    let pointsPerSecond: CGFloat
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulses = false

    var body: some View {
        let lead = model.voiceLead ?? 0
        let played = max(0, model.timeMap.output(at: clock.time) - model.timeMap.output(at: start))
        ZStack(alignment: .leading) {
            GlassMaterial(color: Theme.recordingBlock)
            WaveformShape(peaks: model.voiceRecorder.livePeaks(), start: lead, end: lead + played)
                .fill(Theme.waveform)
                .padding(.vertical, 3)
            Circle()
                .fill(Theme.blockText)
                .frame(width: 6, height: 6)
                .opacity(pulses ? 0.35 : 1)
                .padding(.leading, 5)
        }
        .frame(width: max(0, CGFloat(clock.time - start) * pointsPerSecond - 1), height: height, alignment: .leading)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityLabel(L10n.tr("video.voiceover.recording"))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { pulses = true }
        }
    }
}
