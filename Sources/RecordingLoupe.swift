import CoreGraphics
import CoreImage
import Foundation

struct LoupeFrame: Equatable {
    static let none = LoupeFrame(amount: 0, x: 0, y: 0, scale: 1, size: 0)

    var amount: Double
    var x: Double
    var y: Double
    var scale: Double
    var size: Double
}

enum LoupeRenderer {
    static let bulge = 0.32
    static let fringe = 0.022
    static let threshold = 0.004
    private static let glassRadius = 400.0
    private static let glassSide = 1024

    static func apply(_ frame: LoupeFrame, to image: CIImage, renderSize: CGSize, scale: Double) -> CIImage {
        let short = Double(min(renderSize.width, renderSize.height))
        let radius = frame.size * short / 2 * min(max(frame.amount, 0), 1.2)
        guard frame.amount > threshold, radius >= 2 else { return image }
        let strength = min(1, max(0, frame.amount))
        let cx = frame.x * scale
        let cy = Double(renderSize.height) - frame.y * scale
        let center = CIVector(x: cx, y: cy)
        let box = CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2).insetBy(dx: -2, dy: -2)
        let bend = bulge * strength
        let magnification = max(1, (1 + (frame.scale - 1) * strength) * (1 - bend * 0.5))
        let zoom = CGAffineTransform(translationX: -cx, y: -cy)
            .concatenating(CGAffineTransform(scaleX: magnification, y: magnification))
            .concatenating(CGAffineTransform(translationX: cx, y: cy))
        let source = image.clampedToExtent().transformed(by: zoom)
        let spread = fringe * strength
        let red = channel(source, center: center, radius: radius, bend: bend + spread, box: box, index: 0)
        let green = channel(source, center: center, radius: radius, bend: bend, box: box, index: 1)
        let blue = channel(source, center: center, radius: radius, bend: bend - spread, box: box, index: 2)
        let lens = red
            .applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: green])
            .applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: blue])
        let mask = CIImage.empty().applyingFilter("CIRadialGradient", parameters: [
            "inputCenter": center,
            "inputRadius0": max(0, radius - 1.5),
            "inputRadius1": radius,
            "inputColor0": CIColor(red: 1, green: 1, blue: 1, alpha: 1),
            "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 1)
        ]).cropped(to: box)
        var result = lens.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: image,
            kCIInputMaskImageKey: mask
        ])
        if let glass {
            let factor = radius / glassRadius
            let half = Double(glassSide) / 2
            let place = CGAffineTransform(translationX: -half, y: -half)
                .concatenating(CGAffineTransform(scaleX: factor, y: factor))
                .concatenating(CGAffineTransform(translationX: cx, y: cy))
            let overlay = RecordingRenderer.faded(glass.transformed(by: place, highQualityDownsample: factor < 1), strength)
            result = overlay.composited(over: result)
        }
        return result.cropped(to: image.extent)
    }

    private static func channel(_ source: CIImage, center: CIVector, radius: Double, bend: Double, box: CGRect, index: Int) -> CIImage {
        let pick = { (slot: Int) in CIVector(x: slot == 0 ? 1 : 0, y: slot == 1 ? 1 : 0, z: slot == 2 ? 1 : 0, w: 0) }
        let zero = CIVector(x: 0, y: 0, z: 0, w: 0)
        return source
            .applyingFilter("CIBumpDistortion", parameters: [
                kCIInputCenterKey: center,
                kCIInputRadiusKey: radius,
                kCIInputScaleKey: bend
            ])
            .cropped(to: box)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": index == 0 ? pick(0) : zero,
                "inputGVector": index == 1 ? pick(1) : zero,
                "inputBVector": index == 2 ? pick(2) : zero,
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)
            ])
    }

    static let glass: CIImage? = {
        let side = Double(glassSide)
        let radius = glassRadius
        let image = RecordingRenderer.bitmap(width: glassSide, height: glassSide, flipped: false) { context in
            let middle = CGPoint(x: side / 2, y: side / 2)
            let circle = CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2)
            let space = RecordingRenderer.colorSpace
            let gradient = { (colors: [CGColor], stops: [CGFloat]) in CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops) }

            context.saveGState()
            context.addRect(CGRect(x: 0, y: 0, width: side, height: side))
            context.addEllipse(in: circle)
            context.clip(using: .evenOdd)
            context.setShadow(offset: CGSize(width: 0, height: -radius * 0.05), blur: radius * 0.16, color: CGColor(gray: 0, alpha: 0.5))
            context.addEllipse(in: circle)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fillPath()
            context.restoreGState()

            context.saveGState()
            context.addEllipse(in: circle)
            context.clip()
            if let shade = gradient(
                [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.05), CGColor(gray: 0, alpha: 0.42)],
                [0, 0.6, 1]
            ) {
                context.drawRadialGradient(shade, startCenter: middle, startRadius: radius * 0.7, endCenter: middle, endRadius: radius, options: [])
            }
            if let glow = gradient([CGColor(gray: 1, alpha: 0.07), CGColor(gray: 1, alpha: 0)], [0, 1]) {
                let spot = CGPoint(x: middle.x - radius * 0.34, y: middle.y + radius * 0.46)
                context.drawRadialGradient(glow, startCenter: spot, startRadius: 0, endCenter: spot, endRadius: radius * 0.85, options: [])
            }
            context.restoreGState()

            let line = radius * 0.02
            let ring = circle.insetBy(dx: line / 2, dy: line / 2)
            context.addEllipse(in: ring)
            context.setLineWidth(line)
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.22))
            context.strokePath()

            context.saveGState()
            context.addEllipse(in: circle)
            context.addEllipse(in: circle.insetBy(dx: line * 1.6, dy: line * 1.6))
            context.clip(using: .evenOdd)
            if let shine = gradient(
                [CGColor(gray: 1, alpha: 0.9), CGColor(gray: 1, alpha: 0.05), CGColor(gray: 1, alpha: 0.35)],
                [0, 0.55, 1]
            ) {
                context.drawLinearGradient(
                    shine,
                    start: CGPoint(x: middle.x - radius * 0.7, y: middle.y + radius * 0.7),
                    end: CGPoint(x: middle.x + radius * 0.7, y: middle.y - radius * 0.7),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
            context.restoreGState()
        }
        return image.map { CIImage(cgImage: $0) }
    }()
}
