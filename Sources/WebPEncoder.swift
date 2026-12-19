import CoreGraphics
import CWebP
import Foundation

enum WebPEncoder {
    static func encode(_ image: CGImage) -> Data? {
        guard
            image.bitsPerComponent == 8,
            image.colorSpace?.model == .rgb,
            image.bitmapInfo.intersection(.byteOrderMask).rawValue == 0,
            !image.bitmapInfo.contains(.floatComponents),
            image.width <= 16383, image.height <= 16383,
            let pixels = image.dataProvider?.data,
            let bytes = CFDataGetBytePtr(pixels)
        else { return nil }
        let importer: (UnsafeMutablePointer<WebPPicture>, UnsafePointer<UInt8>, Int32) -> Int32
        switch (image.bitsPerPixel, image.alphaInfo) {
        case (32, .last): importer = WebPPictureImportRGBA
        case (32, .noneSkipLast): importer = WebPPictureImportRGBX
        case (24, .none): importer = WebPPictureImportRGB
        default: return nil
        }
        guard CFDataGetLength(pixels) >= image.bytesPerRow * image.height else { return nil }

        var config = WebPConfig()
        var picture = WebPPicture()
        var writer = WebPMemoryWriter()
        guard WebPConfigInit(&config) != 0, WebPConfigLosslessPreset(&config, 6) != 0, WebPPictureInit(&picture) != 0 else { return nil }
        config.exact = 1
        picture.use_argb = 1
        picture.width = Int32(image.width)
        picture.height = Int32(image.height)
        WebPMemoryWriterInit(&writer)
        defer {
            WebPPictureFree(&picture)
            WebPMemoryWriterClear(&writer)
        }
        guard importer(&picture, bytes, Int32(image.bytesPerRow)) != 0 else { return nil }
        let encoded: Bool = withUnsafeMutablePointer(to: &writer) { pointer in
            picture.writer = WebPMemoryWrite
            picture.custom_ptr = UnsafeMutableRawPointer(pointer)
            return WebPEncode(&config, &picture) != 0
        }
        guard encoded, let memory = writer.mem else { return nil }
        let bitstream = Data(bytes: memory, count: writer.size)
        guard let profile = image.colorSpace?.copyICCData() as Data? else { return bitstream }
        return attach(profile, to: bitstream)
    }

    static func matches(_ first: CGImage, _ second: CGImage) -> Bool {
        guard
            first.width == second.width, first.height == second.height,
            let space = first.colorSpace,
            let left = raster(first, in: space), let right = raster(second, in: space)
        else { return false }
        return left == right
    }

    private static func attach(_ profile: Data, to bitstream: Data) -> Data? {
        guard let mux = WebPMuxNew() else { return nil }
        defer { WebPMuxDelete(mux) }
        return bitstream.withUnsafeBytes { image -> Data? in
            profile.withUnsafeBytes { icc -> Data? in
                var imageData = WebPData(bytes: image.bindMemory(to: UInt8.self).baseAddress, size: image.count)
                var iccData = WebPData(bytes: icc.bindMemory(to: UInt8.self).baseAddress, size: icc.count)
                var output = WebPData()
                guard
                    WebPMuxSetImage(mux, &imageData, 1) == WEBP_MUX_OK,
                    WebPMuxSetChunk(mux, "ICCP", &iccData, 1) == WEBP_MUX_OK,
                    WebPMuxAssemble(mux, &output) == WEBP_MUX_OK,
                    let assembled = output.bytes
                else { return nil }
                defer { WebPDataClear(&output) }
                return Data(bytes: assembled, count: output.size)
            }
        }
    }

    private static func raster(_ image: CGImage, in space: CGColorSpace) -> Data? {
        var data = Data(count: image.width * image.height * 4)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.setBlendMode(.copy)
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        return drawn ? data : nil
    }
}
