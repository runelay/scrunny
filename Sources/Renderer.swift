import AppKit

struct Scene {
    let image: CGImage
    let pixelScale: CGFloat
    let background: BackgroundStyle
    let paddingPoints: CGFloat
    let cornerRadiusPoints: CGFloat
    let annotations: [Annotation]
    let imageSize: CGSize

    init(
        image: CGImage,
        imageSize: CGSize,
        pixelScale: CGFloat,
        background: BackgroundStyle,
        paddingPoints: CGFloat,
        cornerRadiusPoints: CGFloat,
        annotations: [Annotation]
    ) {
        self.image = image
        self.imageSize = imageSize
        self.pixelScale = pixelScale
        self.background = background
        self.paddingPoints = paddingPoints
        self.cornerRadiusPoints = cornerRadiusPoints
        self.annotations = annotations
    }

    init(image: CGImage, imageSize: CGSize, metadata: CaptureMetadata) {
        self.init(
            image: image,
            imageSize: imageSize,
            pixelScale: CGFloat(metadata.pixelScale),
            background: metadata.frame.background,
            paddingPoints: CGFloat(metadata.frame.padding),
            cornerRadiusPoints: CGFloat(metadata.frame.cornerRadius),
            annotations: metadata.annotations
        )
    }

    var padding: CGFloat {
        background.isNone ? 0 : round(paddingPoints * pixelScale)
    }

    var cornerRadius: CGFloat {
        background.isNone ? 0 : cornerRadiusPoints * pixelScale
    }

    var canvasSize: CGSize {
        CGSize(width: imageSize.width + padding * 2, height: imageSize.height + padding * 2)
    }

    var imageRect: CGRect {
        CGRect(origin: CGPoint(x: padding, y: padding), size: imageSize)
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
        let imageRect = scene.imageRect
        let imagePath = CGPath(
            roundedRect: imageRect,
            cornerWidth: min(scene.cornerRadius, imageRect.width / 2),
            cornerHeight: min(scene.cornerRadius, imageRect.height / 2),
            transform: nil
        )

        if !scene.background.isNone {
            ctx.saveGState()
            ctx.clip(to: canvasRect)
            drawBackground(scene.background, in: canvasRect, ctx: ctx)
            ctx.restoreGState()

            ctx.saveGState()
            let unit = scene.pixelScale * shadowScale
            ctx.setShadow(
                offset: CGSize(width: 0, height: -8 * unit),
                blur: 32 * unit,
                color: NSColor.black.withAlphaComponent(0.17).cgColor
            )
            ctx.addPath(imagePath)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }

        ctx.saveGState()
        ctx.addPath(imagePath)
        ctx.clip()
        drawImage(scene.image, in: imageRect, ctx: ctx)
        ctx.restoreGState()
    }

    static func drawAnnotations(_ scene: Scene, in ctx: CGContext, shadowScale: CGFloat, overlay: SelectionOverlay?) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        defer { NSGraphicsContext.restoreGraphicsState() }
        ctx.saveGState()
        ctx.translateBy(x: scene.padding, y: scene.padding)
        for annotation in scene.annotations {
            drawAnnotation(annotation, scene: scene, ctx: ctx, shadowScale: shadowScale)
        }
        if let overlay, let id = overlay.selectedID, let selected = scene.annotations.first(where: { $0.id == id }) {
            drawSelection(selected, scene: scene, overlay: overlay, ctx: ctx)
        }
        ctx.restoreGState()
    }

    static func drawBackground(_ background: BackgroundStyle, in rect: CGRect, ctx: CGContext) {
        if let file = background.imageFile, let image = BackgroundImages.image(named: file) {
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
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = NSSize(width: scene.canvasSize.width / scene.pixelScale, height: scene.canvasSize.height / scene.pixelScale)
        return rep.representation(using: .png, properties: [:])
    }

    static func renderImage(_ scene: Scene, scale: CGFloat = 1, shadowScale: CGFloat? = nil, matte: CGColor? = nil, baseOnly: Bool = false) -> CGImage? {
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
        }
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
