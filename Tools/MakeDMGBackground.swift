import AppKit

let width = 640
let height = 400
let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "background.png")
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

let ctx = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!
let fill = CGGradient(colorsSpace: space, colors: [rgb(0x15171B), rgb(0x0C0D0F)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(fill, start: CGPoint(x: 0, y: CGFloat(height)), end: .zero, options: [])
let arrow = CGMutablePath()
arrow.move(to: CGPoint(x: 268, y: 210))
arrow.addLine(to: CGPoint(x: 366, y: 210))
arrow.move(to: CGPoint(x: 352, y: 222))
arrow.addLine(to: CGPoint(x: 368, y: 210))
arrow.addLine(to: CGPoint(x: 352, y: 198))
ctx.addPath(arrow)
ctx.setStrokeColor(rgb(0x9AA1AE, 0.55))
ctx.setLineWidth(3)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.strokePath()

try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: output)
