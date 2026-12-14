#if DEMO
import AVFoundation
import AppKit
import CoreImage
import SwiftUI

final class DemoVideoView: NSView {
    var image: CGImage? {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: bounds)
    }
}

@MainActor
final class DemoEditor {
    static let scale: CGFloat = 0.9375

    let window: RecordingEditorWindow
    let take: DemoTake
    let video = DemoVideoView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    var source = 0.0
    private let videoWindow: NSWindow
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var playStart: (time: Double, output: Double)?

    var model: RecordingEditorModel { window.model }
    var isPlaying: Bool { playStart != nil }
    var output: Double { model.timeMap.output(at: source) }

    private init(window: RecordingEditorWindow, take: DemoTake) {
        self.window = window
        self.take = take
        videoWindow = NSWindow(contentRect: video.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        videoWindow.contentView = video
        videoWindow.setFrameOrigin(NSPoint(x: -8000, y: -8000))
    }

    static func open(_ stage: DemoStage, take: DemoTake, project: RecordingProject, tab: InspectorTab, temporary: URL) async -> DemoEditor? {
        guard let capture = await take.store(project: project, temporary: temporary) else { return nil }
        InspectorTab.last = tab
        let window = RecordingEditorWindow.demo(capture: capture)
        window.setContentSize(NSSize(width: 1024, height: 640))
        window.centerTrafficLights(inBarOfHeight: RecordingEditorWindow.topBarHeight, leading: 18)
        let editor = DemoEditor(window: window, take: take)
        stage.views = [
            (window.contentView!.superview!, { Demo.full }, { 1 }),
            (editor.video, { editor.frame("recording.player") }, { 1 })
        ]
        for _ in 0..<150 where window.model.phase != .ready || window.model.thumbnails.isEmpty {
            await Demo.settle(0.1)
        }
        await Demo.settle(1.2)
        stage.backdrop = { _, time in
            editor.update(time)
            editor.render()
        }
        return editor
    }

    func frame(_ name: String) -> CGRect {
        let rect = Inspector.frames[name] ?? .zero
        return CGRect(x: rect.minX * Self.scale, y: rect.minY * Self.scale, width: rect.width * Self.scale, height: rect.height * Self.scale)
    }

    func center(_ name: String) -> CGPoint {
        let rect = frame(name)
        return CGPoint(x: rect.midX, y: rect.midY)
    }

    func segment(_ name: String, _ index: Int, of count: Int, inset: CGFloat = 2) -> CGPoint {
        let rect = frame(name).insetBy(dx: inset * Self.scale, dy: 0)
        let width = rect.width / CGFloat(count)
        return CGPoint(x: rect.minX + width * (CGFloat(index) + 0.5), y: rect.midY)
    }

    var tabs: [InspectorTab] {
        InspectorTab.allCases.filter { tab in
            switch tab {
            case .camera: return model.hasWebcam
            case .keystrokes: return model.hasKeystrokes
            default: return true
            }
        }
    }

    func tab(_ tab: InspectorTab) -> CGPoint {
        let rect = frame("recording.tabs").insetBy(dx: 0, dy: 3 * Self.scale)
        let height = rect.height / CGFloat(max(1, tabs.count))
        return CGPoint(x: rect.midX, y: rect.minY + height * (CGFloat(tabs.firstIndex(of: tab) ?? 0) + 0.5))
    }

    func timeline(_ time: Double, track: Int = 0) -> CGPoint {
        let rect = frame("recording.timeline")
        let x = rect.minX + rect.width * CGFloat(time / max(0.001, model.duration))
        let offsets: [CGFloat] = [26, 75, 109]
        return CGPoint(x: x, y: rect.minY + offsets[track] * Self.scale)
    }

    func play(at time: Double) {
        var from = output
        if from >= model.outputDuration - 0.05 {
            from = 0
        }
        playStart = (time, from)
        model.togglePlay()
        model.player.pause()
    }

    func pause() {
        playStart = nil
        model.pause()
    }

    func seek(toSource time: Double) {
        source = time
        model.clock.time = time
    }

    func update(_ time: Double) {
        if let playStart {
            let output = min(model.outputDuration, playStart.output + time - playStart.time)
            source = model.timeMap.source(at: output)
            if output >= model.outputDuration {
                pause()
            }
        }
        if abs(model.clock.time - source) > 0.0005 {
            model.clock.time = source
        }
    }

    func ticker(_ stage: DemoStage) -> Task<Void, Never> {
        Task { @MainActor in
            while !Task.isCancelled {
                self.update(stage.now)
                try? await Task.sleep(nanoseconds: 12_000_000)
            }
        }
    }

    func render() {
        let rect = frame("recording.player")
        guard rect.width > 4, rect.height > 4 else { return }
        if video.frame.size != rect.size {
            videoWindow.setContentSize(rect.size)
            video.frame = NSRect(origin: .zero, size: rect.size)
        }
        let size = model.layout.size(longSide: Double(max(rect.width, rect.height) * 2))
        guard let plan = model.makePlan(renderSize: size) else { return }
        let screen = CIImage(cgImage: take.image(at: source))
        let webcam = take.hasWebcam ? CIImage(cgImage: DemoTake.render(size: DemoTake.faceSize, scale: 2) { DemoFace.draw($0, size: DemoTake.faceSize, time: source) }) : nil
        let image = RecordingRenderer.render(time: source, rate: model.timeMap.rate(at: output), screen: screen, webcam: webcam, plan: plan)
        video.image = context.createCGImage(image, from: CGRect(origin: .zero, size: size), format: .RGBA8, colorSpace: RecordingRenderer.colorSpace)
    }

    func close() {
        window.close()
        videoWindow.close()
    }
}

extension Demo {
    static func ordersTake() -> DemoTake {
        let size = CGSize(width: 720, height: 450)
        let events = DemoEvents(at: CGPoint(x: 0.56, y: 0.66))
        events.move(to: CGPoint(x: 0.3, y: 0.42), 0.3)
        events.move(to: CGPoint(x: 0.075, y: 0.205), 0.36)
        events.wait(0.08)
        let opened = events.click()
        events.wait(0.4)
        events.move(to: CGPoint(x: 0.12, y: 0.32), 0.5)
        events.wait(1.5)
        events.move(to: CGPoint(x: 0.42, y: 0.258), 0.6)
        events.cursor("ibeam")
        events.wait(0.12)
        let focused = events.click()
        events.wait(0.2)
        let keys = events.type("carla dias", every: 0.22)
        events.wait(0.3)
        events.cursor("arrow")
        events.move(to: CGPoint(x: 0.885, y: 0.148), 0.7)
        events.wait(0.12)
        let exported = events.click()
        events.wait(0.9)
        events.move(to: CGPoint(x: 0.8, y: 0.3), 0.6)
        let duration = exported + 2.6
        let query = "carla dias"
        return DemoTake(size: size, duration: duration, events: events.events) { ctx, time in
            var state = DemoApp.State()
            state.page = time >= opened + 0.04 ? 1 : 0
            state.focus = time >= focused + 0.04 && time < exported
            state.query = String(query.prefix(keys.filter { $0 <= time }.count))
            state.pressed = time >= exported && time < exported + 0.16
            state.toast = time >= exported + 0.2 ? min(1, (time - exported - 0.2) / 0.18) : 0
            DemoApp.draw(state, in: CGRect(origin: .zero, size: size), ctx: ctx)
        }
    }

