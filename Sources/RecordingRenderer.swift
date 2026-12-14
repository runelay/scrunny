import AppKit
import CoreImage
import CoreText

final class RenderPlan: @unchecked Sendable {
    let project: RecordingProject
    let layout: RecordingLayout
    let renderSize: CGSize
    let pixelScale: Double
    let timeMap: TimeMap
    let cursor: CursorTrack?
    let camera: CameraTrack
    let pills: [KeystrokePill]
    let showsWebcam: Bool
    let lut: ColorLUT?
    let bundle: URL?
    var highQuality = false
    var faces: FaceTrack?
    var webcamOffset = 0.0

    init(
        project: RecordingProject,
        layout: RecordingLayout,
        renderSize: CGSize,
        pixelScale: Double,
        timeMap: TimeMap,
        cursor: CursorTrack?,
        camera: CameraTrack,
        pills: [KeystrokePill],
        showsWebcam: Bool,
        lut: ColorLUT? = nil,
        bundle: URL? = nil
    ) {
        self.project = project
        self.layout = layout
        self.renderSize = renderSize
        self.pixelScale = pixelScale
        self.timeMap = timeMap
        self.cursor = cursor
        self.camera = camera
        self.pills = pills
        self.showsWebcam = showsWebcam
        self.lut = lut
        self.bundle = bundle
    }

    func resized(to size: CGSize) -> RenderPlan {
        var plan = RenderPlan(
            project: project, layout: layout, renderSize: size, pixelScale: pixelScale, timeMap: timeMap,
            cursor: cursor, camera: camera, pills: pills, showsWebcam: showsWebcam, lut: lut, bundle: bundle
        )
        plan.highQuality = highQuality
        plan.faces = faces
        plan.webcamOffset = webcamOffset
        return plan
    }

    var scale: Double { Double(renderSize.width) / max(1, Double(layout.canvas.width)) }
    var unit: Double { pixelScale * scale }
    var hasFrame: Bool { !project.frame.background.isNone }
    var cornerRadius: Double { hasFrame ? project.frame.cornerRadius * unit : 0 }

    var screenRectTopLeft: CGRect {
        let screen = layout.screen
        return CGRect(x: screen.minX * scale, y: screen.minY * scale, width: screen.width * scale, height: screen.height * scale)
    }

    var screenRect: CGRect {
        let rect = screenRectTopLeft
        return CGRect(x: rect.minX, y: renderSize.height - rect.maxY, width: rect.width, height: rect.height)
    }

    private var frameKey: String {
        let frame = project.frame
        let background = frame.background
        return "\(background.id)|\(background.hexColors)|\(background.imageFile ?? "")|\(frame.cornerRadius)|\(project.shadow)|\(project.wallpaper?.key ?? "")"
    }

    private var geometryKey: String {
        "\(renderSize.width)x\(renderSize.height)|\(layout.screen.minX),\(layout.screen.minY),\(layout.screen.width),\(layout.screen.height)|\(layout.canvas.width)x\(layout.canvas.height)"
    }

    func base() -> CIImage? {
        RecordingImageCache.large.image("base|\(frameKey)|\(geometryKey)") { RecordingRenderer.makeBase(self) }
    }

    func mask() -> CIImage? {
        guard cornerRadius > 0.5 else { return nil }
        return RecordingImageCache.large.image("mask|\(cornerRadius)|\(geometryKey)") { RecordingRenderer.makeMask(self) }
    }

    func webcamShape(size: CGSize) -> WebcamShapeImages? {
        let shape = project.webcam.shape
        let key = "\(shape.rawValue)|\(size.width)x\(size.height)"
        guard let mask = RecordingImageCache.small.image("webcam.mask|\(key)", make: {
            RecordingRenderer.makeWebcamMask(shape: shape, size: size)
        }), let shadow = RecordingImageCache.small.image("webcam.shadow|\(key)", make: {
            RecordingRenderer.makeWebcamShadow(shape: shape, size: size)
        }) else { return nil }
        return WebcamShapeImages(mask: mask, shadow: shadow, padding: RecordingRenderer.webcamShadowPadding(size))
    }

    func pill(_ text: String, height: Double) -> CIImage? {
        RecordingImageCache.small.image("pill|\(height)|\(text)") { RecordingRenderer.makePill(text, height: height) }
    }
}

struct WebcamShapeImages {
    let mask: CIImage
    let shadow: CIImage
    let padding: Double
}

final class RecordingImageCache: @unchecked Sendable {
    static let large = RecordingImageCache(limit: 4)
    static let small = RecordingImageCache(limit: 160)

