import Foundation

enum ClickSoundStyle: String, Codable, CaseIterable, Identifiable {
    case tick, tap, pop

    var id: String { rawValue }
    var title: String { L10n.tr("video.cursor.sound.\(rawValue)") }
}

enum ClickSounds {
    static let sampleRate = 44100.0
    static let volumeRange: ClosedRange<Double> = 0.1...1
    static let length = 0.09

    static func samples(_ style: ClickSoundStyle, volume: Double) -> [Int16] {
        var random = SeededRandom(UInt64(style.rawValue.count) &+ 17)
        let count = Int(length * sampleRate)
        return (0..<count).map { index in
            let t = Double(index) / sampleRate
            let fade = min(1, Double(count - index) / 200) * min(1, Double(index + 1) / 12)
            let value: Double
            switch style {
            case .tick:
                value = (sin(2 * .pi * 2600 * t) * 0.6 + random.next(-1...1) * 0.4) * exp(-t / 0.006)
            case .tap:
                value = sin(2 * .pi * 190 * t) * exp(-t / 0.022) * 0.9 + random.next(-1...1) * exp(-t / 0.002) * 0.35
            case .pop:
                let frequency = 320 + 620 * exp(-t / 0.018)
                value = sin(2 * .pi * frequency * t) * exp(-t / 0.026) * 0.9
            }
            return Int16(max(-1, min(1, value * fade * volume)) * 32000)
        }
    }

    static func wave(_ samples: [Int16]) -> Data {
        var data = Data()
        let bytes = UInt32(samples.count * 2)
        let append32 = { (value: UInt32) in withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let append16 = { (value: UInt16) in withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8))
        append32(36 + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append32(16)
        append16(1)
        append16(1)
        append32(UInt32(sampleRate))
        append32(UInt32(sampleRate) * 2)
        append16(2)
        append16(16)
        data.append(contentsOf: Array("data".utf8))
        append32(bytes)
        samples.withUnsafeBufferPointer { pointer in
            data.append(contentsOf: UnsafeRawBufferPointer(pointer))
        }
        return data
    }

    static func url(for settings: CursorSettings) -> URL? {
        guard let style = settings.clickSound else { return nil }
        let step = Int((min(max(settings.clickVolume, volumeRange.lowerBound), volumeRange.upperBound) * 20).rounded())
        let files = FileManager.default
        guard let caches = files.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let folder = caches.appendingPathComponent("Scrunny/ClickSounds", isDirectory: true)
        let target = folder.appendingPathComponent("\(style.rawValue)-\(step).wav")
        if files.fileExists(atPath: target.path) {
            return target
        }
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try wave(samples(style, volume: Double(step) / 20)).write(to: target, options: .atomic)
            return target
        } catch {
            return nil
        }
    }
}
