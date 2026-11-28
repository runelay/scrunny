#if DEMO
import AppKit

@MainActor
enum DemoMock {
    static func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        BackgroundStyle.rgb(hex).withAlphaComponent(alpha).cgColor
    }

    static func fill(_ rect: CGRect, _ hex: UInt32, radius: CGFloat = 0, alpha: CGFloat = 1, ctx: CGContext) {
        ctx.setFillColor(color(hex, alpha))
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: min(radius, rect.width / 2), cornerHeight: min(radius, rect.height / 2), transform: nil))
        ctx.fillPath()
    }

    static func text(_ string: String, at point: CGPoint, size: CGFloat, weight: NSFont.Weight = .regular, hex: UInt32, alpha: CGFloat = 1, centered: Bool = false, ctx: CGContext) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: BackgroundStyle.rgb(hex).withAlphaComponent(alpha)
        ]
        let value = NSAttributedString(string: string, attributes: attributes)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let measured = value.size()
        value.draw(at: centered ? CGPoint(x: point.x - measured.width / 2, y: point.y - measured.height / 2) : point)
        NSGraphicsContext.restoreGraphicsState()
    }

    static func drawDesktop(_ ctx: CGContext) {
        let colors = [color(0x1B2440), color(0x3A2A55), color(0x15171F)] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.55, 1])!
        ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 960, y: 600), options: [])
    }

    static func lights(at point: CGPoint, ctx: CGContext) {
        for (index, hex) in [UInt32(0xFF5F57), 0xFEBC2E, 0x28C840].enumerated() {
            fill(CGRect(x: point.x + CGFloat(index) * 17, y: point.y, width: 10, height: 10), hex, radius: 5, ctx: ctx)
        }
    }

    static func card(_ rect: CGRect, shadow: Bool, hex: UInt32, ctx: CGContext) {
        ctx.saveGState()
        if shadow {
            ctx.setShadow(offset: CGSize(width: 0, height: -24), blur: 50, color: color(0x000000, 0.45))
        }
        fill(rect, hex, radius: shadow ? 12 : 0, ctx: ctx)
        ctx.restoreGState()
    }

    static func drawApp(in rect: CGRect, ctx: CGContext, shadow: Bool) {
        card(rect, shadow: shadow, hex: 0xFFFFFF, ctx: ctx)
        ctx.saveGState()
        if shadow {
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil))
            ctx.clip()
        }
        ctx.translateBy(x: rect.minX, y: rect.minY)
        let width = rect.width, height = rect.height
        fill(CGRect(x: 0, y: 0, width: 120, height: height), 0xF3F4F7, ctx: ctx)
        lights(at: CGPoint(x: 14, y: 14), ctx: ctx)
        for (index, title) in ["Resumo", "Pedidos", "Clientes", "Relatórios"].enumerated() {
            let y = 50 + CGFloat(index) * 30
            if index == 0 { fill(CGRect(x: 10, y: y, width: 100, height: 24), 0xE2E6F0, radius: 6, ctx: ctx) }
            text(title, at: CGPoint(x: 20, y: y + 5), size: 11, weight: index == 0 ? .semibold : .regular, hex: index == 0 ? 0x1B1D22 : 0x6B6F7A, ctx: ctx)
        }
        let left: CGFloat = 146
        let inner = width - left - 26
        text("Resumo do mês", at: CGPoint(x: left, y: 56), size: 17, weight: .bold, hex: 0x1B1D22, ctx: ctx)
        let cardWidth = (inner - 20) / 3
        for (index, item) in [("Pedidos", "1.284"), ("Novos clientes", "312"), ("Conversão", "4,8%")].enumerated() {
            let box = CGRect(x: left + CGFloat(index) * (cardWidth + 10), y: 90, width: cardWidth, height: 62)
            fill(box, 0xF5F6F9, radius: 8, ctx: ctx)
            text(item.0, at: CGPoint(x: box.minX + 11, y: box.minY + 10), size: 9.5, hex: 0x6B6F7A, ctx: ctx)
            text(item.1, at: CGPoint(x: box.minX + 11, y: box.minY + 26), size: 18, weight: .semibold, hex: 0x1B1D22, ctx: ctx)
        }
        let chart = CGRect(x: left, y: 166, width: inner, height: height - 166 - 96)
        fill(chart, 0xF5F6F9, radius: 8, ctx: ctx)
        let bars: [CGFloat] = [0.35, 0.5, 0.42, 0.62, 0.55, 0.74, 0.68, 0.92]
        let slot = (chart.width - 24) / CGFloat(bars.count)
        for (index, value) in bars.enumerated() {
            let barHeight = (chart.height - 24) * value
            let bar = CGRect(x: chart.minX + 12 + CGFloat(index) * slot + slot * 0.2, y: chart.maxY - 12 - barHeight, width: slot * 0.6, height: barHeight)
            fill(bar, index == bars.count - 1 ? 0x4F7BFF : 0xC4D0F5, radius: 4, ctx: ctx)
        }
        for (index, row) in [("cliente.um@exemplo.com", "R$ 240,00"), ("cliente.dois@exemplo.com", "R$ 89,90")].enumerated() {
            let y = height - 82 + CGFloat(index) * 28
            text(row.0, at: CGPoint(x: left + 4, y: y), size: 11.5, hex: 0x2B2E36, ctx: ctx)
            text(row.1, at: CGPoint(x: left + inner - 62, y: y), size: 11.5, weight: .medium, hex: 0x2B2E36, ctx: ctx)
            if index == 0 { fill(CGRect(x: left, y: y + 21, width: inner, height: 1), 0xE6E8EE, ctx: ctx) }
        }
        ctx.restoreGState()
    }

    static func image(size: CGSize, crop: CGRect? = nil) -> CGImage {
        let crop = crop ?? CGRect(origin: .zero, size: size)
        let ctx = CGContext(
            data: nil, width: Int(crop.width * 2), height: Int(crop.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.translateBy(x: 0, y: crop.height * 2)
        ctx.scaleBy(x: 2, y: -2)
        ctx.translateBy(x: -crop.minX, y: -crop.minY)
        drawApp(in: CGRect(origin: .zero, size: size), ctx: ctx, shadow: false)
        return ctx.makeImage()!
    }

    static func writePNG(size: CGSize, crop: CGRect? = nil, to url: URL) {
        try? NSBitmapImageRep(cgImage: image(size: size, crop: crop)).representation(using: .png, properties: [:])?.write(to: url)
    }

    static func bubble(_ string: String, x: CGFloat, y: CGFloat, width: CGFloat, mine: Bool, ctx: CGContext) {
        fill(CGRect(x: x, y: y, width: width, height: 30), mine ? 0x3B6FE0 : 0x2B2E36, radius: 13, ctx: ctx)
        text(string, at: CGPoint(x: x + 12, y: y + 7.5), size: 11.5, hex: 0xFFFFFF, alpha: 0.94, ctx: ctx)
    }

    static func drawChat(in rect: CGRect, pasted: CGImage?, progress: Double, ctx: CGContext) {
        card(rect, shadow: true, hex: 0x1B1D22, ctx: ctx)
        lights(at: CGPoint(x: rect.minX + 14, y: rect.minY + 14), ctx: ctx)
        text("Equipe", at: CGPoint(x: rect.midX, y: rect.minY + 19), size: 12, weight: .semibold, hex: 0xFFFFFF, alpha: 0.9, centered: true, ctx: ctx)
        fill(CGRect(x: rect.minX, y: rect.minY + 38, width: rect.width, height: 1), 0xFFFFFF, alpha: 0.07, ctx: ctx)
        bubble("Como fechou o mês?", x: rect.minX + 14, y: rect.minY + 54, width: 136, mine: false, ctx: ctx)
        bubble("Já te mando", x: rect.maxX - 14 - 92, y: rect.minY + 92, width: 92, mine: true, ctx: ctx)
        if let pasted, progress > 0 {
            let eased = 1 - pow(1 - progress, 3)
            let width: CGFloat = 236
            let height = width * CGFloat(pasted.height) / CGFloat(pasted.width)
            let box = CGRect(x: rect.maxX - 14 - width, y: rect.minY + 132 + 14 * (1 - eased), width: width, height: height)
            ctx.saveGState()
            ctx.setAlpha(eased)
            ctx.addPath(CGPath(roundedRect: box, cornerWidth: 10, cornerHeight: 10, transform: nil))
            ctx.clip()
            Demo.draw(pasted, in: box, ctx: ctx)
            ctx.restoreGState()
        }
        let field = CGRect(x: rect.minX + 14, y: rect.maxY - 48, width: rect.width - 28, height: 34)
        fill(field, 0x2B2E36, radius: 17, ctx: ctx)
        text("Mensagem", at: CGPoint(x: field.minX + 14, y: field.minY + 9.5), size: 11.5, hex: 0xFFFFFF, alpha: 0.35, ctx: ctx)
    }

    static func drawSelection(_ rect: CGRect, ctx: CGContext) {
        ctx.setFillColor(color(0x808080, 0.22))
        ctx.fill(rect)
        ctx.setStrokeColor(color(0xFFFFFF, 0.9))
        ctx.setLineWidth(1)
        ctx.stroke(rect)
    }

    static func drawKeys(_ keys: [String], center: CGPoint, alpha: CGFloat, ctx: CGContext) {
        let side: CGFloat = 46
        let total = CGFloat(keys.count) * side + CGFloat(keys.count - 1) * 8
        for (index, key) in keys.enumerated() {
            let box = CGRect(x: center.x - total / 2 + CGFloat(index) * (side + 8), y: center.y - side / 2, width: side, height: side)
            fill(box, 0x0C0D0F, radius: 11, alpha: 0.88 * alpha, ctx: ctx)
            text(key, at: CGPoint(x: box.midX, y: box.midY), size: 20, weight: .medium, hex: 0xFFFFFF, alpha: alpha, centered: true, ctx: ctx)
        }
    }
}
#endif