    static func autozoom(_ stage: DemoStage, _ temporary: URL) async {
        let take = ordersTake()
        let project = RecordingProject(frame: FrameSettings(background: BackgroundStyle.all[1], padding: 48, cornerRadius: 12))
        guard let editor = await DemoEditor.open(stage, take: take, project: project, tab: .zoom, temporary: temporary) else { return }
        let model = editor.model
        stage.place(CGPoint(x: 600, y: 470))
        await stage.record {
            let ticker = editor.ticker(stage)
            await stage.wait(0.3)
            await stage.click(at: editor.center("recording.play"), 0.45) { editor.play(at: stage.now) }
            await stage.move(to: CGPoint(x: 880, y: 300), 0.7)
            while editor.isPlaying {
                await stage.wait(0.05)
            }
            await stage.wait(0.3)
            if let segment = model.segments.last {
                let block = editor.timeline((segment.start + segment.end) / 2, track: 1)
                await stage.click(at: block, 0.55) {
                    model.selection = .zoom(segment.id)
                    editor.seek(toSource: segment.start)
                }
            }
            await stage.wait(1)
            ticker.cancel()
        }
        editor.close()
    }

    static func symbol(_ name: String, in rect: CGRect, color: NSColor, weight: NSFont.Weight = .regular, ctx: CGContext) {
        let configuration = NSImage.SymbolConfiguration(pointSize: rect.height, weight: weight).applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let size = image.size
        image.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
    }

