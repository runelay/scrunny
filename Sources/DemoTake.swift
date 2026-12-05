#if DEMO
import AVFoundation
import AppKit

@MainActor
final class DemoEvents {
    private(set) var events: [RecordingEvent] = []
    private(set) var time = 0.0
    private(set) var point: CGPoint
    private var kind = "arrow"

    init(at point: CGPoint) {
        self.point = point
        sample()
    }

    private func sample() {
        events.append(RecordingEvent(t: time, type: "move", x: Double(point.x), y: Double(point.y), cursor: kind))
    }

    func cursor(_ name: String) {
        kind = name
        sample()
    }

    func move(to target: CGPoint, _ duration: Double, wobble: CGFloat = 0) {
        let start = point
        let steps = max(1, Int((duration * 60).rounded()))
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            let eased = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
            let shake = wobble * CGFloat(sin(.pi * t))
            let phase = Double(events.count)
            point = CGPoint(
                x: start.x + (target.x - start.x) * CGFloat(eased) + shake * CGFloat(sin(phase * 1.9) * 0.6 + sin(phase * 0.7)),
                y: start.y + (target.y - start.y) * CGFloat(eased) + shake * CGFloat(cos(phase * 2.3) * 0.6 + cos(phase * 0.5))
            )
            time += duration / Double(steps)
            sample()
        }
        point = target
    }

    func wait(_ seconds: Double) {
        time += seconds
    }

    @discardableResult
    func click() -> Double {
        let at = time
        events.append(RecordingEvent(t: at, type: "down", x: Double(point.x), y: Double(point.y), button: "left"))
        time += 0.09
        events.append(RecordingEvent(t: time, type: "up", x: Double(point.x), y: Double(point.y), button: "left"))
        return at
    }

    @discardableResult
    func type(_ text: String, every interval: Double) -> [Double] {
        var times: [Double] = []
        for character in text {
            let key = character == " " ? "␣" : String(character).uppercased()
            events.append(RecordingEvent(t: time, type: "keytime"))
            events.append(RecordingEvent(t: time, type: "key", keys: key, key: key, modifiers: []))
            times.append(time)
            time += interval
        }
        return times
    }

    @discardableResult
    func press(_ keys: String, key: String, modifiers: [String]) -> Double {
        let at = time
        events.append(RecordingEvent(t: at, type: "keytime"))
        events.append(RecordingEvent(t: at, type: "key", keys: keys, key: key, modifiers: modifiers))
        time += 0.12
        return at
    }
}

struct DemoTake {
    let size: CGSize
    let duration: Double
    let events: [RecordingEvent]
    var hasWebcam = false
    let draw: @MainActor (CGContext, Double) -> Void

    static let faceSize = CGSize(width: 320, height: 240)

    @MainActor
    func image(at time: Double) -> CGImage {
        Self.render(size: size, scale: 2) { draw($0, time) }
    }

    @MainActor
    static func render(size: CGSize, scale: CGFloat, draw: (CGContext) -> Void) -> CGImage {
        let ctx = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.translateBy(x: 0, y: size.height * scale)
        ctx.scaleBy(x: scale, y: -scale)
        draw(ctx)
        return ctx.makeImage()!
    }

    @MainActor
    func store(project: RecordingProject, temporary: URL) async -> URL? {
        let files = FileManager.default
        let bundle = temporary.appendingPathComponent("\(UUID().uuidString).\(LibraryDisk.recordingExtension)", isDirectory: true)
        try? files.createDirectory(at: bundle, withIntermediateDirectories: true)
        await Self.writeMovie(to: LibraryDisk.video(in: bundle), size: size, fps: 15, duration: duration) { draw($0, $1) }
        if hasWebcam {
            await Self.writeMovie(to: LibraryDisk.webcam(in: bundle), size: Self.faceSize, fps: 15, duration: duration) {
                DemoFace.draw($0, size: Self.faceSize, time: $1)
            }
        }
        let file = RecordingEventsFile(
            target: "area",
            rect: RecordingRect(x: 0, y: 0, width: Double(size.width), height: Double(size.height)),
            pixelScale: 2,
            capturesKeystrokes: true,
            capturesKeyTiming: true,
            logStartHostTime: 0,
            firstFrameHostTime: 0,
            recordingStartHostTime: 0,
            webcamStartHostTime: hasWebcam ? 0 : nil,
            duration: duration,
            events: events
        )
        try? JSONEncoder().encode(file).write(to: LibraryDisk.events(in: bundle))
        try? project.encoded()?.write(to: LibraryDisk.project(in: bundle))
        var metadata = CaptureMetadata(createdAt: Date(), pixelScale: 2, frame: project.frame, annotations: [])
        metadata.duration = duration
        return try? LibraryDisk.standard.storeCapture(from: bundle, metadata: metadata)
    }

