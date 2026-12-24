import AppKit

struct Scene {
    let image: CGImage
    let pixelScale: CGFloat
    let background: BackgroundStyle
    let paddingPoints: CGFloat
    let cornerRadiusPoints: CGFloat
    let annotations: [Annotation]
    let imageSize: CGSize
    let composition: Composition
    let stickerMaxPixel: Int
    var proportionalPadding = false

    init(
        image: CGImage,
        imageSize: CGSize,
        pixelScale: CGFloat,
        background: BackgroundStyle,
        paddingPoints: CGFloat,
        cornerRadiusPoints: CGFloat,
        annotations: [Annotation],
        composition: Composition = .standard,
        stickerMaxPixel: Int = 4096
    ) {
        self.image = image
        self.imageSize = imageSize
        self.pixelScale = pixelScale
        self.background = background
        self.paddingPoints = paddingPoints
        self.cornerRadiusPoints = cornerRadiusPoints
        self.annotations = annotations
        self.composition = composition
        self.stickerMaxPixel = stickerMaxPixel
    }

    init(image: CGImage, imageSize: CGSize, metadata: CaptureMetadata, stickerMaxPixel: Int = 4096) {
        self.init(
            image: image,
            imageSize: imageSize,
            pixelScale: CGFloat(metadata.pixelScale),
            background: metadata.frame.background,
            paddingPoints: CGFloat(metadata.frame.padding),
            cornerRadiusPoints: CGFloat(metadata.frame.cornerRadius),
            annotations: metadata.annotations,
            composition: metadata.composition ?? .standard,
            stickerMaxPixel: stickerMaxPixel
        )
        proportionalPadding = metadata.frame.isProportional
    }

    var unit: CGFloat {
        composition.aspect == .xCarousel ? 2 : pixelScale
    }

    var padding: CGFloat {
        guard !background.isNone else { return 0 }
        let shortSide = Double(min(imageSize.width, imageSize.height) / max(pixelScale, 0.01))
        return round(CGFloat(FrameMargin.effective(Double(paddingPoints), shortSide: shortSide, proportional: proportionalPadding)) * unit)
    }

    var cornerRadius: CGFloat {
        background.isNone ? 0 : cornerRadiusPoints * unit * CGFloat(composition.placement.scale)
    }

    var shadowUnit: CGFloat {
        unit * CGFloat(composition.placement.scale)
    }

    var canvasSize: CGSize {
        let inner = CGSize(width: imageSize.width + padding * 2, height: imageSize.height + padding * 2)
        switch composition.aspect {
        case .auto:
            return inner
        case .xCarousel:
            return CanvasAspect.xCarouselPixels
        default:
            let ratio = composition.aspect.ratio ?? 1
            let width = max(inner.width, inner.height * ratio).rounded()
            return CGSize(width: width, height: (width / ratio).rounded())
        }
    }

    var fitSize: CGSize {
        guard composition.aspect == .xCarousel else { return imageSize }
        let canvas = canvasSize
        let available = CGSize(width: max(1, canvas.width - padding * 2), height: max(1, canvas.height - padding * 2))
        let fit = min(available.width / max(imageSize.width, 1), available.height / max(imageSize.height, 1))
        return CGSize(width: imageSize.width * fit, height: imageSize.height * fit)
    }

