import AppKit
import CoreGraphics
import Foundation

let canvas: CGFloat = 1024
let inset: CGFloat = 100
let markSize: CGFloat = 400
let markStroke: CGFloat = 92
let markGap: CGFloat = 44
let markRadius: CGFloat = 56
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: 1
    )
}

func bracket(corner: CGPoint, sx: CGFloat, sy: CGFloat, arm: CGFloat, stroke: CGFloat, radius: CGFloat) -> CGPath {
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: corner.x + x * sx, y: corner.y + y * sy) }
    let path = CGMutablePath()
    path.move(to: p(arm, 0))
    path.addLine(to: p(arm, stroke))
    path.addLine(to: p(stroke, stroke))
    path.addLine(to: p(stroke, arm))
    path.addLine(to: p(0, arm))
    path.addArc(tangent1End: p(0, 0), tangent2End: p(arm, 0), radius: radius)
    path.closeSubpath()
    return path
}

func squircle(_ rect: CGRect) -> CGPath {
    let exponent: CGFloat = 2.5
    let reach = rect.width * 0.225 * 1.21
    let steps = 180
    let path = CGMutablePath()
    for quadrant in 0..<4 {
        let sx: CGFloat = quadrant == 0 || quadrant == 3 ? 1 : -1
        let sy: CGFloat = quadrant < 2 ? 1 : -1
        let cx = rect.midX + sx * (rect.width / 2 - reach)
        let cy = rect.midY + sy * (rect.height / 2 - reach)
        for i in 0...steps {
            let f = CGFloat(i) / CGFloat(steps)
            let t = (quadrant % 2 == 0 ? f : 1 - f) * .pi / 2
            let point = CGPoint(x: cx + sx * reach * pow(max(0, cos(t)), 2 / exponent), y: cy + sy * reach * pow(sin(t), 2 / exponent))
            if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
        }
    }
    path.closeSubpath()
    return path
}

func render(_ size: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let unit = canvas / CGFloat(size)
    ctx.scaleBy(x: 1 / unit, y: 1 / unit)

    let edge = (inset / unit).rounded(.down) * unit
    let tile = CGRect(x: edge, y: edge, width: canvas - edge * 2, height: canvas - edge * 2)
    ctx.saveGState()
    ctx.addPath(squircle(tile))
    ctx.clip()
    let fill = CGGradient(colorsSpace: space, colors: [rgb(0x121316), rgb(0x0C0D0F)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(fill, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.midY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()

    let outer = max(8, (markSize / unit / 2).rounded() * 2) * unit
    let stroke = max(2, (markStroke / unit).rounded()) * unit
    let gap = max(1, (markGap / unit).rounded()) * unit
    let arm = outer - stroke - gap
    let radius = markRadius * outer / markSize
    let low = (canvas - outer) / 2
    let high = low + outer

    ctx.addPath(bracket(corner: CGPoint(x: low, y: high), sx: 1, sy: -1, arm: arm, stroke: stroke, radius: radius))
    ctx.addPath(bracket(corner: CGPoint(x: high, y: low), sx: -1, sy: 1, arm: arm, stroke: stroke, radius: radius))
    ctx.clip()
    let metal = CGGradient(colorsSpace: space, colors: [rgb(0xFFFFFF), rgb(0x9AA1AE)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(metal, start: CGPoint(x: low, y: high), end: CGPoint(x: high, y: low), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) {
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let resources = root.appendingPathComponent("Resources")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
try! FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)

writePNG(render(Int(canvas)), to: resources.appendingPathComponent("AppIcon-preview.png"))

for base in [16, 32, 128, 256, 512] {
    writePNG(render(base), to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    writePNG(render(base * 2), to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path]
try! task.run()
task.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
exit(task.terminationStatus)