    private let lock = NSLock()
    private let limit: Int
    private var images: [String: CIImage] = [:]
    private var order: [String] = []

    init(limit: Int) {
        self.limit = limit
    }

    func image(_ key: String, make: () -> CIImage?) -> CIImage? {
        lock.lock()
        if let hit = images[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        guard let made = make() else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if images[key] == nil {
            order.append(key)
        }
        images[key] = made
        while order.count > limit {
            images.removeValue(forKey: order.removeFirst())
        }
        return made
    }
}

enum MotionBlur {
    case zoom(center: CGPoint, amount: Double)
    case pan(radius: Double, angle: Double)

    static let threshold = 0.6
    static let zoomFactor = 40.0

    static func limit(_ size: CGSize) -> Double {
        24 * max(0.25, Double(min(size.width, size.height)) / 1080)
    }

    static func shutter(_ settings: MotionBlurSettings) -> Double {
        settings.enabled ? max(0, settings.amount) / 30 : 0
    }

    static let sampleSpacing = 3.0
    static let sampleCap = 16

    static func travel(_ a: CGAffineTransform, _ b: CGAffineTransform, in bounds: CGRect) -> Double {
        [CGPoint(x: bounds.minX, y: bounds.minY), CGPoint(x: bounds.maxX, y: bounds.minY), CGPoint(x: bounds.minX, y: bounds.maxY), CGPoint(x: bounds.maxX, y: bounds.maxY)]
            .map { point -> Double in
                let from = point.applying(a)
                let to = point.applying(b)
                return hypot(Double(to.x - from.x), Double(to.y - from.y))
            }
            .max() ?? 0
    }

    static func weighted(_ image: CIImage, _ weight: Double) -> CIImage {
        image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: weight, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: weight, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: weight, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: weight)
        ])
    }

    static func camera(_ velocity: CameraVelocity, camera: CameraFrame, plan: RenderPlan, limit override: Double? = nil) -> MotionBlur? {
        let shutter = shutter(plan.project.motionBlur)
        guard shutter > 0 else { return nil }
        let size = plan.renderSize
        let limit = override ?? limit(size)
        let width = Double(size.width)
        let height = Double(size.height)
        let panX = velocity.x * plan.scale * camera.scale
        let panY = -velocity.y * plan.scale * camera.scale
        if abs(velocity.scale) > 0.02 {
            let focus = CGPoint(x: width / 2 + panX / velocity.scale, y: height / 2 + panY / velocity.scale)
            if hypot(Double(focus.x) - width / 2, Double(focus.y) - height / 2) < hypot(width, height) * 1.5 {
                let reach = [CGPoint(x: 0, y: 0), CGPoint(x: width, y: 0), CGPoint(x: 0, y: height), CGPoint(x: width, y: height)]
                    .map { hypot(Double($0.x - focus.x), Double($0.y - focus.y)) }
                    .max() ?? 1
                let streak = min(limit, abs(velocity.scale) * shutter * reach)
                guard streak >= threshold, reach > 1 else { return nil }
                return .zoom(center: focus, amount: zoomFactor * streak / reach)
            }
        }
        let radius = min(limit, hypot(panX, panY) * shutter / 2)
        guard radius >= threshold else { return nil }
        return .pan(radius: radius, angle: atan2(panY, panX))
    }

    static func cursor(_ velocity: CGVector, rect: CGRect, zoom: Double, plan: RenderPlan) -> MotionBlur? {
        let shutter = shutter(plan.project.motionBlur)
        guard shutter > 0 else { return nil }
        let dx = Double(velocity.dx) * Double(rect.width) * zoom
        let dy = -Double(velocity.dy) * Double(rect.height) * zoom
        let radius = min(limit(plan.renderSize), hypot(dx, dy) * shutter / 2)
        guard radius >= threshold else { return nil }
        return .pan(radius: radius, angle: atan2(dy, dx))
    }

    func apply(to image: CIImage) -> CIImage {
        switch self {
        case .zoom(let center, let amount):
            return image.applyingFilter("CIZoomBlur", parameters: ["inputCenter": CIVector(cgPoint: center), "inputAmount": amount])
        case .pan(let radius, let angle):
            return image.applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: radius, kCIInputAngleKey: angle])
        }
    }
}