    @MainActor
    static func writeMovie(to url: URL, size: CGSize, fps: Int32, duration: Double, draw: (CGContext, Double) -> Void) async {
        let width = Int(size.width * 2)
        let height = Int(size.height * 2)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        let count = Int((duration * Double(fps)).rounded(.up))
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        for index in 0..<count {
            while !input.isReadyForMoreMediaData {
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
            guard let pool = adaptor.pixelBufferPool else { break }
            var created: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &created)
            guard let buffer = created else { continue }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let ctx = CGContext(
                data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) {
                ctx.translateBy(x: 0, y: CGFloat(height))
                ctx.scaleBy(x: 2, y: -2)
                draw(ctx, Double(index) / Double(fps))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: fps))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: duration, preferredTimescale: 600))
        await writer.finishWriting()
    }
}

@MainActor
enum DemoApp {
    struct State {
        var page = 0
        var focus = false
        var query = ""
        var pressed = false
        var toast = 0.0
        var palette = 0.0
        var command = ""
        var created = 0.0
    }

    static let menu = ["Resumo", "Pedidos", "Clientes", "Relatórios"]
    static let orders: [(id: String, client: String, status: Int, total: String)] = [
        ("#1291", "Carla Dias", 0, "R$ 312,40"),
        ("#1290", "Bruno Lima", 1, "R$ 89,90"),
        ("#1289", "Ana Souza", 0, "R$ 240,00"),
        ("#1288", "Carla Dias", 2, "R$ 57,00"),
        ("#1287", "Diego Alves", 1, "R$ 129,90"),
        ("#1286", "Elisa Rocha", 0, "R$ 74,50")
    ]
    static let statuses: [(title: String, fill: UInt32, text: UInt32)] = [
        ("Pago", 0xE3F6EA, 0x1E8E4E), ("Enviado", 0xE4ECFF, 0x3B5CCC), ("Pendente", 0xFFF1D6, 0xA86A00)
    ]
    static let commands = ["Novo pedido", "Novo cliente", "Exportar relatório", "Abrir relatórios"]