    static func hostedPanel<Content: View>(_ content: Content, appearance: NSAppearance.Name? = nil) -> NSHostingView<AnyView> {
        let host = FirstMouseHostingView(rootView: AnyView(content.localizedRoot().demoPace()))
        let size = host.fittingSize
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        if let appearance {
            window.appearance = NSAppearance(named: appearance)
        }
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -8000, y: -8000))
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        return host
    }

    static func popoverHost<Content: View>(_ content: Content) -> NSHostingView<AnyView> {
        let card = content
            .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.panel).shadow(color: Theme.shadow, radius: 10, y: 5))
            .padding(14)
        let host = hostedPanel(card)
        let size = host.frame.size
        host.rootView = AnyView(card.frame(width: size.width, height: size.height, alignment: .top).localizedRoot().demoPace())
        return host
    }

    static func webcamTake() -> DemoTake {
        let size = CGSize(width: 720, height: 450)
        let events = DemoEvents(at: CGPoint(x: 0.62, y: 0.62))
        events.move(to: CGPoint(x: 0.34, y: 0.4), 0.9, wobble: 0.013)
        events.move(to: CGPoint(x: 0.66, y: 0.3), 0.8, wobble: 0.013)
        events.wait(0.25)
        let palette = events.press("⌘K", key: "K", modifiers: ["command"])
        events.wait(0.3)
        let keys = events.type("novo ped", every: 0.2)
        events.wait(0.3)
        let confirmed = events.press("↩", key: "↩", modifiers: [])
        events.wait(0.25)
        events.move(to: CGPoint(x: 0.4, y: 0.418), 0.9, wobble: 0.013)
        events.wait(0.15)
        events.click()
        events.wait(0.35)
        events.move(to: CGPoint(x: 0.74, y: 0.62), 1.0, wobble: 0.013)
        events.wait(0.4)
        events.move(to: CGPoint(x: 0.5, y: 0.76), 0.9, wobble: 0.013)
        events.move(to: CGPoint(x: 0.3, y: 0.56), 0.9, wobble: 0.013)
        let duration = events.time + 0.4
        let command = "novo ped"
        return DemoTake(size: size, duration: duration, events: events.events, hasWebcam: true) { ctx, time in
            var state = DemoApp.State()
            state.page = time >= confirmed ? 1 : 0
            if time >= palette, time < confirmed + 0.15 {
                state.palette = time < confirmed ? min(1, (time - palette) / 0.15) : 1 - (time - confirmed) / 0.15
                state.command = String(command.prefix(keys.filter { $0 <= time }.count))
            }
            state.created = time >= confirmed ? max(0, 1 - (time - confirmed - 1.2) / 1.2) : 0
            if time >= confirmed {
                state.created = max(state.created, 0.001)
            }
            DemoApp.draw(state, in: CGRect(origin: .zero, size: size), ctx: ctx)
        }
    }

    static func webcam(_ stage: DemoStage, _ temporary: URL) async {
        let take = webcamTake()
        var project = RecordingProject(frame: FrameSettings(background: BackgroundStyle.all[6], padding: 48, cornerRadius: 12))
        project.autoZoom = false
        project.zoomSegments = []
        project.speed.autoTyping = false
        project.speed.segments = []
        project.cursor.size = 2
        guard let editor = await DemoEditor.open(stage, take: take, project: project, tab: .camera, temporary: temporary) else { return }
        let model = editor.model
        func shape(_ value: WebcamShape) async {
            let index = WebcamShape.allCases.firstIndex(of: value) ?? 0
            await stage.click(at: editor.segment("recording.webcam.shape", index, of: WebcamShape.allCases.count), 0.4) {
                withAnimation(Theme.spring) { model.project.webcam.shape = value }
            }
        }
        stage.place(CGPoint(x: 560, y: 470))
        await stage.record {
            let ticker = editor.ticker(stage)
            await stage.wait(0.25)
            await stage.click(at: editor.center("recording.play"), 0.4) { editor.play(at: stage.now) }
            await stage.wait(0.2)
            await shape(.rounded)
            await stage.wait(0.55)
            await shape(.wide)
            await stage.wait(0.55)
            await stage.click(at: editor.segment("recording.webcam.size", 2, of: WebcamSize.allCases.count), 0.4) {
                withAnimation(Theme.spring) { model.project.webcam.size = .large }
            }
            await stage.wait(0.5)
            await shape(.circle)
            await stage.wait(0.45)
            await stage.click(at: editor.tab(.cursor), 0.45) { NotificationCenter.default.post(name: InspectorTab.demoSelect, object: InspectorTab.cursor) }
            await stage.wait(0.45)
            let toggle = editor.frame("recording.cursor.smooth")
            let knob = CGPoint(x: toggle.maxX - 12, y: toggle.minY + 11)
            await stage.click(at: knob, 0.45) { model.project.cursor.smooth = false }
            await stage.wait(1.1)
            await stage.click(at: knob, 0.2) { model.project.cursor.smooth = true }
            await stage.move(to: CGPoint(x: knob.x - 40, y: knob.y + 70), 0.5)
            while editor.isPlaying {
                await stage.wait(0.05)
            }
            await stage.wait(0.6)
            ticker.cancel()
        }
        editor.close()
    }

    static func export(_ stage: DemoStage, _ temporary: URL) async {
        let take = ordersTake()
        var project = RecordingProject(frame: FrameSettings(background: BackgroundStyle.all[1], padding: 40, cornerRadius: 12))
        project.autoZoom = false
        project.zoomSegments = []
        guard let editor = await DemoEditor.open(stage, take: take, project: project, tab: .background, temporary: temporary) else { return }
        let model = editor.model
        editor.seek(toSource: 6.6)
        let popover = popoverHost(RecordingExportPopover(model: model))
        var popoverShownAt: Double?
        var optionAt: Double?
        var guideX: CGFloat?
        var fadeAt: Double?
        var dropAt: Double?
        var ghost: CGPoint?
        let exportButton = editor.frame("recording.export")
        let size = CGSize(width: popover.bounds.width * DemoEditor.scale, height: popover.bounds.height * DemoEditor.scale)
        let popoverFrame = CGRect(x: min(exportButton.midX - size.width / 2, DemoStage.size.width - size.width + 6), y: exportButton.maxY - 8, width: size.width, height: size.height)
        func fade() -> CGFloat {
            fadeAt.map { CGFloat(max(0, 1 - (stage.now - $0) / 0.35)) } ?? 1
        }
        let app = CGRect(x: 56, y: 86, width: 540, height: 338)
        let chat = CGRect(x: 628, y: 96, width: 296, height: 440)
        let preview = QuickPreviewModel(thumbnail: nil, framed: Data(), name: model.name, capture: model.captureURL, isVideo: true)
        let card = hostedPanel(QuickPreviewView(model: preview))
        let corner = CGRect(x: 0, y: DemoStage.size.height - QuickPreviewView.size.height, width: QuickPreviewView.size.width, height: QuickPreviewView.size.height)
        var thumbnail: CGImage?
        stage.views += [
            (popover, { popoverShownAt == nil ? .zero : popoverFrame }, { popoverShownAt.map { CGFloat(min(1, (stage.now - $0) / 0.12)) * fade() } ?? 0 }),
            (card, { corner }, { fadeAt == nil ? 0 : 1 })
        ]
        let windowView = stage.views[0].view
        let videoView = stage.views[1].view
        stage.views[0] = (windowView, { Demo.full }, { fade() })
        stage.views[1] = (videoView, { editor.frame("recording.player") }, { fade() })
        stage.backdrop = { ctx, time in
            editor.update(time)
            editor.render()
            guard fadeAt != nil else { return }
            DemoMock.drawDesktop(ctx)
            drawMenuBar(ctx, recording: nil)
            var state = DemoApp.State()
            state.page = 1
            DemoApp.draw(state, in: app, ctx: ctx, shadow: true)
            drawChat(in: chat, video: dropAt == nil ? nil : thumbnail, progress: dropAt.map { min(1, (time - $0) / 0.3) } ?? 0, ctx: ctx)
        }
        stage.overlay = { ctx, time in
            if let optionAt, fadeAt == nil {
                let age = time - optionAt
                if let guideX {
                    let rect = editor.frame("recording.timeline")
                    let line = CGRect(x: guideX - 1 * DemoEditor.scale, y: rect.minY, width: 2 * DemoEditor.scale, height: RecordingTimelineView.clipHeight * DemoEditor.scale)
                    ctx.setFillColor(NSColor.controlAccentColor.cgColor)
                    ctx.fill(line)
                    let dot = CGRect(x: guideX - 10 * DemoEditor.scale, y: rect.minY + 4 * DemoEditor.scale, width: 20 * DemoEditor.scale, height: 20 * DemoEditor.scale)
                    ctx.fillEllipse(in: dot)
                    symbol("scissors", in: dot.insetBy(dx: 5.5, dy: 5.5), color: .white, weight: .bold, ctx: ctx)
                }
                DemoMock.drawKeys(["⌥"], center: CGPoint(x: 480, y: 428), alpha: min(1, age / 0.15), ctx: ctx)
            }
            if let ghost, let thumbnail {
                let width: CGFloat = 150
                let height = width * CGFloat(thumbnail.height) / CGFloat(max(1, thumbnail.width))
                let rect = CGRect(x: ghost.x - width / 2, y: ghost.y - height / 2, width: width, height: height)
                ctx.saveGState()
                ctx.setAlpha(0.85)
                ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: DemoMock.color(0x000000, 0.35))
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 8, cornerHeight: 8, transform: nil))
                ctx.clip()
                draw(thumbnail, in: rect, ctx: ctx)
                ctx.restoreGState()
            }
        }
        func swatch(_ index: Int) -> CGPoint {
            let rect = editor.frame("recording.background")
            let cell = (rect.width - 4 * 6 * DemoEditor.scale) / 5
            return CGPoint(x: rect.minX + CGFloat(index % 5) * (cell + 6 * DemoEditor.scale) + cell / 2, y: rect.minY + CGFloat(index / 5) * 46 * DemoEditor.scale + 20 * DemoEditor.scale)
        }
        func pick(_ index: Int, _ duration: Double) async {
            await stage.click(at: swatch(index), duration) { model.project.frame.background = BackgroundStyle.all[index] }
        }
        stage.place(CGPoint(x: 600, y: 470))
        await stage.record {
            let ticker = editor.ticker(stage)
            await stage.wait(0.3)
            await pick(3, 0.55)
            await stage.wait(0.4)
            await stage.click(at: editor.tab(.frame), 0.45) { NotificationCenter.default.post(name: InspectorTab.demoSelect, object: InspectorTab.frame) }
            await stage.wait(0.35)
            let slider = editor.frame("recording.frame.padding")
            let low = slider.minX + 88 * DemoEditor.scale
            let high = slider.maxX - 56 * DemoEditor.scale
            let knob = { (value: Double) in CGPoint(x: low + (high - low) * CGFloat(value / 160), y: slider.midY) }
            await stage.drag(from: knob(40), to: knob(96), 0.5, sends: false) { point in
                model.project.frame.padding = min(160, max(0, Double((point.x - low) / (high - low)) * 160)).rounded()
            }
            await stage.wait(0.35)
            let splitTime = model.duration - 2.1
            let target = editor.timeline(splitTime)
            await stage.move(to: CGPoint(x: target.x - 70, y: target.y), 0.5)
            optionAt = stage.now
            model.splitMode = true
            guideX = stage.cursor.x
            await stage.move(to: target, 0.4) { guideX = $0.x }
            await stage.click(at: target, 0.05) {
                model.split(at: splitTime)
                editor.seek(toSource: splitTime)
            }
            await stage.wait(0.25)
            optionAt = nil
            guideX = nil
            model.splitMode = false
            let tail = editor.timeline(model.duration - 1, track: 0)
            await stage.click(at: tail, 0.35) {
                if let clip = model.clips.last {
                    withAnimation(Theme.spring) { model.selection = .clip(clip.range) }
                }
            }
            await stage.wait(0.3)
            await stage.click(at: editor.center("recording.timeline.cut"), 0.45) {
                if let clip = model.clips.last {
                    model.toggleClip(clip)
                }
                editor.seek(toSource: 6.6)
            }
            await stage.wait(0.45)
            await stage.click(at: CGPoint(x: exportButton.midX, y: exportButton.midY), 0.55) {
                model.pause()
                popoverShownAt = stage.now
            }
            await stage.wait(0.45)
            let resolution = Inspector.frames["recording.export.resolution"] ?? .zero
            let ultra = CGPoint(x: popoverFrame.minX + (resolution.maxX - resolution.width / 6) * DemoEditor.scale, y: popoverFrame.minY + resolution.midY * DemoEditor.scale)
            await stage.click(at: ultra, 0.45) {
                withAnimation(Theme.spring) { model.project.export.resolution = .p2160 }
            }
            await stage.wait(0.3)
            let save = Inspector.frames["recording.export.save"] ?? .zero
            let savePoint = CGPoint(x: popoverFrame.minX + save.midX * DemoEditor.scale, y: popoverFrame.minY + save.midY * DemoEditor.scale)
            await stage.click(at: savePoint, 0.5) {
                model.startExport(.save(temporary.appendingPathComponent("\(model.name).mp4")))
            }
            await stage.move(to: CGPoint(x: savePoint.x - 30, y: savePoint.y + 40), 0.4)
            for _ in 0..<400 {
                if case .running = model.exportPhase {
                    await stage.wait(0.05)
                } else {
                    break
                }
            }
            await stage.wait(0.6)
            thumbnail = LibraryDisk.standard.renderThumbnail(for: model.captureURL, defaultFrame: .fallback)
            preview.complete(capture: model.captureURL, thumbnail: thumbnail)
            fadeAt = stage.now
            await stage.wait(0.3)
            withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) { preview.isShown = true }
            await stage.wait(0.2)
            let thumb = CGPoint(x: 16 + 8 + 106, y: corner.maxY - 16 - 8 - 30 - preview.thumbnailSize.height / 2)
            await stage.drag(from: thumb, to: CGPoint(x: chat.midX + 20, y: chat.minY + 230), 0.8, sends: false) { point in
                ghost = point
            }
            ghost = nil
            dropAt = stage.now
            withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { preview.isShown = false }
            await stage.move(to: CGPoint(x: chat.midX - 40, y: chat.maxY - 90), 0.6)
            await stage.wait(0.8)
            ticker.cancel()
        }
        editor.close()
    }

    static func drawMenuBar(_ ctx: CGContext, recording: Double?) {
        let height: CGFloat = 24
        DemoMock.fill(CGRect(x: 0, y: 0, width: DemoStage.size.width, height: height), 0x000000, alpha: 0.22, ctx: ctx)
        symbol("apple.logo", in: CGRect(x: 12, y: 5, width: 16, height: 14), color: .white, ctx: ctx)
        DemoMock.text("Painel", at: CGPoint(x: 40, y: 4), size: 13, weight: .bold, hex: 0xFFFFFF, ctx: ctx)
        var x: CGFloat = 96
        for item in ["Arquivo", "Editar", "Visualizar", "Janela", "Ajuda"] {
            DemoMock.text(item, at: CGPoint(x: x, y: 4), size: 13, hex: 0xFFFFFF, alpha: 0.92, ctx: ctx)
            x += DemoApp.width(item, size: 13) + 20
        }
        let clock = "sáb. 29 de nov. 14:32"
        let clockWidth = DemoApp.width(clock, size: 13)
        DemoMock.text(clock, at: CGPoint(x: DemoStage.size.width - 12 - clockWidth, y: 4), size: 13, hex: 0xFFFFFF, alpha: 0.92, ctx: ctx)
        var right = DemoStage.size.width - 12 - clockWidth - 16
        symbol("wifi", in: CGRect(x: right - 16, y: 5, width: 16, height: 13), color: .white, ctx: ctx)
        right -= 34
        symbol("battery.75percent", in: CGRect(x: right - 22, y: 5, width: 24, height: 12), color: .white, ctx: ctx)
        right -= 40
        if let recording {
            let label = " " + Format.duration(max(0, recording))
            let width = DemoApp.width(label, size: 12) + 22
            let item = CGRect(x: right - width, y: 2, width: width, height: 20)
            DemoMock.fill(item.insetBy(dx: -4, dy: 0), 0xFFFFFF, radius: 5, alpha: 0.16, ctx: ctx)
            let glyph = CGRect(x: item.minX + 1, y: 5, width: 14, height: 14)
            DemoMock.fill(glyph, 0xFFFFFF, radius: 7, ctx: ctx)
            DemoMock.fill(CGRect(x: glyph.midX - 2.75, y: glyph.midY - 2.75, width: 5.5, height: 5.5), 0x2E2747, radius: 1.2, ctx: ctx)
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white]
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            NSAttributedString(string: label, attributes: attributes).draw(at: CGPoint(x: item.minX + 17, y: 4))
            NSGraphicsContext.restoreGraphicsState()
        } else {
            let mark = CGRect(x: right - 16, y: 5, width: 14, height: 14)
            ctx.saveGState()
            ctx.translateBy(x: 0, y: mark.minY + mark.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.addPath(ScrunnyMark.path(in: mark, stroke: 1.5, arm: 14 * ScrunnyMark.armRatio, radius: 1.9))
            ctx.restoreGState()
            ctx.setFillColor(DemoMock.color(0xFFFFFF))
            ctx.fillPath()
        }
    }

    static func recordStopPoint(_ recording: Double) -> CGPoint {
        let clockWidth = DemoApp.width("sáb. 29 de nov. 14:32", size: 13)
        let right = DemoStage.size.width - 12 - clockWidth - 16 - 74
        let width = DemoApp.width(" " + Format.duration(max(0, recording)), size: 12) + 22
        return CGPoint(x: right - width + 8, y: 12)
    }

    static func drawChat(in rect: CGRect, video: CGImage?, progress: Double, ctx: CGContext) {
        DemoMock.drawChat(in: rect, pasted: nil, progress: 0, ctx: ctx)
        guard let video, progress > 0 else { return }
        let eased = 1 - pow(1 - progress, 3)
        let width: CGFloat = 236
        let height = width * CGFloat(video.height) / CGFloat(max(1, video.width))
        let box = CGRect(x: rect.maxX - 14 - width, y: rect.minY + 132 + 14 * CGFloat(1 - eased), width: width, height: height)
        ctx.saveGState()
        ctx.setAlpha(CGFloat(eased))
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: box, cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.clip()
        draw(video, in: box, ctx: ctx)
        DemoMock.fill(box, 0x000000, alpha: 0.12, ctx: ctx)
        ctx.restoreGState()
        let play = CGRect(x: box.midX - 20, y: box.midY - 20, width: 40, height: 40)
        DemoMock.fill(play, 0x000000, radius: 20, alpha: 0.55, ctx: ctx)
        symbol("play.fill", in: play.insetBy(dx: 12, dy: 12).offsetBy(dx: 1.5, dy: 0), color: .white, ctx: ctx)
        let badge = CGRect(x: box.minX + 8, y: box.maxY - 26, width: 40, height: 18)
        DemoMock.fill(badge, 0x000000, radius: 9, alpha: 0.55, ctx: ctx)
        DemoMock.text("0:07", at: CGPoint(x: badge.midX, y: badge.midY), size: 10.5, weight: .semibold, hex: 0xFFFFFF, centered: true, ctx: ctx)
        ctx.restoreGState()
    }

    static func drawSelectionOverlay(hole: CGRect?, hovered: CGRect?, hint: Bool, ctx: CGContext) {
        ctx.saveGState()
        ctx.addRect(full)
        if let hole { ctx.addRect(hole) }
        ctx.setFillColor(DemoMock.color(0x000000, 0.38))
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()
        func label(_ text: String, center: CGPoint) {
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white]
            let measured = NSAttributedString(string: text, attributes: attributes).size()
            let size = CGSize(width: ceil(measured.width) + 20, height: ceil(measured.height) + 10)
            let frame = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
            DemoMock.fill(frame, 0x141414, radius: 8, alpha: 0.85, ctx: ctx)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            NSAttributedString(string: text, attributes: attributes).draw(at: CGPoint(x: frame.minX + 10, y: frame.minY + 5))
            NSGraphicsContext.restoreGraphicsState()
        }
        if let hole {
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1)
            ctx.stroke(hole.insetBy(dx: -0.5, dy: -0.5))
            label("\(Int(hole.width)) × \(Int(hole.height))", center: CGPoint(x: hole.midX, y: hole.maxY + 22))
        } else if let hovered {
            DemoMock.fill(hovered, 0x0A84FF, alpha: 0.22, ctx: ctx)
            ctx.setStrokeColor(NSColor.systemBlue.cgColor)
            ctx.setLineWidth(2)
            ctx.stroke(hovered.insetBy(dx: 1, dy: 1))
        }
        if hint, hole == nil {
            label(L10n.tr("recording.selection.hint"), center: CGPoint(x: full.midX, y: full.midY))
        }
    }

    static func recordTake(app: CGRect, selection: CGRect, opened: Double, duration: Double, click: CGPoint) -> DemoTake {
        let events = DemoEvents(at: CGPoint(x: 0.5, y: 0.6))
        events.move(to: click, max(0.2, opened - 0.15))
        events.wait(0.15)
        events.click()
        events.move(to: CGPoint(x: 0.55, y: 0.45), 0.6)
        return DemoTake(size: selection.size, duration: duration, events: events.events) { ctx, time in
            ctx.translateBy(x: -selection.minX, y: -selection.minY)
            DemoMock.drawDesktop(ctx)
            var state = DemoApp.State()
            state.page = time >= opened ? 1 : 0
            DemoApp.draw(state, in: app, ctx: ctx, shadow: true)
        }
    }

    static func record(_ stage: DemoStage, _ temporary: URL) async {
        let preferences = RecordingPreferences.shared
        preferences.webcam = false
        preferences.microphone = true
        preferences.systemAudio = true
        preferences.keystrokes = true
        preferences.mode = .area
        let bar = RecordingBarModel(mode: .area)
        bar.keystrokesAllowed = true
        let barHost = hostedPanel(RecordingBar(model: bar, preferences: preferences), appearance: .darkAqua)
        let countdown = CountdownModel()
        let countdownHost = hostedPanel(CountdownView(model: countdown), appearance: .darkAqua)
        let app = CGRect(x: 64, y: 70, width: 540, height: 338)
        let chat = CGRect(x: 628, y: 96, width: 296, height: 440)
        let selection = CGRect(x: 44, y: 52, width: 580, height: 376).integral
        let pedidos = CGPoint(x: app.minX + 60, y: app.minY + 92)
        let barSize = CGSize(width: barHost.bounds.width * 0.9, height: barHost.bounds.height * 0.9)
        var barAnchor: CGPoint?
        func barFrame() -> CGRect {
            guard let barAnchor else {
                return CGRect(x: (full.width - barSize.width) / 2, y: full.height - 24 - barSize.height, width: barSize.width, height: barSize.height)
            }
            let x = min(max(0, barAnchor.x - barSize.width / 2), full.width - barSize.width)
            return CGRect(x: x, y: min(barAnchor.y - 8, full.height - barSize.height - 6), width: barSize.width, height: barSize.height)
        }
        func barPoint(_ name: String) -> CGPoint {
            let rect = Inspector.frames[name] ?? .zero
            let frame = barFrame()
            return CGPoint(x: frame.minX + rect.midX * 0.9, y: frame.minY + rect.midY * 0.9)
        }
        let countdownFrame = CGRect(x: selection.midX - 80, y: selection.midY - 80, width: 160, height: 160)
        let cardFrame = CGRect(x: 0, y: full.height - QuickPreviewView.size.height, width: QuickPreviewView.size.width, height: QuickPreviewView.size.height)
        let preview = QuickPreviewModel.pendingRecording()
        let cardHost = hostedPanel(QuickPreviewView(model: preview))
        var keysAt: Double?
        var barShownAt: Double?
        var barHidden = false
        var selecting = false
        var hovered: CGRect?
        var hole: CGRect?
        var countdownShown = false
        var recordingAt: Double?
        var openedAt: Double?
        var cardShown = false
        let panelSurface = { (ctx: CGContext, rect: CGRect, radius: CGFloat, alpha: CGFloat) in
            ctx.saveGState()
            ctx.setAlpha(alpha)
            ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 22, color: DemoMock.color(0x000000, 0.35))
            DemoMock.fill(rect, 0x2A2C31, radius: radius, alpha: 0.92, ctx: ctx)
            ctx.restoreGState()
        }
        stage.views = [
            (barHost, { barFrame() }, { barHidden ? 0 : barShownAt.map { CGFloat(min(1, (stage.now - $0) / 0.15)) } ?? 0 }),
            (countdownHost, { countdownFrame }, { countdownShown ? 1 : 0 }),
            (cardHost, { cardFrame }, { cardShown ? 1 : 0 })
        ]
        stage.backdrop = { ctx, time in
            DemoMock.drawDesktop(ctx)
            drawMenuBar(ctx, recording: recordingAt.map { time - $0 })
            var state = DemoApp.State()
            state.page = openedAt.map { time >= $0 ? 1 : 0 } ?? 0
            DemoApp.draw(state, in: app, ctx: ctx, shadow: true)
            DemoMock.drawChat(in: chat, pasted: nil, progress: 0, ctx: ctx)
            if selecting {
                drawSelectionOverlay(hole: hole, hovered: hovered, hint: hole == nil && hovered == nil, ctx: ctx)
            }
            if recordingAt != nil {
                let border = selection.insetBy(dx: -2.5, dy: -2.5)
                ctx.saveGState()
                ctx.setStrokeColor(NSColor.systemRed.withAlphaComponent(0.9).cgColor)
                ctx.setLineWidth(2)
                ctx.setLineDash(phase: 0, lengths: [6, 4])
                ctx.stroke(border)
                ctx.restoreGState()
            }
            let barAlpha = barHidden ? 0 : barShownAt.map { CGFloat(min(1, (time - $0) / 0.15)) } ?? 0
            if barAlpha > 0 {
                let frame = barFrame().insetBy(dx: 12 * 0.9, dy: 12 * 0.9)
                panelSurface(ctx, frame, RecordingBar.radius * 0.9, barAlpha)
            }
        }
        stage.overlay = { ctx, time in
            if let keysAt, time - keysAt < 1.15 {
                let age = time - keysAt
                DemoMock.drawKeys(["⌘", "⇧", "6"], center: CGPoint(x: 480, y: 300), alpha: min(1, age / 0.15, (1.15 - age) / 0.25), ctx: ctx)
            }
        }
        await settle(0.5)
        stage.place(CGPoint(x: 700, y: 330))
        await stage.record {
            await stage.wait(0.25)
            keysAt = stage.now
            await stage.wait(0.35)
            barShownAt = stage.now
            await stage.wait(0.35)
            await stage.click(at: barPoint("recording.bar.area"), 0.55) { selecting = true }
            stage.usesCrosshair = true
            await stage.move(to: CGPoint(x: app.midX - 40, y: app.midY), 0.45) { point in
                hovered = app.contains(point) ? app : nil
            }
            await stage.wait(0.4)
            await stage.move(to: selection.origin, 0.4) { point in
                hovered = app.contains(point) ? app : nil
            }
            hovered = nil
            barHidden = true
            await stage.wait(0.08)
            await stage.move(to: CGPoint(x: selection.maxX, y: selection.maxY), 0.7) { point in
                hole = CGRect(x: selection.minX, y: selection.minY, width: point.x - selection.minX, height: point.y - selection.minY).integral
            }
            hole = selection
            stage.usesCrosshair = false
            barAnchor = CGPoint(x: selection.midX, y: selection.maxY)
            barShownAt = stage.now
            barHidden = false
            await stage.wait(0.3)
            await stage.click(at: barPoint("recording.bar.record"), 0.55) {
                barHidden = true
                selecting = false
                countdownShown = true
            }
            await stage.wait(0.45)
            for value in [3, 2, 1] {
                withAnimation(Theme.spring) { countdown.value = value }
                await stage.wait(0.6)
            }
            countdownShown = false
            countdown.value = nil
            recordingAt = stage.now
            await stage.wait(0.25)
            await stage.click(at: pedidos, 0.6) { openedAt = stage.now }
            await stage.move(to: CGPoint(x: app.midX + 60, y: app.midY + 30), 0.6)
            await stage.wait(0.3)
            let stop = recordStopPoint(stage.now - (recordingAt ?? 0))
            await stage.click(at: stop, 0.7) {
                cardShown = true
                withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) { preview.isShown = true }
            }
            let elapsed = stage.now - (recordingAt ?? 0)
            let opened = (openedAt ?? 0) - (recordingAt ?? 0)
            recordingAt = nil
            let normalized = CGPoint(x: (pedidos.x - selection.minX) / selection.width, y: (pedidos.y - selection.minY) / selection.height)
            let take = recordTake(app: app, selection: selection, opened: opened, duration: max(2, elapsed), click: normalized)
            var project = RecordingProject(frame: FrameSettings(background: BackgroundStyle.all[1], padding: 48, cornerRadius: 12))
            project.export.resolution = .p720
            project.export.fps = 30
            await stage.move(to: CGPoint(x: 300, y: 470), 0.6)
            if let stored = await take.store(project: project, temporary: temporary) {
                let thumbnail = LibraryDisk.standard.renderThumbnail(for: stored, defaultFrame: .fallback)
                preview.complete(capture: stored, thumbnail: thumbnail)
                preview.prepareVideo()
            }
            for _ in 0..<400 where preview.isPreparing {
                await stage.wait(0.05)
            }
            await stage.wait(0.5)
            await stage.move(to: CGPoint(x: 112, y: cardFrame.maxY - 36), 0.5)
            await stage.wait(0.2)
            await stage.click(at: CGPoint(x: 116, y: cardFrame.maxY - 36), 0.25) {
                withAnimation(Theme.spring) { preview.status = L10n.tr("preview.saved") }
            }
            await stage.wait(1.1)
        }
    }
}
#endif