enum RecordingRenderer {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func render(time: Double, rate: Double = 1, screen: CIImage?, webcam: CIImage?, plan: RenderPlan) -> CIImage {
        let size = plan.renderSize
        let bounds = CGRect(origin: .zero, size: size)
        let camera = plan.camera.frame(at: time)
        let view = cameraTransform(camera, plan: plan)
        let base = plan.base() ?? CIImage(color: .black).cropped(to: bounds)
        let velocity = plan.camera.velocity(at: time)
        let output = CameraVelocity(scale: velocity.scale * rate, x: velocity.x * rate, y: velocity.y * rate)
        let scene = { (frame: CameraFrame, transform: CGAffineTransform, blur: MotionBlur?) -> CIImage in
            var layer = base.transformed(by: transform)
            if let screen {
                layer = screenLayer(screen, time: time, plan: plan, view: transform, zoom: frame.scale, blur: blur).composited(over: layer)
            }
            if plan.project.cursor.visible, let cursor = plan.cursor, let pointer = cursorLayer(cursor, time: time, rate: rate, plan: plan, view: transform, zoom: frame.scale) {
                layer = pointer.composited(over: layer)
            }
            return layer.cropped(to: bounds)
        }
        var image: CIImage
        let settings = plan.project.motionBlur
        let shutter = MotionBlur.shutter(settings) * rate
        let opening = plan.camera.frame(at: time - shutter / 2)
        let closing = plan.camera.frame(at: time + shutter / 2)
        let travel = settings.cinematic && shutter > 0 && screen != nil
            ? MotionBlur.travel(cameraTransform(opening, plan: plan), cameraTransform(closing, plan: plan), in: bounds)
            : 0
        if travel >= MotionBlur.threshold {
            let count = min(MotionBlur.sampleCap, max(2, Int((travel / MotionBlur.sampleSpacing).rounded(.up))))
            let weight = 1 / Double(count)
            var sum: CIImage?
            for index in 0..<count {
                let at = time + shutter * ((Double(index) + 0.5) / Double(count) - 0.5)
                let frame = plan.camera.frame(at: at)
                let sample = MotionBlur.weighted(scene(frame, cameraTransform(frame, plan: plan), nil), weight)
                sum = sum.map { sample.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: $0]) } ?? sample
            }
            image = (sum ?? scene(camera, view, nil)).cropped(to: bounds)
            let gap = travel / Double(count)
            if gap > 1.5, let fill = MotionBlur.camera(output, camera: camera, plan: plan, limit: gap * 0.6) {
                image = fill.apply(to: image.clampedToExtent()).cropped(to: bounds)
            }
        } else {
            let blur = settings.cinematic ? nil : MotionBlur.camera(output, camera: camera, plan: plan)
            image = scene(camera, view, blur)
        }
        let loupe = plan.camera.loupe(at: time)
        if loupe.amount > LoupeRenderer.threshold {
            image = LoupeRenderer.apply(loupe, to: image, renderSize: size, scale: plan.scale)
        }
        if plan.showsWebcam, let webcam, let layer = webcamLayer(webcam, time: time, plan: plan, camera: camera) {
            image = layer.composited(over: image)
        }
        if plan.project.showsKeystrokes, let pill = KeystrokePlanner.active(plan.pills, at: time), let layer = pillLayer(pill, time: time, plan: plan) {
            image = layer.composited(over: image)
        }
        return image.composited(over: CIImage(color: .black)).cropped(to: bounds)
    }

    static func cameraTransform(_ camera: CameraFrame, plan: RenderPlan) -> CGAffineTransform {
        guard camera.scale > 1.0001 else { return .identity }
        let size = plan.renderSize
        let x = camera.x * plan.scale
        let y = Double(size.height) - camera.y * plan.scale
        return CGAffineTransform(translationX: -x, y: -y)
            .concatenating(CGAffineTransform(scaleX: camera.scale, y: camera.scale))
            .concatenating(CGAffineTransform(translationX: size.width / 2, y: size.height / 2))
    }

    private static func screenLayer(_ screen: CIImage, time: Double, plan: RenderPlan, view: CGAffineTransform, zoom: Double, blur: MotionBlur?) -> CIImage {
        let rect = plan.screenRect
        guard screen.extent.width > 0, screen.extent.height > 0, !screen.extent.isInfinite else { return CIImage.empty() }
        let covered = plan.project.masks.isEmpty ? screen : StageRenderer.masked(screen, masks: plan.project.masks, time: time)
        let screen = plan.project.screenCrop.map { covered.cropped(to: $0.rect(in: covered.extent)) } ?? covered
        let extent = screen.extent
        guard extent.width > 0, extent.height > 0 else { return CIImage.empty() }
        let fit = CGAffineTransform(translationX: -extent.minX, y: -extent.minY)
            .concatenating(CGAffineTransform(scaleX: rect.width / extent.width, y: rect.height / extent.height))
            .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY))
        let downsamples = Double(rect.width / extent.width) * zoom < 0.999
        var layer = screen.transformed(by: fit.concatenating(view), highQualityDownsample: downsamples)
        let visible = rect.applying(view).intersection(CGRect(origin: .zero, size: plan.renderSize))
        if let blur, !visible.isEmpty {
            let clip = layer.cropped(to: visible)
            layer = blur.apply(to: clip.clampedToExtent()).cropped(to: visible)
        }
        if let mask = plan.mask() {
            layer = layer.applyingFilter("CIBlendWithAlphaMask", parameters: [
                kCIInputBackgroundImageKey: CIImage.empty(),
                kCIInputMaskImageKey: mask.transformed(by: view)
            ])
        }
        return layer.cropped(to: rect.applying(view))
    }

    private static func cursorLayer(_ cursor: CursorTrack, time: Double, rate: Double, plan: RenderPlan, view: CGAffineTransform, zoom: Double) -> CIImage? {
        let settings = plan.project.cursor
        let rect = plan.screenRect
        let unit = plan.unit
        var layer = CIImage.empty()
        if settings.clickEffect {
            for ripple in cursor.ripples(at: time) {
                guard let ring = CursorGlyphs.ring else { break }
                let eased = 1 - pow(1 - ripple.progress, 3)
                let radius = (9 + 17 * eased) * max(1, settings.size * 0.75) * unit
                let scale = radius / CursorGlyphs.ringRadius
                let center = CGPoint(x: rect.minX + ripple.point.x * rect.width, y: rect.maxY - ripple.point.y * rect.height)
                let half = Double(ring.extent.width) / 2
                let place = CGAffineTransform(translationX: -half, y: -half)
                    .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                    .concatenating(CGAffineTransform(translationX: center.x, y: center.y))
                let image = faded(ring.transformed(by: place.concatenating(view), highQualityDownsample: true), 0.7 * (1 - ripple.progress))
                layer = image.composited(over: layer)
            }
        }
        let visibility = cursor.visibility(at: time, idleDelay: settings.hidesWhenIdle ? settings.idleDelay : nil)
        var point = cursor.position(at: time, smooth: settings.smooth)
        if settings.loops, let first = plan.timeMap.pieces.first?.start, let last = plan.timeMap.pieces.last?.end, last > first {
            let window = min(0.8, (last - first) / 4)
            let amount = min(1, max(0, (time - (last - window)) / window))
            let eased = amount * amount * (3 - 2 * amount)
            let origin = cursor.position(at: first, smooth: settings.smooth)
            point = CGPoint(x: point.x + (origin.x - point.x) * eased, y: point.y + (origin.y - point.y) * eased)
        }
        let inside = point.x >= -0.01 && point.x <= 1.01 && point.y >= -0.01 && point.y <= 1.01
        if visibility > 0.001, inside, let glyph = CursorGlyphs.glyph(for: settings.alwaysPointer ? .arrow : cursor.kind(at: time), style: settings.style) {
            let press = settings.clickEffect ? cursor.pressScale(at: time) : 1
            let scale = unit * settings.size * press / CursorGlyphs.pixelsPerPoint
            let location = CGPoint(x: rect.minX + point.x * rect.width, y: rect.maxY - point.y * rect.height)
            let place = CGAffineTransform(translationX: -glyph.hotspot.x, y: -glyph.hotspot.y)
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: location.x, y: location.y))
            var image = faded(glyph.image.transformed(by: place.concatenating(view), highQualityDownsample: true), visibility)
            let velocity = cursor.velocity(at: time, smooth: settings.smooth)
            if let blur = MotionBlur.cursor(CGVector(dx: velocity.dx * rate, dy: velocity.dy * rate), rect: rect, zoom: zoom, plan: plan) {
                image = blur.apply(to: image)
            }
            layer = image.composited(over: layer)
        }
        guard !layer.extent.isEmpty else { return nil }
        return layer.cropped(to: rect.applying(view))
    }

    private static func webcamLayer(_ frame: CIImage, time: Double, plan: RenderPlan, camera: CameraFrame) -> CIImage? {
        let settings = plan.project.webcam
        guard frame.extent.width > 1, frame.extent.height > 1, !frame.extent.isInfinite else { return nil }
        let full = frame.extent
        let frame = settings.crop.map { frame.cropped(to: $0.rect(in: frame.extent)) } ?? frame
        let extent = frame.extent
        guard extent.width > 1, extent.height > 1 else { return nil }
        let size = plan.renderSize
        let short = Double(min(size.width, size.height))
        let box = settings.shape.box((short * settings.size.fraction).rounded())
        let progress = min(1, max(0, camera.scale - 1))
        let shrink = settings.shrinksOnZoom ? 1 - 0.25 * progress : 1
        let width = Double(box.width) * shrink
        let height = Double(box.height) * shrink
        let margin = short * 0.035
        let origin: CGPoint
        switch settings.corner {
        case .bottomRight: origin = CGPoint(x: Double(size.width) - margin - width, y: margin)
        case .bottomLeft: origin = CGPoint(x: margin, y: margin)
        case .topRight: origin = CGPoint(x: Double(size.width) - margin - width, y: Double(size.height) - margin - height)
        case .topLeft: origin = CGPoint(x: margin, y: Double(size.height) - margin - height)
        }
        let aspect = Double(box.width / box.height)
        var cropWidth = Double(extent.width)
        var cropHeight = Double(extent.height)
        if cropWidth / cropHeight > aspect {
            cropWidth = cropHeight * aspect
        } else {
            cropHeight = cropWidth / aspect
        }
        var center = CGPoint(x: extent.midX, y: extent.midY)
        if settings.tracksFace, let face = plan.faces?.point(at: time - plan.webcamOffset) {
            cropWidth /= FaceTrack.zoom
            cropHeight /= FaceTrack.zoom
            let wanted = CGPoint(x: full.minX + face.x * full.width, y: full.minY + face.y * full.height)
            center = CGPoint(
                x: min(max(wanted.x, extent.minX + cropWidth / 2), extent.maxX - cropWidth / 2),
                y: min(max(wanted.y, extent.minY + cropHeight / 2), extent.maxY - cropHeight / 2)
            )
        }
        let crop = CGRect(x: Double(center.x) - cropWidth / 2, y: Double(center.y) - cropHeight / 2, width: cropWidth, height: cropHeight)
        var transform = CGAffineTransform(translationX: -crop.minX, y: -crop.minY)
        if settings.mirrored {
            transform = transform
                .concatenating(CGAffineTransform(scaleX: -1, y: 1))
                .concatenating(CGAffineTransform(translationX: cropWidth, y: 0))
        }
        transform = transform
            .concatenating(CGAffineTransform(scaleX: width / cropWidth, y: height / cropHeight))
            .concatenating(CGAffineTransform(translationX: origin.x, y: origin.y))
        let graded = ColorGradeRenderer.apply(settings.grade, lut: plan.lut, to: frame.cropped(to: crop), time: time, accurate: plan.highQuality)
        var hidden = 0.0
        var filled = 0.0
        for block in plan.project.layouts {
            let amount = block.amount(at: time)
            if block.mode == .cameraFull {
                filled = max(filled, amount)
            } else {
                hidden = max(hidden, amount)
            }
        }
        let bubbleOpacity = 1 - max(hidden, filled)
        var cover: CIImage?
        if filled > 0.001 {
            let canvas = CGRect(origin: .zero, size: size)
            let fill = max(canvas.width / extent.width, canvas.height / extent.height) * (1.06 - 0.06 * filled)
            var place = CGAffineTransform(translationX: -extent.midX, y: -extent.midY)
            place = place.concatenating(CGAffineTransform(scaleX: settings.mirrored ? -fill : fill, y: fill))
            place = place.concatenating(CGAffineTransform(translationX: canvas.midX, y: canvas.midY))
            let whole = ColorGradeRenderer.apply(settings.grade, lut: plan.lut, to: frame, time: time, accurate: plan.highQuality)
            cover = faded(whole.transformed(by: place, highQualityDownsample: true).cropped(to: canvas), filled)
        }
        guard bubbleOpacity > 0.001 else { return cover }
        let video = graded.transformed(by: transform, highQualityDownsample: true)
        guard let shape = plan.webcamShape(size: box) else {
            let bubble = faded(video, bubbleOpacity)
            return cover.map { bubble.composited(over: $0) } ?? bubble
        }
        let place = CGAffineTransform(scaleX: shrink, y: shrink)
            .concatenating(CGAffineTransform(translationX: origin.x, y: origin.y))
        let masked = video.applyingFilter("CIBlendWithAlphaMask", parameters: [
            kCIInputBackgroundImageKey: CIImage.empty(),
            kCIInputMaskImageKey: shape.mask.transformed(by: place)
        ])
        let shadow = shape.shadow.transformed(by: CGAffineTransform(translationX: -shape.padding, y: -shape.padding).concatenating(place))
        let bubble = faded(masked.composited(over: shadow), bubbleOpacity)
        return cover.map { bubble.composited(over: $0) } ?? bubble
    }

    private static func pillLayer(_ pill: KeystrokePill, time: Double, plan: RenderPlan) -> CIImage? {
        let size = plan.renderSize
        let short = Double(min(size.width, size.height))
        let height = max(16, (short * 0.058).rounded())
        guard let image = plan.pill(pill.text, height: height) else { return nil }
        let x = ((Double(size.width) - Double(image.extent.width)) / 2).rounded()
        let y = (short * 0.06).rounded()
        return faded(image.transformed(by: CGAffineTransform(translationX: x, y: y)), pill.opacity(at: time))
    }

    static func faded(_ image: CIImage, _ alpha: Double) -> CIImage {
        guard alpha < 0.999 else { return image }
        return image.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(max(0, alpha)))])
    }

    static func bitmap(width: Int, height: Int, flipped: Bool, draw: (CGContext) -> Void) -> CGImage? {
        guard width > 0, height > 0, width * height < 80_000_000, let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        if flipped {
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
        }
        draw(context)
        return context.makeImage()
    }

    static func makeBase(_ plan: RenderPlan) -> CIImage? {
        let size = plan.renderSize
        let frame = plan.project.frame
        let image = bitmap(width: Int(size.width), height: Int(size.height), flipped: true) { context in
            let bounds = CGRect(origin: .zero, size: size)
            guard plan.hasFrame else {
                context.setFillColor(CGColor(gray: 0, alpha: 1))
                context.fill(bounds)
                return
            }
            context.interpolationQuality = .high
            let maxPixel = max(size.width, size.height) <= 2048 ? 2048 : 3840
            let drawn = plan.project.wallpaper.map {
                WallpaperArt.draw($0, bundle: plan.bundle, in: bounds, context: context, maxPixel: maxPixel)
            } ?? false
            if !drawn {
                Renderer.drawBackground(frame.background, in: bounds, ctx: context, maxPixel: maxPixel)
            }
            let rect = plan.screenRectTopLeft
            let radius = plan.cornerRadius
            let path = CGPath(
                roundedRect: rect,
                cornerWidth: min(radius, Double(rect.width) / 2),
                cornerHeight: min(radius, Double(rect.height) / 2),
                transform: nil
            )
            let shadow = plan.project.shadow
            context.saveGState()
            if shadow > 0.001 {
                context.setShadow(
                    offset: CGSize(width: 0, height: -14 * plan.unit * shadow),
                    blur: 48 * plan.unit * max(shadow, 0.3),
                    color: CGColor(gray: 0, alpha: 0.5 * shadow)
                )
            }
            context.addPath(path)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fillPath()
            context.restoreGState()
        }
        return image.map { CIImage(cgImage: $0) }
    }

    static func makeMask(_ plan: RenderPlan) -> CIImage? {
        let size = plan.renderSize
        let image = bitmap(width: Int(size.width), height: Int(size.height), flipped: true) { context in
            let rect = plan.screenRectTopLeft
            let radius = plan.cornerRadius
            context.addPath(CGPath(
                roundedRect: rect,
                cornerWidth: min(radius, Double(rect.width) / 2),
                cornerHeight: min(radius, Double(rect.height) / 2),
                transform: nil
            ))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fillPath()
        }
        return image.map { CIImage(cgImage: $0) }
    }

    static func webcamShadowPadding(_ size: CGSize) -> Double {
        (Double(min(size.width, size.height)) * 0.16).rounded()
    }

    private static func webcamPath(shape: WebcamShape, rect: CGRect) -> CGPath {
        guard shape != .circle else { return CGPath(ellipseIn: rect, transform: nil) }
        let radius = shape.cornerRadius(for: rect.size)
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    static func makeWebcamMask(shape: WebcamShape, size: CGSize) -> CIImage? {
        let width = Int(size.width)
        let height = Int(size.height)
        let image = bitmap(width: width, height: height, flipped: false) { context in
            context.addPath(webcamPath(shape: shape, rect: CGRect(x: 0, y: 0, width: width, height: height)))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fillPath()
        }
        return image.map { CIImage(cgImage: $0) }
    }

    static func makeWebcamShadow(shape: WebcamShape, size: CGSize) -> CIImage? {
        let padding = webcamShadowPadding(size)
        let short = Double(min(size.width, size.height))
        let image = bitmap(width: Int(Double(size.width) + padding * 2), height: Int(Double(size.height) + padding * 2), flipped: false) { context in
            context.setShadow(
                offset: CGSize(width: 0, height: -short * 0.03),
                blur: short * 0.09,
                color: CGColor(gray: 0, alpha: 0.38)
            )
            context.addPath(webcamPath(shape: shape, rect: CGRect(x: padding, y: padding, width: Double(size.width), height: Double(size.height))))
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fillPath()
        }
        return image.map { CIImage(cgImage: $0) }
    }

    static func makePill(_ text: String, height: Double) -> CIImage? {
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, height * 0.46, nil)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, height * 0.46, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let textWidth = Double(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        let padding = height * 0.48
        let width = Int((textWidth + padding * 2).rounded(.up))
        let image = bitmap(width: max(Int(height), width), height: Int(height), flipped: false) { context in
            let bounds = CGRect(x: 0, y: 0, width: Double(max(Int(height), width)), height: height)
            context.addPath(CGPath(roundedRect: bounds, cornerWidth: height / 2, cornerHeight: height / 2, transform: nil))
            context.setFillColor(CGColor(red: 0.07, green: 0.075, blue: 0.09, alpha: 0.86))
            context.fillPath()
            let baseline = (height - Double(ascent + descent)) / 2 + Double(descent)
            context.textPosition = CGPoint(x: (Double(bounds.width) - textWidth) / 2, y: baseline)
            CTLineDraw(line, context)
        }
        return image.map { CIImage(cgImage: $0) }
    }
}