    static func draw(_ state: State, in rect: CGRect, ctx: CGContext, shadow: Bool = false) {
        if state.page == 0 {
            DemoMock.drawApp(in: rect, ctx: ctx, shadow: shadow)
        } else {
            DemoMock.card(rect, shadow: shadow, hex: 0xFFFFFF, ctx: ctx)
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: shadow ? 12 : 0, cornerHeight: shadow ? 12 : 0, transform: nil))
            ctx.clip()
            ctx.translateBy(x: rect.minX, y: rect.minY)
            drawOrders(state, size: rect.size, ctx: ctx)
            ctx.restoreGState()
        }
        if state.palette > 0 {
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: shadow ? 12 : 0, cornerHeight: shadow ? 12 : 0, transform: nil))
            ctx.clip()
            ctx.translateBy(x: rect.minX, y: rect.minY)
            drawPalette(state, size: rect.size, ctx: ctx)
            ctx.restoreGState()
        }
    }

    static func sidebar(selected: Int, height: CGFloat, ctx: CGContext) {
        DemoMock.fill(CGRect(x: 0, y: 0, width: 120, height: height), 0xF3F4F7, ctx: ctx)
        DemoMock.lights(at: CGPoint(x: 14, y: 14), ctx: ctx)
        for (index, title) in menu.enumerated() {
            let y = 50 + CGFloat(index) * 30
            let isSelected = index == selected
            if isSelected { DemoMock.fill(CGRect(x: 10, y: y, width: 100, height: 24), 0xE2E6F0, radius: 6, ctx: ctx) }
            DemoMock.text(title, at: CGPoint(x: 20, y: y + 5), size: 11, weight: isSelected ? .semibold : .regular, hex: isSelected ? 0x1B1D22 : 0x6B6F7A, ctx: ctx)
        }
    }

    static func width(_ string: String, size: CGFloat, weight: NSFont.Weight = .regular) -> CGFloat {
        NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).size().width
    }

    static func magnifier(at point: CGPoint, ctx: CGContext) {
        ctx.setStrokeColor(DemoMock.color(0x8A8F9A))
        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: CGRect(x: point.x - 5, y: point.y - 5, width: 9, height: 9))
        ctx.strokeLineSegments(between: [CGPoint(x: point.x + 3, y: point.y + 3), CGPoint(x: point.x + 6.5, y: point.y + 6.5)])
    }

    static func drawOrders(_ state: State, size: CGSize, ctx: CGContext) {
        sidebar(selected: 1, height: size.height, ctx: ctx)
        let left: CGFloat = 146
        let inner = size.width - left - 26
        DemoMock.text("Pedidos", at: CGPoint(x: left, y: 56), size: 17, weight: .bold, hex: 0x1B1D22, ctx: ctx)
        let button = CGRect(x: size.width - 26 - 112, y: 52, width: 112, height: 30)
        DemoMock.fill(button, state.pressed ? 0x3A62E0 : 0x4F7BFF, radius: 8, ctx: ctx)
        DemoMock.text("Exportar CSV", at: CGPoint(x: button.midX, y: button.midY), size: 12, weight: .semibold, hex: 0xFFFFFF, centered: true, ctx: ctx)
        let field = CGRect(x: left, y: 98, width: inner, height: 34)
        DemoMock.fill(field, 0xF5F6F9, radius: 8, ctx: ctx)
        if state.focus {
            ctx.setStrokeColor(DemoMock.color(0x4F7BFF, 0.6))
            ctx.setLineWidth(2)
            ctx.addPath(CGPath(roundedRect: field.insetBy(dx: -1, dy: -1), cornerWidth: 9, cornerHeight: 9, transform: nil))
            ctx.strokePath()
        }
        magnifier(at: CGPoint(x: field.minX + 16, y: field.midY), ctx: ctx)
        if state.query.isEmpty {
            DemoMock.text("Buscar por cliente", at: CGPoint(x: field.minX + 32, y: field.minY + 9), size: 12.5, hex: 0x9AA0AB, ctx: ctx)
        } else {
            DemoMock.text(state.query, at: CGPoint(x: field.minX + 32, y: field.minY + 9), size: 12.5, hex: 0x1B1D22, ctx: ctx)
        }
        if state.focus {
            let x = field.minX + 32 + width(state.query, size: 12.5) + 1
            DemoMock.fill(CGRect(x: x, y: field.minY + 9, width: 1.5, height: 16), 0x4F7BFF, ctx: ctx)
        }
        let columns: [(String, CGFloat)] = [("Pedido", left + 6), ("Cliente", left + 78), ("Status", left + inner - 196), ("Total", left + inner - 66)]
        for (title, x) in columns {
            DemoMock.text(title, at: CGPoint(x: x, y: 148), size: 10, weight: .medium, hex: 0x8A8F9A, ctx: ctx)
        }
        DemoMock.fill(CGRect(x: left, y: 166, width: inner, height: 1), 0xE6E8EE, ctx: ctx)
        var rows = orders.filter { state.query.isEmpty || $0.client.lowercased().hasPrefix(state.query.lowercased()) }
        if state.created > 0 {
            rows.insert(("#1292", "Você", 2, "R$ 0,00"), at: 0)
        }
        for (index, row) in rows.enumerated() {
            let y = 172 + CGFloat(index) * 36
            if index == 0, state.created > 0 {
                DemoMock.fill(CGRect(x: left, y: y, width: inner, height: 32), 0xFFF4C2, radius: 6, alpha: CGFloat(min(1, state.created)), ctx: ctx)
            }
            DemoMock.text(row.id, at: CGPoint(x: left + 6, y: y + 8), size: 11.5, weight: .medium, hex: 0x2B2E36, ctx: ctx)
            DemoMock.text(row.client, at: CGPoint(x: left + 78, y: y + 8), size: 11.5, hex: 0x2B2E36, ctx: ctx)
            let status = statuses[row.status]
            let pill = CGRect(x: left + inner - 198, y: y + 6, width: width(status.title, size: 10.5, weight: .semibold) + 18, height: 20)
            DemoMock.fill(pill, status.fill, radius: 10, ctx: ctx)
            DemoMock.text(status.title, at: CGPoint(x: pill.midX, y: pill.midY), size: 10.5, weight: .semibold, hex: status.text, centered: true, ctx: ctx)
            DemoMock.text(row.total, at: CGPoint(x: left + inner - 66, y: y + 8), size: 11.5, weight: .medium, hex: 0x2B2E36, ctx: ctx)
            DemoMock.fill(CGRect(x: left, y: y + 34, width: inner, height: 1), 0xEEF0F4, ctx: ctx)
        }
        if state.toast > 0 {
            let toast = CGRect(x: size.width - 26 - 188, y: 90, width: 188, height: 30)
            ctx.saveGState()
            ctx.setAlpha(CGFloat(min(1, state.toast)))
            ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 12, color: DemoMock.color(0x000000, 0.18))
            DemoMock.fill(toast, 0x1B1D22, radius: 9, ctx: ctx)
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            DemoMock.fill(CGRect(x: toast.minX + 10, y: toast.midY - 7, width: 14, height: 14), 0x34C759, radius: 7, ctx: ctx)
            DemoMock.text("✓", at: CGPoint(x: toast.minX + 17, y: toast.midY), size: 9, weight: .bold, hex: 0xFFFFFF, centered: true, ctx: ctx)
            DemoMock.text("2 pedidos exportados", at: CGPoint(x: toast.minX + 32, y: toast.minY + 8), size: 11.5, weight: .medium, hex: 0xFFFFFF, ctx: ctx)
            ctx.restoreGState()
        }
    }

    static func drawPalette(_ state: State, size: CGSize, ctx: CGContext) {
        let alpha = CGFloat(min(1, state.palette))
        ctx.saveGState()
        ctx.setAlpha(alpha)
        DemoMock.fill(CGRect(origin: .zero, size: size), 0x0C0D0F, alpha: 0.18, ctx: ctx)
        let card = CGRect(x: size.width / 2 - 200 + 30, y: 74 + 8 * (1 - alpha), width: 400, height: 214)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 30, color: DemoMock.color(0x000000, 0.25))
        DemoMock.fill(card, 0xFFFFFF, radius: 12, ctx: ctx)
        ctx.restoreGState()
        magnifier(at: CGPoint(x: card.minX + 22, y: card.minY + 24), ctx: ctx)
        if state.command.isEmpty {
            DemoMock.text("Buscar comandos", at: CGPoint(x: card.minX + 38, y: card.minY + 15), size: 13, hex: 0x9AA0AB, ctx: ctx)
        } else {
            DemoMock.text(state.command, at: CGPoint(x: card.minX + 38, y: card.minY + 15), size: 13, hex: 0x1B1D22, ctx: ctx)
        }
        let caret = card.minX + 38 + width(state.command, size: 13) + 1
        DemoMock.fill(CGRect(x: caret, y: card.minY + 15, width: 1.5, height: 17), 0x4F7BFF, ctx: ctx)
        DemoMock.fill(CGRect(x: card.minX, y: card.minY + 48, width: card.width, height: 1), 0xEEF0F4, ctx: ctx)
        let matches = commands.filter { state.command.isEmpty || $0.lowercased().hasPrefix(state.command.lowercased()) }
        for (index, command) in matches.prefix(4).enumerated() {
            let row = CGRect(x: card.minX + 8, y: card.minY + 56 + CGFloat(index) * 38, width: card.width - 16, height: 34)
            if index == 0 { DemoMock.fill(row, 0xEEF2FF, radius: 8, ctx: ctx) }
            DemoMock.fill(CGRect(x: row.minX + 10, y: row.midY - 10, width: 20, height: 20), 0x4F7BFF, radius: 6, alpha: index == 0 ? 0.9 : 0.16, ctx: ctx)
            DemoMock.text(command, at: CGPoint(x: row.minX + 42, y: row.minY + 9), size: 12.5, weight: index == 0 ? .semibold : .regular, hex: index == 0 ? 0x2F4FC4 : 0x2B2E36, ctx: ctx)
            if index == 0 {
                DemoMock.text("↩", at: CGPoint(x: row.maxX - 22, y: row.midY), size: 12, weight: .medium, hex: 0x6B7FD8, centered: true, ctx: ctx)
            }
        }
        ctx.restoreGState()
    }
}

