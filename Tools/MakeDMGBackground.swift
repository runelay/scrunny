import AppKit
import CoreText

let width: CGFloat = 640
let height: CGFloat = 400
let appSlot = CGPoint(x: 170, y: 184)
let applicationsSlot = CGPoint(x: 470, y: 184)
let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "background.tiff")
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let fonts = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Fonts")

let ink: UInt32 = 0xFD923E
let muted: UInt32 = 0x7D828C
let faint: UInt32 = 0x5A5F68

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

struct Noise {
    var state: UInt64
    mutating func next() -> CGFloat {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return CGFloat((z ^ (z >> 31)) >> 11) / CGFloat(1 << 53)
    }
}

for name in ["Geist", "Caveat"] {
    CTFontManagerRegisterFontsForURL(fonts.appendingPathComponent("\(name).ttf") as CFURL, .process, nil)
}

func font(_ name: String, _ size: CGFloat, weight: CGFloat) -> CTFont {
    let base = CTFontCreateWithName(name as CFString, size, nil)
    let attributes = [kCTFontVariationAttribute: [0x7767_6874: weight]] as CFDictionary
    return CTFontCreateCopyWithAttributes(base, size, nil, CTFontDescriptorCreateWithAttributes(attributes))
}

func line(_ text: String, _ font: CTFont, _ color: CGColor, kern: CGFloat = 0) -> CTLine {
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        NSAttributedString.Key(kCTKernAttributeName as String): kern,
    ]
    return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
}

func lineWidth(_ line: CTLine) -> CGFloat {
    CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
}

func draw(_ line: CTLine, _ ctx: CGContext, x: CGFloat, baseline: CGFloat) {
    ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    ctx.textPosition = CGPoint(x: x, y: baseline)
    CTLineDraw(line, ctx)
}

func cubic(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ t: CGFloat) -> CGPoint {
    let u = 1 - t
    let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
    return CGPoint(x: a * p0.x + b * p1.x + c * p2.x + d * p3.x, y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
}

func marker(_ ctx: CGContext, _ points: [CGPoint], width: (CGFloat) -> CGFloat, color: CGColor) {
    var left: [CGPoint] = []
    var right: [CGPoint] = []
    for i in points.indices {
        let a = points[max(0, i - 1)], b = points[min(points.count - 1, i + 1)]
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max(0.0001, hypot(dx, dy))
        let half = width(CGFloat(i) / CGFloat(points.count - 1)) / 2
        let nx = -dy / length * half, ny = dx / length * half
        left.append(CGPoint(x: points[i].x + nx, y: points[i].y + ny))
        right.append(CGPoint(x: points[i].x - nx, y: points[i].y - ny))
    }
    ctx.setFillColor(color)
    let body = CGMutablePath()
    body.addLines(between: left + right.reversed())
    body.closeSubpath()
    ctx.addPath(body)
    ctx.fillPath()
    for (point, t) in [(points.first!, CGFloat(0)), (points.last!, CGFloat(1))] {
        let r = width(t) / 2
        ctx.fillEllipse(in: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))
    }
}

func stroke(from p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, to p3: CGPoint, wobble: CGFloat, seed: UInt64) -> [CGPoint] {
    var noise = Noise(state: seed)
    let phase = noise.next() * .pi * 2
    let frequency = 5 + noise.next() * 4
    let steps = 96
    return (0...steps).map { i in
        let t = CGFloat(i) / CGFloat(steps)
        let p = cubic(p0, p1, p2, p3, t)
        let q = cubic(p0, p1, p2, p3, min(1, t + 0.01))
        let r = cubic(p0, p1, p2, p3, max(0, t - 0.01))
        let dx = q.x - r.x, dy = q.y - r.y
        let length = max(0.0001, hypot(dx, dy))
        let offset = sin(t * frequency + phase) * wobble * sin(t * .pi)
        return CGPoint(x: p.x - dy / length * offset, y: p.y + dx / length * offset)
    }
}

