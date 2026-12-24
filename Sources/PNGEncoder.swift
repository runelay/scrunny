import CoreGraphics
import Foundation
import zlib

enum PNGEncoder {
    private static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    private static let window = 32_768

    static func encode(_ image: CGImage, pixelsPerPoint: CGFloat, level: Int32 = 6) -> Data? {
        let width = image.width
        let height = image.height
        guard
            image.bitsPerComponent == 8, image.bitsPerPixel == 32,
            image.alphaInfo == .premultipliedLast, image.bitmapInfo.intersection(.byteOrderMask).rawValue == 0,
            image.bytesPerRow >= width * 4,
            let profile = image.colorSpace?.copyICCData() as Data?,
            let data = image.dataProvider?.data, CFDataGetLength(data) >= image.bytesPerRow * (height - 1) + width * 4,
            let pixels = CFDataGetBytePtr(data)
        else { return nil }
        let stride = width * 3 + 1
        let rows = max(32, height / (ProcessInfo.processInfo.activeProcessorCount * 4) + 1)
        let count = (height + rows - 1) / rows
        var filtered = [UInt8](repeating: 0, count: stride * height)
        var strips = [(data: Data, checksum: uLong)?](repeating: nil, count: count)
        let complete = withExtendedLifetime(data) { filtered.withUnsafeMutableBufferPointer { output -> Bool in
            strips.withUnsafeMutableBufferPointer { results -> Bool in
                let target = output.baseAddress!
                let stripsTarget = results.baseAddress!
                var opaque = [Bool](repeating: true, count: count)
                opaque.withUnsafeMutableBufferPointer { flags in
                    let flags = flags.baseAddress!
                    DispatchQueue.concurrentPerform(iterations: count) { index in
                        flags[index] = filter(
                            pixels, bytesPerRow: image.bytesPerRow, width: width,
                            rows: index * rows..<min(height, (index + 1) * rows), into: target
                        )
                    }
                }
                guard opaque.allSatisfy({ $0 }) else { return false }
                DispatchQueue.concurrentPerform(iterations: count) { index in
                    let start = index * rows * stride
                    let length = min(height, (index + 1) * rows) * stride - start
                    stripsTarget[index] = compress(target + start, length, history: min(start, window), isLast: index == count - 1, level: level)
                }
                return results.allSatisfy { $0 != nil }
            }
        } }
        guard complete, let packedProfile = zipped(profile) else { return nil }

        var checksum = adler32(0, nil, 0)
        var body = Data([0x78, 0x9C])
        body.reserveCapacity(strips.reduce(6) { $0 + $1!.data.count })
        for (index, strip) in strips.enumerated() {
            let length = min(height, (index + 1) * rows) * stride - index * rows * stride
            checksum = adler32_combine(checksum, strip!.checksum, length)
            body.append(strip!.data)
        }
        body.append(bytes(UInt32(checksum)))

        let density = bytes(UInt32((72 * pixelsPerPoint / 0.0254).rounded()))
        var file = Data(signature)
        file.reserveCapacity(body.count + packedProfile.count + 256)
        append("IHDR", bytes(UInt32(width)) + bytes(UInt32(height)) + Data([8, 2, 0, 0, 0]), to: &file)
        append("iCCP", Data("ICC Profile".utf8) + Data([0, 0]) + packedProfile, to: &file)
        append("pHYs", density + density + Data([1]), to: &file)
        append("IDAT", body, to: &file)
        append("IEND", Data(), to: &file)
        return file
    }

    private static func filter(
        _ pixels: UnsafePointer<UInt8>, bytesPerRow: Int, width: Int, rows: Range<Int>, into output: UnsafeMutablePointer<UInt8>
    ) -> Bool {
        let length = width * 3
        let blank = [UInt8](repeating: 0, count: length + 3)
        var previous = blank
        var current = blank
        var candidates = [[UInt8]](repeating: [UInt8](repeating: 0, count: length), count: 3)
        var alpha: UInt8 = 255
        let load = { (row: Int, line: inout [UInt8]) in
            let source = pixels + row * bytesPerRow
            line.withUnsafeMutableBufferPointer { line in
                let line = line.baseAddress! + 3
                for x in 0..<width {
                    line[x * 3] = source[x * 4]
                    line[x * 3 + 1] = source[x * 4 + 1]
                    line[x * 3 + 2] = source[x * 4 + 2]
                    alpha &= source[x * 4 + 3]
                }
            }
        }
        if rows.lowerBound > 0 { load(rows.lowerBound - 1, &previous) }
        for row in rows {
            load(row, &current)
            var best = 0
            var lowest = Int.max
            current.withUnsafeBufferPointer { current in
                previous.withUnsafeBufferPointer { previous in
                    for kind in 0..<3 {
                        let score = candidates[kind].withUnsafeMutableBufferPointer {
                            apply(kind, current.baseAddress!, previous.baseAddress!, length, $0.baseAddress!)
                        }
                        if score < lowest {
                            lowest = score
                            best = kind
                        }
                    }
                }
            }
            let target = output + row * (length + 1)
            target[0] = [1, 2, 4][best]
            candidates[best].withUnsafeBufferPointer { (target + 1).update(from: $0.baseAddress!, count: length) }
            swap(&previous, &current)
        }
        return alpha == 255
    }