@MainActor
enum DemoFace {
    static func draw(_ ctx: CGContext, size: CGSize, time: Double) {
        let width = size.width
        let height = size.height
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let wall = CGGradient(colorsSpace: space, colors: [DemoMock.color(0x5B6B80), DemoMock.color(0x2C3442)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(wall, start: .zero, end: CGPoint(x: 0, y: height), options: [])
        let glow = CGGradient(colorsSpace: space, colors: [DemoMock.color(0xFFD59A, 0.55), DemoMock.color(0xFFD59A, 0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(glow, startCenter: CGPoint(x: width * 0.84, y: height * 0.2), startRadius: 0, endCenter: CGPoint(x: width * 0.84, y: height * 0.2), endRadius: width * 0.42, options: [])
        DemoMock.fill(CGRect(x: width * 0.06, y: height * 0.36, width: width * 0.2, height: height * 0.035), 0x2A2F38, alpha: 0.7, ctx: ctx)
        DemoMock.fill(CGRect(x: width * 0.09, y: height * 0.22, width: width * 0.05, height: height * 0.14), 0x8C6A4F, radius: 2, alpha: 0.8, ctx: ctx)
        DemoMock.fill(CGRect(x: width * 0.15, y: height * 0.25, width: width * 0.04, height: height * 0.11), 0x4F7BFF, radius: 2, alpha: 0.7, ctx: ctx)
        for (x, y, r, a) in [(0.9, 0.62, 0.05, 0.18), (0.76, 0.4, 0.03, 0.14), (0.1, 0.7, 0.04, 0.1)] {
            DemoMock.fill(CGRect(x: width * x - width * r, y: height * y - width * r, width: width * r * 2, height: width * r * 2), 0xFFE6BF, radius: width * r, alpha: a, ctx: ctx)
        }
        let bob = CGFloat(sin(time * 1.6) * 2.2)
        let sway = CGFloat(sin(time * 0.9) * 3)
        let cx = width / 2 + sway
        let headY = height * 0.47 + bob
        let shoulders = CGMutablePath()
        let top = height * 0.8 + bob * 0.4
        shoulders.move(to: CGPoint(x: cx - width * 0.36, y: height + 4))
        shoulders.addCurve(to: CGPoint(x: cx - width * 0.1, y: top), control1: CGPoint(x: cx - width * 0.35, y: top + 6), control2: CGPoint(x: cx - width * 0.2, y: top))
        shoulders.addLine(to: CGPoint(x: cx + width * 0.1, y: top))
        shoulders.addCurve(to: CGPoint(x: cx + width * 0.36, y: height + 4), control1: CGPoint(x: cx + width * 0.2, y: top), control2: CGPoint(x: cx + width * 0.35, y: top + 6))
        shoulders.closeSubpath()
        ctx.addPath(shoulders)
        ctx.setFillColor(DemoMock.color(0x2E6B66))
        ctx.fillPath()
        let neck = CGRect(x: cx - width * 0.045, y: headY + height * 0.16, width: width * 0.09, height: top - headY - height * 0.13)
        DemoMock.fill(neck, 0xD49C79, radius: 6, ctx: ctx)
        let collar = CGMutablePath()
        collar.move(to: CGPoint(x: cx - width * 0.075, y: top))
        collar.addLine(to: CGPoint(x: cx, y: top + height * 0.08))
        collar.addLine(to: CGPoint(x: cx + width * 0.075, y: top))
        collar.closeSubpath()
        ctx.addPath(collar)
        ctx.setFillColor(DemoMock.color(0xD49C79))
        ctx.fillPath()
        let headWidth = width * 0.24
        let headHeight = height * 0.4
        let head = CGRect(x: cx - headWidth / 2, y: headY - headHeight / 2, width: headWidth, height: headHeight)
        for side in [-1.0, 1.0] {
            let ear = CGRect(x: cx + CGFloat(side) * headWidth / 2 - width * 0.022, y: headY - height * 0.03, width: width * 0.044, height: height * 0.085)
            DemoMock.fill(ear, 0xE5AF8B, radius: width * 0.022, ctx: ctx)
        }
        ctx.addEllipse(in: head)
        ctx.setFillColor(DemoMock.color(0xF1C3A1))
        ctx.fillPath()
        let hair = CGMutablePath()
        hair.move(to: CGPoint(x: head.minX - 2, y: headY + 2))
        hair.addCurve(to: CGPoint(x: cx, y: head.minY - height * 0.04), control1: CGPoint(x: head.minX - 6, y: head.minY + 4), control2: CGPoint(x: cx - headWidth * 0.3, y: head.minY - height * 0.04))
        hair.addCurve(to: CGPoint(x: head.maxX + 2, y: headY + 2), control1: CGPoint(x: cx + headWidth * 0.3, y: head.minY - height * 0.04), control2: CGPoint(x: head.maxX + 6, y: head.minY + 4))
        hair.addCurve(to: CGPoint(x: cx + headWidth * 0.1, y: head.minY + headHeight * 0.2), control1: CGPoint(x: head.maxX - 2, y: head.minY + headHeight * 0.22), control2: CGPoint(x: cx + headWidth * 0.3, y: head.minY + headHeight * 0.24))
        hair.addCurve(to: CGPoint(x: head.minX - 2, y: headY + 2), control1: CGPoint(x: cx - headWidth * 0.2, y: head.minY + headHeight * 0.14), control2: CGPoint(x: head.minX + 1, y: head.minY + headHeight * 0.26))
        hair.closeSubpath()
        ctx.addPath(hair)
        ctx.setFillColor(DemoMock.color(0x3A2619))
        ctx.fillPath()
        let blink = time.truncatingRemainder(dividingBy: 3.4) < 0.13
        let eyeY = headY + headHeight * 0.04
        for side in [-1.0, 1.0] {
            let x = cx + CGFloat(side) * headWidth * 0.2
            let eye = blink ? CGRect(x: x - 4, y: eyeY, width: 8, height: 1.4) : CGRect(x: x - 3.6, y: eyeY - 4, width: 7.2, height: 8.4)
            DemoMock.fill(eye, 0x2A211C, radius: blink ? 0.7 : 3.6, ctx: ctx)
            ctx.setStrokeColor(DemoMock.color(0x3A2619))
            ctx.setLineWidth(2.2)
            ctx.setLineCap(.round)
            ctx.strokeLineSegments(between: [CGPoint(x: x - 6, y: eyeY - 11), CGPoint(x: x + 6, y: eyeY - 12 + CGFloat(side) * 0.6)])
            DemoMock.fill(CGRect(x: x - 8 + CGFloat(side) * 2, y: eyeY + 10, width: 14, height: 8), 0xF09A86, radius: 4, alpha: 0.28, ctx: ctx)
        }
        ctx.setStrokeColor(DemoMock.color(0xC98E6E))
        ctx.setLineWidth(1.6)
        ctx.strokeLineSegments(between: [CGPoint(x: cx, y: eyeY + 4), CGPoint(x: cx - 2.5, y: eyeY + 14), CGPoint(x: cx - 2.5, y: eyeY + 14), CGPoint(x: cx + 2, y: eyeY + 15)])
        let talk = max(0, sin(time * 8.5)) * (sin(time * 0.7) > -0.2 ? 1 : 0)
        let mouthY = headY + headHeight * 0.28
        let mouth = CGMutablePath()
        mouth.move(to: CGPoint(x: cx - 10, y: mouthY))
        mouth.addQuadCurve(to: CGPoint(x: cx + 10, y: mouthY), control: CGPoint(x: cx, y: mouthY + 7 + CGFloat(talk) * 3))
        if talk > 0.15 {
            mouth.addQuadCurve(to: CGPoint(x: cx - 10, y: mouthY), control: CGPoint(x: cx, y: mouthY + 2))
            ctx.addPath(mouth)
            ctx.setFillColor(DemoMock.color(0x8E3B33))
            ctx.fillPath()
        } else {
            ctx.addPath(mouth)
            ctx.setStrokeColor(DemoMock.color(0xA4544A))
            ctx.setLineWidth(2.4)
            ctx.strokePath()
        }
    }
}
#endif