func background(_ ctx: CGContext, scale: CGFloat) {
    ctx.setFillColor(rgb(0x0B0C0E))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let center = CGPoint(x: width / 2, y: height * 0.44)
    let vignette = CGGradient(colorsSpace: space, colors: [rgb(0x18191C), rgb(0x111214), rgb(0x08090A)] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawRadialGradient(vignette, startCenter: center, startRadius: 0, endCenter: center, endRadius: 430, options: [.drawsAfterEndLocation])
    let glow = CGGradient(colorsSpace: space, colors: [rgb(ink, 0.07), rgb(ink, 0)] as CFArray, locations: [0, 1])!
    let glowCenter = CGPoint(x: width / 2, y: 150)
    ctx.saveGState()
    ctx.translateBy(x: glowCenter.x, y: glowCenter.y)
    ctx.scaleBy(x: 1.6, y: 1)
    ctx.drawRadialGradient(glow, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 120, options: [])
    ctx.restoreGState()

    let w = Int(width * scale), h = Int(height * scale)
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    var noise = Noise(state: 0x5C2A11)
    for i in 0..<(w * h) {
        let amount = noise.next()
        let alpha = UInt8(noise.next() * 14)
        let value: UInt8 = amount > 0.5 ? alpha : 0
        pixels[i * 4] = value
        pixels[i * 4 + 1] = value
        pixels[i * 4 + 2] = value
        pixels[i * 4 + 3] = alpha
    }
    let grain = CGContext(
        data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!.makeImage()!
    ctx.draw(grain, in: CGRect(x: 0, y: 0, width: width, height: height))
}

func corners(_ ctx: CGContext, around slot: CGPoint) {
    let rect = CGRect(x: slot.x - 72, y: slot.y - 66, width: 144, height: 158)
    let arm: CGFloat = 12
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.13))
    ctx.setLineWidth(1.5)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    let path = CGMutablePath()
    path.move(to: CGPoint(x: rect.minX, y: rect.minY + arm))
    path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX + arm, y: rect.minY), radius: 3)
    path.addLine(to: CGPoint(x: rect.minX + arm, y: rect.minY))
    path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - arm))
    path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX - arm, y: rect.maxY), radius: 3)
    path.addLine(to: CGPoint(x: rect.maxX - arm, y: rect.maxY))
    ctx.addPath(path)
    ctx.strokePath()
}

func logo(_ ctx: CGContext, origin: CGPoint, size: CGFloat) {
    let stroke = size * 0.23, gap = size * 0.11
    let arm = size - stroke - gap
    let radius = size * 0.14
    func bracket(_ corner: CGPoint, _ sx: CGFloat, _ sy: CGFloat) {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: corner.x + x * sx, y: corner.y + y * sy) }
        let path = CGMutablePath()
        path.move(to: p(arm, 0))
        path.addLine(to: p(arm, stroke))
        path.addLine(to: p(stroke, stroke))
        path.addLine(to: p(stroke, arm))
        path.addLine(to: p(0, arm))
        path.addArc(tangent1End: p(0, 0), tangent2End: p(arm, 0), radius: radius)
        path.closeSubpath()
        ctx.addPath(path)
    }
    bracket(origin, 1, 1)
    bracket(CGPoint(x: origin.x + size, y: origin.y + size), -1, -1)
    ctx.setFillColor(rgb(0xD4D7DC))
    ctx.fillPath()
}

func wordmark(_ ctx: CGContext) {
    let text = line("Scrunny", font("Geist-SemiBold", 15, weight: 620), rgb(0xD4D7DC), kern: -0.4)
    let mark: CGFloat = 14, gap: CGFloat = 8
    let total = mark + gap + lineWidth(text)
    let x = (width - total) / 2
    logo(ctx, origin: CGPoint(x: x, y: 31), size: mark)
    draw(text, ctx, x: x + mark + gap, baseline: 43.5)
}

func arrow(_ ctx: CGContext) {
    let start = CGPoint(x: appSlot.x + 74, y: appSlot.y + 22)
    let tip = CGPoint(x: applicationsSlot.x - 72, y: applicationsSlot.y + 4)
    let c1 = CGPoint(x: start.x + 30, y: start.y - 82)
    let c2 = CGPoint(x: tip.x - 84, y: tip.y - 58)
    let body = stroke(from: start, c1, c2, to: tip, wobble: 1.4, seed: 19)
    marker(ctx, body, width: { t in 2 + 2.9 * pow(sin(min(1, t * 1.4) * .pi / 2), 0.6) - 0.9 * t * t }, color: rgb(ink))

    let near = cubic(start, c1, c2, tip, 0.9)
    let angle = atan2(tip.y - near.y, tip.x - near.x)
    let barbs: [(CGFloat, CGFloat, CGFloat, CGPoint, UInt64)] = [
        (0.66, 21, 2.4, CGPoint(x: 0.6, y: -0.8), 3),
        (-0.52, 17, -1.8, CGPoint(x: -0.4, y: 1.2), 11),
    ]
    for (spread, length, bend, nudge, seed) in barbs {
        let a = angle + .pi + spread
        let end = CGPoint(x: tip.x + nudge.x + cos(a) * length, y: tip.y + nudge.y + sin(a) * length)
        let mid = CGPoint(x: (tip.x + end.x) / 2 - sin(a) * bend, y: (tip.y + end.y) / 2 + cos(a) * bend)
        let barb = stroke(from: end, mid, mid, to: CGPoint(x: tip.x + nudge.x, y: tip.y + nudge.y), wobble: 0.4, seed: seed)
        marker(ctx, barb, width: { t in 2.2 + 1.9 * t }, color: rgb(ink))
    }
}