struct CursorGlyph {
    let image: CIImage
    let hotspot: CGPoint
}

enum CursorGlyphs {
    static let pixelsPerPoint = 8.0
    static let ringRadius = 60.0

    static let arrow = make(width: 19, height: 26, hotspot: CGPoint(x: 3.5, y: 3), draw: drawArrow)
    static let ibeam = make(width: 14, height: 24, hotspot: CGPoint(x: 7, y: 12), draw: drawIBeam)
    static let hand = make(width: 23, height: 26, hotspot: CGPoint(x: 9.55, y: 2.4)) { drawHand($0, pointing: true) }
    static let grab = make(width: 23, height: 26, hotspot: CGPoint(x: 12, y: 14)) { drawHand($0, pointing: false) }
    static let crosshair = make(width: 22, height: 22, hotspot: CGPoint(x: 11, y: 11), draw: drawCrosshair)
    static let resizeHorizontal = make(width: 26, height: 16, hotspot: CGPoint(x: 13, y: 8)) { drawResize($0, vertical: false) }
    static let resizeVertical = make(width: 16, height: 26, hotspot: CGPoint(x: 8, y: 13)) { drawResize($0, vertical: true) }
    static let ring: CIImage? = {
        let side = 160
        let image = RecordingRenderer.bitmap(width: side, height: side, flipped: false) { context in
            context.setShadow(offset: .zero, blur: 8, color: CGColor(gray: 0, alpha: 0.35))
            context.addEllipse(in: CGRect(x: 80 - ringRadius, y: 80 - ringRadius, width: ringRadius * 2, height: ringRadius * 2))
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
            context.setLineWidth(7)
            context.strokePath()
        }
        return image.map { CIImage(cgImage: $0) }
    }()