    var imageRect: CGRect {
        let canvas = canvasSize
        let fit = fitSize
        let placement = composition.placement
        let size = CGSize(width: fit.width * CGFloat(placement.scale), height: fit.height * CGFloat(placement.scale))
        if composition.isStandard {
            return CGRect(origin: CGPoint(x: padding, y: padding), size: size)
        }
        return CGRect(
            x: canvas.width * CGFloat(placement.x) - size.width / 2,
            y: canvas.height * CGFloat(placement.y) - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    var imageScale: CGFloat {
        imageRect.width / max(imageSize.width, 1)
    }

    var stickerUnit: CGFloat {
        let canvas = canvasSize
        return sqrt(canvas.width * canvas.height)
    }

    func stickerFrame(_ sticker: Sticker, aspect: CGFloat) -> (center: CGPoint, size: CGSize) {
        let canvas = canvasSize
        let width = CGFloat(sticker.size) * stickerUnit
        let height = width / max(aspect, 0.01)
        return (CGPoint(x: canvas.width * CGFloat(sticker.x), y: canvas.height * CGFloat(sticker.y)), CGSize(width: width, height: height))
    }
}

struct SelectionOverlay {
    let selectedID: UUID?
    let viewScale: CGFloat
}

enum Renderer {
    static func draw(_ scene: Scene, in ctx: CGContext, shadowScale: CGFloat, overlay: SelectionOverlay?) {
        drawBase(scene, in: ctx, shadowScale: shadowScale)
        drawAnnotations(scene, in: ctx, shadowScale: shadowScale, overlay: overlay)
    }

    static func drawBase(_ scene: Scene, in ctx: CGContext, shadowScale: CGFloat) {
        let canvasRect = CGRect(origin: .zero, size: scene.canvasSize)
        ctx.saveGState()
        ctx.clip(to: canvasRect)
        drawBackdrop(scene, in: ctx, maxPixel: backgroundPixels(for: ctx, canvas: scene.canvasSize))
        drawStickers(scene, front: false, in: ctx, maxPixel: scene.stickerMaxPixel)
        drawScreenshot(scene, in: ctx, shadowScale: shadowScale)
        drawStickers(scene, front: true, in: ctx, maxPixel: scene.stickerMaxPixel)
        ctx.restoreGState()
    }

    static func backgroundPixels(for ctx: CGContext, canvas: CGSize) -> Int {
        let transform = ctx.ctm
        let scale = max(abs(transform.a), abs(transform.d), 0.01)
        let needed = max(canvas.width, canvas.height) * scale
        return needed <= 1100 ? 1024 : (needed <= 2100 ? 2048 : 3840)
    }

    static func drawBackdrop(_ scene: Scene, in ctx: CGContext, maxPixel: Int = 3840) {
        guard !scene.background.isNone else { return }
        let canvasRect = CGRect(origin: .zero, size: scene.canvasSize)
        ctx.saveGState()
        ctx.clip(to: canvasRect)
        drawBackground(scene.background, in: canvasRect, ctx: ctx, maxPixel: maxPixel)
        ctx.restoreGState()
    }

    static func imagePath(_ scene: Scene, rect: CGRect) -> CGPath {
        CGPath(
            roundedRect: rect,
            cornerWidth: min(scene.cornerRadius, rect.width / 2),
            cornerHeight: min(scene.cornerRadius, rect.height / 2),
            transform: nil
        )
    }

    static func drawScreenshot(_ scene: Scene, in ctx: CGContext, shadowScale: CGFloat, at rect: CGRect? = nil) {
        let imageRect = rect ?? scene.imageRect
        let path = imagePath(scene, rect: imageRect)
        if !scene.background.isNone {
            ctx.saveGState()
            let unit = scene.shadowUnit * shadowScale
            ctx.setShadow(
                offset: CGSize(width: 0, height: -8 * unit),
                blur: 32 * unit,
                color: NSColor.black.withAlphaComponent(0.17).cgColor
            )
            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        drawImage(scene.image, in: imageRect, ctx: ctx)
        ctx.restoreGState()
    }

    static func shadowMargin(_ scene: Scene) -> CGFloat {
        scene.background.isNone ? 2 : ceil(48 * scene.shadowUnit)
    }

    static func screenshotSprite(_ scene: Scene, scale: CGFloat) -> CGImage? {
        let rect = scene.imageRect
        let margin = shadowMargin(scene)
        let size = CGSize(width: rect.width + margin * 2, height: rect.height + margin * 2)
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        guard width * height < 40_000_000, let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: CGFloat(width) / size.width, y: -CGFloat(height) / size.height)
        drawScreenshot(scene, in: ctx, shadowScale: scale, at: CGRect(origin: CGPoint(x: margin, y: margin), size: rect.size))
        return ctx.makeImage()
    }

    static func drawStickers(_ scene: Scene, front: Bool, in ctx: CGContext, maxPixel: Int, excluding: UUID? = nil) {
        for sticker in scene.composition.stickers where sticker.front == front && !sticker.hidden && sticker.id != excluding {
            drawSticker(sticker, scene: scene, in: ctx, maxPixel: maxPixel)
        }
    }

    static func drawSticker(_ sticker: Sticker, scene: Scene, in ctx: CGContext, maxPixel: Int) {
        guard let image = StickerImages.image(sticker.file, maxPixel: maxPixel) else { return }
        let frame = scene.stickerFrame(sticker, aspect: CGFloat(image.width) / CGFloat(max(image.height, 1)))
        ctx.saveGState()
        ctx.interpolationQuality = .high
        ctx.translateBy(x: frame.center.x, y: frame.center.y)
        ctx.rotate(by: CGFloat(sticker.rotation) * .pi / 180)
        drawImage(image, in: CGRect(x: -frame.size.width / 2, y: -frame.size.height / 2, width: frame.size.width, height: frame.size.height), ctx: ctx)
        ctx.restoreGState()
    }

    static func drawAnnotations(_ scene: Scene, in ctx: CGContext, shadowScale: CGFloat, overlay: SelectionOverlay?) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        defer { NSGraphicsContext.restoreGraphicsState() }
        ctx.saveGState()
        let imageRect = scene.imageRect
        let imageScale = scene.imageScale
        ctx.translateBy(x: imageRect.minX, y: imageRect.minY)
        ctx.scaleBy(x: imageScale, y: imageScale)
        for annotation in scene.annotations {
            drawAnnotation(annotation, scene: scene, ctx: ctx, shadowScale: shadowScale * imageScale)
        }
        if let overlay, let id = overlay.selectedID, let selected = scene.annotations.first(where: { $0.id == id }) {
            drawSelection(selected, scene: scene, overlay: SelectionOverlay(selectedID: id, viewScale: overlay.viewScale * imageScale), ctx: ctx)
        }
        ctx.restoreGState()
    }

    static func drawBackground(_ background: BackgroundStyle, in rect: CGRect, ctx: CGContext, maxPixel: Int = 3840) {
        if let file = background.imageFile, let image = BackgroundImages.image(named: file, maxPixel: maxPixel) {
            let size = CGSize(width: image.width, height: image.height)
            let fill = max(rect.width / size.width, rect.height / size.height)
            let target = CGSize(width: size.width * fill, height: size.height * fill)
            drawImage(
                image,
                in: CGRect(x: rect.midX - target.width / 2, y: rect.midY - target.height / 2, width: target.width, height: target.height),
                ctx: ctx
            )
            return
        }
        guard let gradient = background.cgGradient ?? BackgroundStyle.style(for: "graphite").cgGradient else { return }
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.minY),
            end: CGPoint(x: rect.maxX, y: rect.maxY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    static func renderPNG(_ scene: Scene) -> Data? {
        guard let cgImage = renderImage(scene) else { return nil }
        if let data = PNGEncoder.encode(cgImage, pixelsPerPoint: scene.pixelScale) { return data }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = NSSize(width: scene.canvasSize.width / scene.pixelScale, height: scene.canvasSize.height / scene.pixelScale)
        return rep.representation(using: .png, properties: [:])
    }

    static func renderBackdrop(_ scene: Scene, scale: CGFloat) -> CGImage? {
        renderImage(scene, scale: scale, backdropOnly: true)
    }

    static func renderImage(
        _ scene: Scene,
        scale: CGFloat = 1,
        shadowScale: CGFloat? = nil,
        matte: CGColor? = nil,
        baseOnly: Bool = false,
        backdropOnly: Bool = false
    ) -> CGImage? {
        let size = scene.canvasSize
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        let space = scene.image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        if let matte {
            ctx.setFillColor(matte)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: CGFloat(width) / size.width, y: -CGFloat(height) / size.height)
        if backdropOnly {
            drawBackdrop(scene, in: ctx, maxPixel: backgroundPixels(for: ctx, canvas: size))
            return ctx.makeImage()
        }
        drawBase(scene, in: ctx, shadowScale: shadowScale ?? scale)
        if !baseOnly {
            drawAnnotations(scene, in: ctx, shadowScale: shadowScale ?? scale, overlay: nil)
        }
        return ctx.makeImage()
    }

    static func drawImage(_ image: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    static func drawAnnotation(_ annotation: Annotation, scene: Scene, ctx: CGContext, shadowScale: CGFloat) {
        let unit = scene.pixelScale * shadowScale
        ctx.saveGState()
        defer { ctx.restoreGState() }

        if annotation.kind != .highlighter && annotation.kind != .pixelate && annotation.kind != .text {
            ctx.setShadow(
                offset: CGSize(width: 0, height: -1 * unit),
                blur: 3 * unit,
                color: NSColor.black.withAlphaComponent(0.28).cgColor
            )
        }

        switch annotation.kind {
        case .arrow:
            drawArrow(annotation, ctx: ctx)
        case .rectangle:
            let rect = annotation.rect
            let radius = min(annotation.lineWidth * 1.2, rect.width / 2, rect.height / 2)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.setStrokeColor(annotation.color.cgColor)
            ctx.setLineWidth(annotation.lineWidth)
            ctx.setLineJoin(.round)
            ctx.strokePath()
        case .ellipse:
            ctx.addEllipse(in: annotation.rect)
            ctx.setStrokeColor(annotation.color.cgColor)
            ctx.setLineWidth(annotation.lineWidth)
            ctx.strokePath()
        case .pen:
            ctx.addPath(smoothPath(annotation.points))
            ctx.setStrokeColor(annotation.color.cgColor)
            ctx.setLineWidth(annotation.lineWidth)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.strokePath()
        case .highlighter:
            ctx.addPath(smoothPath(annotation.points))
            ctx.setStrokeColor(annotation.color.withAlphaComponent(0.38).cgColor)
            ctx.setLineWidth(annotation.effectiveLineWidth)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.strokePath()
        case .text:
            (annotation.text as NSString).draw(at: annotation.start, withAttributes: annotation.textAttributes)
        case .pixelate:
            drawPixelated(annotation, scene: scene, ctx: ctx)
        case .step:
            drawStep(annotation, ctx: ctx)
        }
    }

    static func drawStep(_ annotation: Annotation, ctx: CGContext) {
        let rect = annotation.bounds
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil))
        ctx.setFillColor(annotation.color.cgColor)
        ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        let rgb = annotation.color.usingColorSpace(.sRGB) ?? annotation.color
        let luminance = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
        let attributes: [NSAttributedString.Key: Any] = [
            .font: annotation.stepFont,
            .foregroundColor: luminance > 0.6 ? NSColor.black : NSColor.white
        ]
        let size = (annotation.text as NSString).size(withAttributes: attributes)
        (annotation.text as NSString).draw(
            at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
            withAttributes: attributes
        )
    }

    static func drawArrow(_ annotation: Annotation, ctx: CGContext) {
        let start = annotation.start
        let end = annotation.end
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0.5 else { return }
        let width = annotation.lineWidth * 1.2
        let ux = dx / length
        let uy = dy / length
        let headLength = min(max(width * 4.2, 14), length * 0.85)
        let headHalfWidth = headLength * 0.52
        let base = CGPoint(x: end.x - ux * headLength, y: end.y - uy * headLength)
        let left = CGPoint(x: base.x - uy * headHalfWidth, y: base.y + ux * headHalfWidth)
        let right = CGPoint(x: base.x + uy * headHalfWidth, y: base.y - ux * headHalfWidth)
        let notch = CGPoint(x: base.x + ux * headLength * 0.18, y: base.y + uy * headLength * 0.18)

        let shaft = CGMutablePath()
        shaft.move(to: start)
        shaft.addLine(to: notch)

        let head = CGMutablePath()
        head.move(to: end)
        head.addLine(to: left)
        head.addLine(to: notch)
        head.addLine(to: right)
        head.closeSubpath()

        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setStrokeColor(annotation.color.cgColor)
        ctx.setFillColor(annotation.color.cgColor)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(width)
        ctx.addPath(shaft)
        ctx.strokePath()
        ctx.addPath(head)
        ctx.setLineWidth(max(1, width * 0.35))
        ctx.drawPath(using: .fillStroke)
        ctx.endTransparencyLayer()
    }

    static func smoothPath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 1 {
            path.addLine(to: first)
            return path
        }
        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }
        for index in 1..<(points.count - 1) {
            let current = points[index]
            let next = points[index + 1]
            let mid = CGPoint(x: (current.x + next.x) / 2, y: (current.y + next.y) / 2)
            path.addQuadCurve(to: mid, control: current)
        }
        if let last = points.last {
            path.addLine(to: last)
        }
        return path
    }

    static func drawPixelated(_ annotation: Annotation, scene: Scene, ctx: CGContext) {
        let imageBounds = CGRect(origin: .zero, size: scene.imageSize)
        let rect = annotation.rect.intersection(imageBounds).integral
        guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { return }
        let ratioX = CGFloat(scene.image.width) / scene.imageSize.width
        let ratioY = CGFloat(scene.image.height) / scene.imageSize.height
        let source = CGRect(x: rect.minX * ratioX, y: rect.minY * ratioY, width: rect.width * ratioX, height: rect.height * ratioY)
        guard let crop = scene.image.cropping(to: source.integral) else { return }
        let block = max(6, 9 * scene.pixelScale)
        let smallWidth = max(1, Int(ceil(rect.width / block)))
        let smallHeight = max(1, Int(ceil(rect.height / block)))
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let small = CGContext(
            data: nil,
            width: smallWidth,
            height: smallHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        small.interpolationQuality = .medium
        small.draw(crop, in: CGRect(x: 0, y: 0, width: smallWidth, height: smallHeight))
        guard let pixels = small.makeImage() else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.clip(to: rect)
        drawImage(pixels, in: rect, ctx: ctx)
        ctx.restoreGState()
    }

    static func drawSelection(_ annotation: Annotation, scene: Scene, overlay: SelectionOverlay, ctx: CGContext) {
        let pixel = 1 / max(overlay.viewScale, 0.0001)
        let rect = annotation.bounds.insetBy(dx: -6 * pixel, dy: -6 * pixel)
        let path = CGPath(roundedRect: rect, cornerWidth: 4 * pixel, cornerHeight: 4 * pixel, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.5).cgColor)
        ctx.setLineWidth(3 * pixel)
        ctx.strokePath()
        ctx.addPath(path)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.5 * pixel)
        ctx.setLineDash(phase: 0, lengths: [5 * pixel, 4 * pixel])
        ctx.strokePath()
        ctx.restoreGState()
    }
}