func callout(_ ctx: CGContext) {
    let center = CGPoint(x: width / 2, y: 92)
    let face = font("Caveat-Regular", 27, weight: 600)
    let script = line("arraste pra instalar", face, rgb(ink))
    let lead = lineWidth(line("arraste pra ", face, rgb(ink)))
    let left = -lineWidth(script) / 2
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: -0.045)
    draw(script, ctx, x: left, baseline: 0)
    let from = left + lead - 2, to = left + lineWidth(script) + 4
    let span = to - from
    let swoosh = stroke(
        from: CGPoint(x: from, y: 9), CGPoint(x: from + span * 0.2, y: 4.5),
        CGPoint(x: from + span * 0.5, y: 3.5), to: CGPoint(x: to, y: 6.5), wobble: 0.4, seed: 29
    )
    marker(ctx, swoosh, width: { t in 2.6 - 1.2 * t }, color: rgb(ink))
    ctx.restoreGState()

    let caption = line("drag to install", font("Geist-Medium", 11, weight: 500), rgb(faint), kern: 0.2)
    draw(caption, ctx, x: (width - lineWidth(caption)) / 2, baseline: center.y + 27)
}

func hint(_ ctx: CGContext) {
    let body = font("Geist-Regular", 12.5, weight: 430)
    let key = font("Geist-SemiBold", 11.5, weight: 600)
    let parts: [(String, Bool)] = [("depois, aperte", false), ("⌘⇧4", true), ("pra print e", false), ("⌘⇧6", true), ("pra gravar", false)]
    let space: CGFloat = 6, pad: CGFloat = 6, capHeight: CGFloat = 20
    let lines = parts.map { text, isKey in line(text, isKey ? key : body, isKey ? rgb(0xE6E7EA) : rgb(muted), kern: isKey ? 1 : 0) }
    let widths = zip(lines, parts).map { line, part in lineWidth(line) + (part.1 ? pad * 2 - 1 : 0) }
    var x = (width - widths.reduce(0, +) - space * CGFloat(parts.count - 1)) / 2
    let baseline: CGFloat = 346
    for (index, part) in parts.enumerated() {
        if part.1 {
            let rect = CGRect(x: x, y: baseline - 14, width: widths[index], height: capHeight)
            let shape = CGPath(roundedRect: rect, cornerWidth: 5, cornerHeight: 5, transform: nil)
            ctx.addPath(shape)
            ctx.setFillColor(rgb(0xFFFFFF, 0.075))
            ctx.fillPath()
            ctx.saveGState()
            ctx.addPath(shape)
            ctx.clip()
            ctx.addPath(CGPath(roundedRect: rect.offsetBy(dx: 0, dy: -1.5), cornerWidth: 5, cornerHeight: 5, transform: nil))
            ctx.setStrokeColor(rgb(0xFFFFFF, 0.1))
            ctx.setLineWidth(2)
            ctx.strokePath()
            ctx.restoreGState()
            draw(lines[index], ctx, x: x + pad, baseline: baseline)
        } else {
            draw(lines[index], ctx, x: x, baseline: baseline)
        }
        x += widths[index] + space
    }
}

func render(scale: CGFloat) -> CGImage {
    let ctx = CGContext(
        data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.translateBy(x: 0, y: height * scale)
    ctx.scaleBy(x: scale, y: -scale)
    ctx.setShouldSmoothFonts(false)
    background(ctx, scale: scale)
    wordmark(ctx)
    corners(ctx, around: appSlot)
    corners(ctx, around: applicationsSlot)
    callout(ctx)
    arrow(ctx)
    hint(ctx)
    return ctx.makeImage()!
}

let work = FileManager.default.temporaryDirectory.appendingPathComponent("scrunny-dmg-\(ProcessInfo.processInfo.processIdentifier)")
try! FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
let files = [(1, "background.png"), (2, "background@2x.png")].map { scale, name in
    let url = work.appendingPathComponent(name)
    try! NSBitmapImageRep(cgImage: render(scale: CGFloat(scale))).representation(using: .png, properties: [:])!.write(to: url)
    return url.path
}
let tiff = Process()
tiff.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil")
tiff.arguments = ["-cathidpicheck"] + files + ["-out", output.path]
try! tiff.run()
tiff.waitUntilExit()
try? FileManager.default.removeItem(at: work)
exit(tiff.terminationStatus)