    static func glyph(for kind: CursorKind) -> CursorGlyph? {
        switch kind {
        case .arrow, .other: return arrow
        case .ibeam: return ibeam ?? arrow
        case .pointingHand: return hand ?? arrow
        case .openHand, .closedHand: return grab ?? arrow
        case .crosshair: return crosshair ?? arrow
        case .resizeLeftRight: return resizeHorizontal ?? arrow
        case .resizeUpDown: return resizeVertical ?? arrow
        }
    }

    static func make(width: Double, height: Double, hotspot: CGPoint, draw: (CGContext) -> Void) -> CursorGlyph? {
        let scale = pixelsPerPoint
        let image = RecordingRenderer.bitmap(width: Int(width * scale), height: Int(height * scale), flipped: true) { context in
            context.scaleBy(x: scale, y: scale)
            context.setShadow(offset: CGSize(width: 0, height: -1.1 * scale), blur: 2.6 * scale, color: CGColor(gray: 0, alpha: 0.34))
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            draw(context)
            context.endTransparencyLayer()
        }
        guard let image else { return nil }
        return CursorGlyph(image: CIImage(cgImage: image), hotspot: CGPoint(x: hotspot.x * scale, y: (height - hotspot.y) * scale))
    }

    private static let white = CGColor(gray: 1, alpha: 1)
    private static let black = CGColor(gray: 0, alpha: 1)