    private static func apply(
        _ kind: Int, _ current: UnsafePointer<UInt8>, _ previous: UnsafePointer<UInt8>, _ length: Int, _ output: UnsafeMutablePointer<UInt8>
    ) -> Int {
        typealias Lane = SIMD16<UInt8>
        var score = 0
        var index = 0
        while index < length {
            let step = min(16, length - index)
            var raw = Lane()
            var left = Lane()
            var up = Lane()
            var corner = Lane()
            if step == 16 {
                raw = UnsafeRawPointer(current + index + 3).loadUnaligned(as: Lane.self)
                left = UnsafeRawPointer(current + index).loadUnaligned(as: Lane.self)
                up = UnsafeRawPointer(previous + index + 3).loadUnaligned(as: Lane.self)
                corner = UnsafeRawPointer(previous + index).loadUnaligned(as: Lane.self)
            } else {
                for lane in 0..<step {
                    raw[lane] = current[index + 3 + lane]
                    left[lane] = current[index + lane]
                    up[lane] = previous[index + 3 + lane]
                    corner[lane] = previous[index + lane]
                }
            }
            let result: Lane
            switch kind {
            case 0: result = raw &- left
            case 1: result = raw &- up
            default: result = raw &- paeth(left, up, corner)
            }
            if step == 16 {
                UnsafeMutableRawPointer(output + index).storeBytes(of: result, as: Lane.self)
            } else {
                for lane in 0..<step { output[index + lane] = result[lane] }
            }
            let signed = SIMD16<Int8>(truncatingIfNeeded: result)
            let distance = Lane(truncatingIfNeeded: signed.replacing(with: 0 &- signed, where: signed .< 0))
            score += Int(SIMD16<UInt16>(truncatingIfNeeded: distance).wrappedSum())
            index += step
        }
        return score
    }

    private static func paeth(_ left: SIMD16<UInt8>, _ up: SIMD16<UInt8>, _ corner: SIMD16<UInt8>) -> SIMD16<UInt8> {
        typealias Wide = SIMD16<Int16>
        let left = Wide(truncatingIfNeeded: left)
        let up = Wide(truncatingIfNeeded: up)
        let corner = Wide(truncatingIfNeeded: corner)
        let toLeft = magnitude(up &- corner)
        let toUp = magnitude(left &- corner)
        let toCorner = magnitude(left &+ up &- corner &- corner)
        let vertical = corner.replacing(with: up, where: toUp .<= toCorner)
        return SIMD16<UInt8>(truncatingIfNeeded: vertical.replacing(with: left, where: (toLeft .<= toUp) .& (toLeft .<= toCorner)))
    }

    private static func magnitude(_ value: SIMD16<Int16>) -> SIMD16<Int16> {
        value.replacing(with: 0 &- value, where: value .< 0)
    }

    private static func compress(
        _ input: UnsafeMutablePointer<UInt8>, _ length: Int, history: Int, isLast: Bool, level: Int32
    ) -> (data: Data, checksum: uLong)? {
        var stream = z_stream()
        guard deflateInit2_(&stream, level, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { deflateEnd(&stream) }
        if history > 0 {
            deflateSetDictionary(&stream, input - history, uInt(history))
        }
        var output = Data(count: Int(deflateBound(&stream, uLong(length))) + 64)
        let status = output.withUnsafeMutableBytes { buffer -> Int32 in
            stream.next_in = input
            stream.avail_in = uInt(length)
            stream.next_out = buffer.bindMemory(to: UInt8.self).baseAddress
            stream.avail_out = uInt(buffer.count)
            return deflate(&stream, isLast ? Z_FINISH : Z_SYNC_FLUSH)
        }
        guard status == (isLast ? Z_STREAM_END : Z_OK), stream.avail_in == 0 else { return nil }
        output.count = Int(stream.total_out)
        return (output, adler32(adler32(0, nil, 0), input, uInt(length)))
    }

    private static func zipped(_ data: Data) -> Data? {
        var length = compressBound(uLong(data.count))
        var output = Data(count: Int(length))
        let status = output.withUnsafeMutableBytes { target in
            data.withUnsafeBytes { source in
                zlib.compress(target.bindMemory(to: UInt8.self).baseAddress, &length, source.bindMemory(to: UInt8.self).baseAddress, uLong(data.count))
            }
        }
        guard status == Z_OK else { return nil }
        output.count = Int(length)
        return output
    }

    private static func bytes(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    private static func append(_ kind: String, _ payload: Data, to file: inout Data) {
        let name = Data(kind.utf8)
        var checksum = name.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt($0.count)) }
        if !payload.isEmpty {
            checksum = payload.withUnsafeBytes { crc32(checksum, $0.bindMemory(to: UInt8.self).baseAddress, uInt($0.count)) }
        }
        file.append(bytes(UInt32(payload.count)))
        file.append(name)
        file.append(payload)
        file.append(bytes(UInt32(checksum)))
    }
}
