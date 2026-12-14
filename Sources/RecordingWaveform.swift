import AVFoundation
import SwiftUI

enum WaveformReader {
    static let perSecond = 50.0
    private static let sampleRate = 8000.0

    static func peaks(url: URL) -> [Float] {
        let asset = AVURLAsset(url: url)
        let step = Int(sampleRate / perSecond)
        var peaks: [Float] = []
        for track in asset.tracks(withMediaType: .audio) {
            guard let reader = try? AVAssetReader(asset: asset) else { continue }
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ])
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else { continue }
            reader.add(output)
            guard reader.startReading() else { continue }
            var samples: [Int16] = []
            while let buffer = output.copyNextSampleBuffer() {
                guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
                let count = CMBlockBufferGetDataLength(block) / MemoryLayout<Int16>.size
                let time = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
                guard count > 0, time.isFinite, time >= 0, time < 6 * 3600 else { continue }
                if samples.count < count {
                    samples = [Int16](repeating: 0, count: count)
                }
                let copied = samples.withUnsafeMutableBytes {
                    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * MemoryLayout<Int16>.size, destination: $0.baseAddress!)
                }
                guard copied == kCMBlockBufferNoErr else { continue }
                let base = Int(time * sampleRate)
                let last = (base + count - 1) / step
                if peaks.count <= last {
                    peaks.append(contentsOf: [Float](repeating: 0, count: last + 1 - peaks.count))
                }
                for index in 0..<count {
                    let value = Float(abs(Int32(samples[index]))) / 32768
                    let bucket = (base + index) / step
                    if value > peaks[bucket] {
                        peaks[bucket] = value
                    }
                }
            }
        }
        let top = max(peaks.max() ?? 0, 0.05)
        return peaks.map { min(1, $0 / top) }
    }
}

@MainActor
final class WaveformStore: ObservableObject {
    static let shared = WaveformStore()

    @Published private var ready: [URL: [Float]] = [:]
    private var loading: Set<URL> = []

    func seed(_ url: URL, peaks: [Float]) {
        ready[url] = peaks
    }

    func peaks(for url: URL) -> [Float]? {
        if let hit = ready[url] {
            return hit.isEmpty ? nil : hit
        }
        if loading.insert(url).inserted {
            Task {
                let made = await Task.detached(priority: .utility) { WaveformReader.peaks(url: url) }.value
                ready[url] = made
                loading.remove(url)
            }
        }
        return nil
    }
}

struct WaveformShape: Shape {
    let peaks: [Float]
    let start: Double
    let end: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let first = max(0, start * WaveformReader.perSecond)
        let span = end * WaveformReader.perSecond - first
        let columns = min(Int(rect.width / 2), 4000)
        guard span > 0, columns > 1, !peaks.isEmpty else { return path }
        var levels: [CGFloat] = []
        levels.reserveCapacity(columns)
        for column in 0..<columns {
            let from = Int(first + span * Double(column) / Double(columns))
            let to = max(from + 1, Int(first + span * Double(column + 1) / Double(columns)))
            var level: Float = 0
            var index = from
            while index < to, index < peaks.count {
                level = max(level, peaks[index])
                index += 1
            }
            levels.append(CGFloat(level))
        }
        let half = rect.height / 2
        let width = rect.width / CGFloat(columns)
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        for (column, level) in levels.enumerated() {
            path.addLine(to: CGPoint(x: rect.minX + (CGFloat(column) + 0.5) * width, y: rect.midY - max(0.5, level * half)))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        for (column, level) in levels.enumerated().reversed() {
            path.addLine(to: CGPoint(x: rect.minX + (CGFloat(column) + 0.5) * width, y: rect.midY + max(0.5, level * half)))
        }
        path.closeSubpath()
        return path
    }
}