    static func outlined(_ context: CGContext, _ path: CGPath, outline: CGColor, width: Double, fill: CGColor) {
        context.addPath(path)
        context.setLineJoin(.round)
        context.setLineWidth(width)
        context.setStrokeColor(outline)
        context.strokePath()
        context.addPath(path)
        context.setFillColor(fill)
        context.fillPath()
    }

    static func polygon(_ points: [(Double, Double)], dx: Double = 0, dy: Double = 0) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0 + dx, y: $0.1 + dy) })
        path.closeSubpath()
        return path
    }

    private static func drawArrow(_ context: CGContext) {
        let points: [(Double, Double)] = [(0, 0), (0, 15.6), (3.7, 12.2), (6.1, 17.7), (8.4, 16.7), (6.05, 11.3), (11.1, 11.3)]
        outlined(context, polygon(points, dx: 3.5, dy: 3), outline: white, width: 2.4, fill: black)
    }

    private static func strokeLines(_ context: CGContext, _ path: CGPath, outline: Double, inner: Double) {
        context.setLineCap(.round)
        context.addPath(path)
        context.setLineWidth(outline)
        context.setStrokeColor(white)
        context.strokePath()
        context.addPath(path)
        context.setLineWidth(inner)
        context.setStrokeColor(black)
        context.strokePath()
    }

    private static func drawIBeam(_ context: CGContext) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 4.4, y: 3.4))
        path.addLine(to: CGPoint(x: 9.6, y: 3.4))
        path.move(to: CGPoint(x: 4.4, y: 20.6))
        path.addLine(to: CGPoint(x: 9.6, y: 20.6))
        path.move(to: CGPoint(x: 7, y: 3.4))
        path.addLine(to: CGPoint(x: 7, y: 20.6))
        strokeLines(context, path, outline: 3.4, inner: 1.4)
    }

    private static func drawCrosshair(_ context: CGContext) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 11, y: 3))
        path.addLine(to: CGPoint(x: 11, y: 19))
        path.move(to: CGPoint(x: 3, y: 11))
        path.addLine(to: CGPoint(x: 19, y: 11))
        strokeLines(context, path, outline: 3.2, inner: 1.2)
    }

    private static func drawResize(_ context: CGContext, vertical: Bool) {
        let points: [(Double, Double)] = [
            (2.5, 8), (7.5, 3.5), (7.5, 6.3), (18.5, 6.3), (18.5, 3.5),
            (23.5, 8), (18.5, 12.5), (18.5, 9.7), (7.5, 9.7), (7.5, 12.5)
        ]
        outlined(context, polygon(vertical ? points.map { ($0.1, $0.0) } : points), outline: white, width: 2.2, fill: black)
    }

    private static func drawHand(_ context: CGContext, pointing: Bool) {
        let rounded = { (x: Double, y: Double, width: Double, height: Double, radius: Double) -> CGPath in
            CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        let thumbLine = CGMutablePath()
        thumbLine.move(to: CGPoint(x: 4.2, y: 13.8))
        thumbLine.addLine(to: CGPoint(x: 7.8, y: 18))
        let shapes: [CGPath] = [
            pointing ? rounded(8, 2, 3.1, 12, 1.55) : rounded(8, 8, 3.1, 7.5, 1.55),
            rounded(11.1, 8.4, 2.9, 7, 1.45),
            rounded(14, 9, 2.8, 6.5, 1.4),
            rounded(16.8, 10.2, 2.5, 5.2, 1.25),
            rounded(6.2, 11, 13.1, 11.5, 4),
            thumbLine.copy(strokingWithWidth: 3, lineCap: .round, lineJoin: .round, miterLimit: 1)
        ]
        context.setLineJoin(.round)
        context.setLineWidth(2)
        context.setStrokeColor(black)
        for shape in shapes {
            context.addPath(shape)
            context.strokePath()
        }
        context.setFillColor(white)
        for shape in shapes {
            context.addPath(shape)
            context.fillPath()
        }
        let gaps = CGMutablePath()
        gaps.move(to: CGPoint(x: 11.1, y: 11.4))
        gaps.addLine(to: CGPoint(x: 11.1, y: 13.8))
        gaps.move(to: CGPoint(x: 14, y: 11.8))
        gaps.addLine(to: CGPoint(x: 14, y: 14))
        gaps.move(to: CGPoint(x: 16.8, y: 12.4))
        gaps.addLine(to: CGPoint(x: 16.8, y: 14.4))
        context.addPath(gaps)
        context.setLineCap(.round)
        context.setLineWidth(0.7)
        context.setStrokeColor(black)
        context.strokePath()
    }
}
