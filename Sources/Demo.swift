#if DEMO
import AppKit
import SwiftUI

@MainActor
enum Demo {
    nonisolated static let slowdown = 4.0
    static let rate = 12.5
    static let full = CGRect(origin: .zero, size: DemoStage.size)

    static func draw(_ image: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    static func run(_ name: String, output: String, temporary: URL) async {
        NSApp.applicationIconImage = NSImage(contentsOfFile: "Resources/AppIcon.icns")
        Inspector.hoveredFolder = -1
        for name in ["isKeyWindow", "isMainWindow", "hasKeyAppearance", "hasMainAppearance", "_hasActiveAppearance", "_hasActiveControls"] {
            let block: @convention(block) (AnyObject) -> Bool = { _ in true }
            class_replaceMethod(NSWindow.self, NSSelectorFromString(name), imp_implementationWithBlock(block), "B@:")
        }
        try? LibraryDisk.standard.prepare()
        let stage = DemoStage()
        switch name {
        case "capture": await capture(stage, temporary)
        case "editor": await editor(stage, temporary)
        case "background": await background(stage, temporary)
        case "library": await library(stage, temporary)
        case "organize": await organize(stage, temporary)
        case "cleanup": await cleanup(stage, temporary)
        case "post": await post(stage, temporary)
        case "record": await record(stage, temporary)
        case "autozoom": await autozoom(stage, temporary)
        case "webcam": await webcam(stage, temporary)
        case "export": await export(stage, temporary)
        case "hero":
            await hero(output, temporary)
            return
        case "social":
            social(output, temporary)
            return
        default: print("unknown demo")
        }
        stage.write(to: output)
        let bin = "ScrunnyDemoTrash-\(ProcessInfo.processInfo.processIdentifier)"
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent(bin))
    }

    static func social(_ output: String, _ temporary: URL) {
        let folder = URL(fileURLWithPath: output, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = temporary.appendingPathComponent("social-window.png")
        DemoMock.writePNG(size: CGSize(width: 1240, height: 700), to: source)
        let samples: [(name: String, background: String, preset: PlacementPreset)] = [
            ("graphite-bleed-right", "graphite", .bleedRight),
            ("violet-large", "violet", .large),
            ("ocean-bleed-bottom", "ocean", .bleedBottom),
            ("aurora-corner", "aurora", .corner)
        ]
        for sample in samples {
            let frame = FrameSettings(background: BackgroundStyle.style(for: sample.background), padding: 56, cornerRadius: 12)
            let metadata = CaptureMetadata(createdAt: Date(), pixelScale: 2, frame: frame, annotations: [])
            guard let model = EditorModel(source: source, metadata: metadata, captureURL: nil) else { continue }
            model.setAspect(.xCarousel)
            model.applyPreset(sample.preset)
            guard let image = model.renderFullImage() else { continue }
            let target = folder.appendingPathComponent(sample.name, isDirectory: true)
            try? FileManager.default.removeItem(at: target)
            try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            try? Slicer.png(image)?.write(to: target.appendingPathComponent("composition.png"))
            let slices = Slicer.write(image, count: 3, into: target)
            print(sample.name, image.width, "x", image.height, "slices", slices.count, slices.first.flatMap { NSImage(contentsOf: $0)?.representations.first.map { "\($0.pixelsWide)x\($0.pixelsHigh)" } } ?? "")
        }
    }

    static func settle(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    struct Sample {
        let app: String
        let name: String
        let title: String
        let hours: [Double]
        var isOrganized = true
    }

    static func seed(_ samples: [Sample], _ temporary: URL) {
        let disk = LibraryDisk.standard
        var seed = 0
        for sample in samples {
            for hours in sample.hours {
                seed += 1
                let file = temporary.appendingPathComponent(".scrunny/sample-\(seed).png")
                Inspector.sampleImage(width: 1400 + (seed % 3) * 200, height: 900, seed: seed, at: file)
                let source = CaptureSource(
                    appBundleID: sample.app, appName: sample.name, windowBundleID: sample.app, windowAppName: sample.name, windowTitle: sample.title
                )
                let frame = FrameSettings(background: BackgroundStyle.all[1 + seed % 8], padding: 56, cornerRadius: 12)
                let date = Date(timeIntervalSinceNow: -hours * 3600)
                let metadata = CaptureMetadata(createdAt: date, pixelScale: 2, frame: frame, annotations: [], source: source)
                guard let stored = try? disk.storeCapture(from: file, metadata: metadata) else { continue }
                _ = disk.renderThumbnail(for: stored, defaultFrame: .fallback)
                if sample.isOrganized {
                    _ = disk.organize(disk.organizePlan(for: [stored], rules: []))
                }
            }
        }
    }

    static func hero(_ output: String, _ temporary: URL) async {
        Inspector.seedLibrary(temporary)
        Inspector.hoveredFolder = 0
        let library = Library.shared
        library.showsList = true
        library.activate()
        let window = LibraryWindow(library: library) { _ in }
        window.setContentSize(NSSize(width: 1120, height: 780))
        window.centerTrafficLights(inBarOfHeight: 46, leading: 18)
        await settle(3)
        library.objectWillChange.send()
        await settle(0.5)
        guard let view = window.contentView?.superview, let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2240, pixelsHigh: 1560, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return }
        rep.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.retagging(with: .sRGB)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output))
        window.close()
    }

    static func libraryWindow(_ stage: DemoStage) -> LibraryWindow {
        Library.shared.showsList = false
        Library.shared.activate()
        let window = LibraryWindow(library: Library.shared) { _ in }
        window.setContentSize(DemoStage.size)
        window.centerTrafficLights(inBarOfHeight: 46, leading: 18)
        stage.views = [(window.contentView!.superview!, { full }, { 1 })]
        return window
    }

    static func editorWindow(_ stage: DemoStage, _ temporary: URL) -> EditorWindow? {
        let source = temporary.appendingPathComponent("mock.png")
        DemoMock.writePNG(size: CGSize(width: 640, height: 400), to: source)
        let metadata = CaptureMetadata(createdAt: Date(), pixelScale: 2, frame: .fallback, annotations: [])
        guard let model = EditorModel(source: source, metadata: metadata, captureURL: nil) else { return nil }
        let window = EditorWindow(model: model)
        window.setContentSize(NSSize(width: 1024, height: 640))
        window.centerTrafficLights(inBarOfHeight: EditorWindow.topBarHeight, leading: 18)
        stage.views = [(window.contentView!.superview!, { full }, { 1 })]
        return window
    }

    static func editorPoint(_ name: String, x: CGFloat) -> CGPoint {
        let frame = Inspector.frames[name] ?? .zero
        return CGPoint(x: (frame.minX + x) * 0.9375, y: frame.midY * 0.9375)
    }

    static func toolPoint(_ tool: Tool) -> CGPoint {
        editorPoint("editor.top.content", x: 19 + CGFloat(Tool.allCases.firstIndex(of: tool) ?? 0) * 34)
    }

    static func hover(_ index: Int) {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.68)) {
            Inspector.hoveredFolder = index
            Library.shared.objectWillChange.send()
        }
    }

    static func library(_ stage: DemoStage, _ temporary: URL) async {
        let library = Library.shared
        seed([
            Sample(app: "com.apple.Safari", name: "Safari", title: "Pull requests | Projeto", hours: [0.7, 3, 26, 50]),
            Sample(app: "com.apple.Safari", name: "Safari", title: "Componentes | Design", hours: [5, 30, 80]),
            Sample(app: "com.apple.Safari", name: "Safari", title: "Bolo de cenoura | Receitas", hours: [49, 120]),
            Sample(app: "com.apple.finder", name: "Finder", title: "Downloads", hours: [98, 130, 150]),
            Sample(app: "com.apple.Notes", name: "Notas", title: "Ideias", hours: [146, 170, 200]),
            Sample(app: "com.apple.Terminal", name: "Terminal", title: "zsh", hours: [240, 260])
        ], temporary)
        let window = libraryWindow(stage)
        await settle(3)
        stage.place(CGPoint(x: 640, y: 430))
        await stage.record {
            await stage.wait(0.35)
            await stage.move(to: CGPoint(x: 572, y: 205), 0.5) { if $0.y < 300, Inspector.hoveredFolder != 1 { hover(1) } }
            await stage.wait(0.55)
            await stage.move(to: CGPoint(x: 356, y: 205), 0.5) { if $0.x < 455, Inspector.hoveredFolder != 0 { hover(0) } }
            await stage.wait(0.6)
            await stage.click(at: CGPoint(x: 356, y: 205), 0.02) {
                withAnimation(Theme.spring) { library.section = .folder("Safari") }
            }
            await stage.wait(0.8)
            hover(-1)
            await stage.click(at: CGPoint(x: 924, y: 356), 0.6) { library.showsList = true }
            await stage.wait(0.95)
            await stage.click(at: CGPoint(x: 894, y: 356), 0.3) { library.showsList = false }
            await stage.wait(0.7)
            await stage.click(at: CGPoint(x: 258, y: 23), 0.6) {
                withAnimation(Theme.spring) { library.section = .all }
            }
            await stage.wait(0.7)
        }
        window.close()
    }

    static func organize(_ stage: DemoStage, _ temporary: URL) async {
        let library = Library.shared
        seed([
            Sample(app: "com.apple.Notes", name: "Notas", title: "Ideias", hours: [60, 90, 120]),
            Sample(app: "com.apple.Safari", name: "Safari", title: "Pull requests | Projeto", hours: [0.3, 2], isOrganized: false),
            Sample(app: "com.apple.finder", name: "Finder", title: "Downloads", hours: [1, 4, 6], isOrganized: false),
            Sample(app: "com.apple.Safari", name: "Safari", title: "Componentes | Design", hours: [3], isOrganized: false),
            Sample(app: "com.apple.Terminal", name: "Terminal", title: "zsh", hours: [5, 7], isOrganized: false),
            Sample(app: "com.apple.Notes", name: "Notas", title: "Lista", hours: [8], isOrganized: false)
        ], temporary)
        let window = libraryWindow(stage)
        await settle(3)
        stage.place(CGPoint(x: 560, y: 470))
        await stage.record {
            await stage.wait(0.6)
            await stage.click(at: CGPoint(x: 808, y: 356), 0.65) { library.requestOrganize() }
            await stage.wait(1.3)
            await stage.click(at: CGPoint(x: 606, y: 387), 0.5) {
                if case .organize(let plan) = library.dialog {
                    library.dismissDialog()
                    library.organize(plan)
                }
            }
            await stage.wait(0.9)
            await stage.move(to: CGPoint(x: 356, y: 205), 0.6) { if $0.y < 290, Inspector.hoveredFolder != 0 { hover(0) } }
            await stage.wait(0.7)
            await stage.move(to: CGPoint(x: 572, y: 205), 0.45) { if $0.x > 462, Inspector.hoveredFolder != 1 { hover(1) } }
            await stage.wait(0.9)
        }
        window.close()
    }

    static func cleanup(_ stage: DemoStage, _ temporary: URL) async {
        let library = Library.shared
        seed([
            Sample(app: "com.apple.finder", name: "Finder", title: "Downloads", hours: [1, 5, 20, 40, 60, 90, 900, 1000, 1100, 1300]),
            Sample(app: "com.apple.Notes", name: "Notas", title: "Ideias", hours: [60, 800, 950])
        ], temporary)
        let window = libraryWindow(stage)
        library.section = .folder("Finder")
        await settle(3)
        stage.place(CGPoint(x: 700, y: 330))
        func select(_ count: Int) {
            withAnimation(Theme.spring) { library.selection = Set(library.visible.prefix(count).map(\.id)) }
        }
        await stage.record {
            await stage.wait(0.3)
            await stage.click(at: CGPoint(x: 356, y: 190), 0.45) { select(1) }
            await stage.wait(0.3)
            await stage.click(at: CGPoint(x: 592, y: 190), 0.35) { select(2) }
            await stage.wait(0.45)
            await stage.click(at: CGPoint(x: 768, y: 563), 0.5) { library.requestTrash(library.selectedItems, title: "Apagar seleção") }
            await stage.wait(0.4)
            await stage.click(at: CGPoint(x: 582, y: 326), 0.45) {
                if case .confirmTrash(_, let items) = library.dialog {
                    library.dismissDialog()
                    library.trash(items)
                }
            }
            await stage.wait(0.5)
            await stage.click(at: CGPoint(x: 826, y: 77), 0.5) { library.requestCleanup(olderThanDays: 30) }
            await stage.wait(0.6)
            await stage.click(at: CGPoint(x: 582, y: 326), 0.45) {
                if case .confirmTrash(_, let items) = library.dialog {
                    library.dismissDialog()
                    library.trash(items)
                }
            }
            await stage.wait(0.6)
            await stage.click(at: CGPoint(x: 654, y: 564), 0.45) { library.undoLast() }
            await stage.wait(0.8)
        }
        window.close()
    }

    static func panelHost<Content: View>(_ content: Content) -> NSHostingView<AnyView> {
        let host = NSHostingView(rootView: AnyView(
            content
                .padding(14)
                .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.panel).shadow(color: Theme.shadow, radius: 10, y: 5))
                .padding(14)
                .demoPace()
        ))
        let size = host.fittingSize
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -8000, y: -8000))
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
        }
        return host
    }

    static func panelFrame(_ host: NSView, above anchor: CGPoint) -> CGRect {
        let size = CGSize(width: host.bounds.width * 0.9375, height: host.bounds.height * 0.9375)
        let x = min(max(8, anchor.x - size.width / 2), DemoStage.size.width - size.width - 8)
        return CGRect(x: x, y: anchor.y - 24 - size.height + 14 * 0.9375, width: size.width, height: size.height)
    }

    static func panelPoint(_ name: String, in frame: CGRect) -> CGPoint {
        let rect = Inspector.frames[name] ?? .zero
        return CGPoint(x: frame.minX + rect.midX * 0.9375, y: frame.minY + rect.midY * 0.9375)
    }

    static func post(_ stage: DemoStage, _ temporary: URL) async {
        guard let window = editorWindow(stage, temporary) else { return }
        let model = window.model
        model.background = BackgroundStyle.all[3]
        let format = panelHost(FormatPanel(model: model).frame(width: 280))
        let split = panelHost(SplitPanel(model: model) {}.frame(width: 300))
        await settle(1.5)
        let formatButton = editorPoint("editor.bottom.center", x: (Inspector.frames["editor.bottom.center"]?.width ?? 0) - 15)
        let splitButton = editorPoint("editor.bottom.trailing", x: 57)
        let formatFrame = panelFrame(format, above: formatButton)
        let splitFrame = panelFrame(split, above: splitButton)
        var formatShownAt: Double?
        var splitShownAt: Double?
        var slicesShownAt: Double?
        var slices: [CGImage] = []
        func fade(_ start: Double?) -> CGFloat {
            start.map { CGFloat(min(1, (stage.now - $0) / 0.12)) } ?? 0
        }
        stage.views += [
            (format, { formatShownAt == nil ? .zero : formatFrame }, { fade(formatShownAt) }),
            (split, { splitShownAt == nil ? .zero : splitFrame }, { fade(splitShownAt) })
        ]
        stage.overlay = { ctx, time in
            guard let start = slicesShownAt, !slices.isEmpty else { return }
            let t = min(1, (time - start) / 0.35)
            let eased = 1 - pow(1 - t, 3)
            ctx.setFillColor(DemoMock.color(0x08090A, 0.97 * eased))
            ctx.fill(full)
            let count = CGFloat(slices.count)
            let height: CGFloat = 400
            let width = height * CGFloat(slices[0].width) / CGFloat(max(1, slices[0].height))
            let gap = 18 * eased
            let total = width * count + gap * (count - 1)
            let top = (DemoStage.size.height - height) / 2 - 14 + 10 * (1 - eased)
            ctx.saveGState()
            ctx.setAlpha(eased)
            for (index, slice) in slices.enumerated() {
                let rect = CGRect(x: (DemoStage.size.width - total) / 2 + CGFloat(index) * (width + gap), y: top, width: width, height: height)
                ctx.saveGState()
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil))
                ctx.clip()
                draw(slice, in: rect, ctx: ctx)
                ctx.restoreGState()
                let badge = CGRect(x: rect.minX + 10, y: rect.minY + 10, width: 26, height: 26)
                DemoMock.fill(badge, 0xFFFFFF, radius: 13, ctx: ctx)
                DemoMock.text("\(index + 1)", at: CGPoint(x: badge.midX, y: badge.midY), size: 13, weight: .semibold, hex: 0x0C0D0F, centered: true, ctx: ctx)
            }
            DemoMock.text(
                "\(slices.count) fatias, numeradas na pasta da Mesa", at: CGPoint(x: DemoStage.size.width / 2, y: top + height + 26),
                size: 13, weight: .medium, hex: 0xFFFFFF, alpha: 0.85, centered: true, ctx: ctx
            )
            ctx.restoreGState()
        }
        stage.place(CGPoint(x: 600, y: 470))
        await stage.record {
            await stage.wait(0.25)
            await stage.click(at: formatButton, 0.35) { formatShownAt = stage.now }
            await stage.wait(0.25)
            for aspect in [CanvasAspect.wide, .square, .portrait, .xCarousel] {
                await stage.click(at: panelPoint("format.\(aspect.rawValue)", in: formatFrame), 0.25) { model.setAspect(aspect) }
                await stage.wait(0.3)
            }
            await stage.click(at: formatButton, 0.3) { formatShownAt = nil }
            await stage.click(at: toolPoint(.position), 0.4) { model.selectTool(.position) }
            await stage.wait(0.1)
            await stage.drag(from: CGPoint(x: 480, y: 300), to: CGPoint(x: 570, y: 268), 0.55)
            await stage.wait(0.15)
            await stage.click(at: splitButton, 0.45) { splitShownAt = stage.now }
            await stage.wait(0.35)
            await stage.click(at: panelPoint("split.save", in: splitFrame), 0.4) {
                slices = model.renderFullImage().map { Slicer.slices(of: $0, count: model.sliceCount) } ?? []
                splitShownAt = nil
                slicesShownAt = stage.now
            }
            await stage.wait(1.2)
        }
        window.close()
    }

    static func editor(_ stage: DemoStage, _ temporary: URL) async {
        guard let window = editorWindow(stage, temporary) else { return }
        let model = window.model
        await settle(1.5)
        stage.place(CGPoint(x: 640, y: 160))
        await stage.record {
            stage.usesCrosshair = true
            await stage.wait(0.35)
            await stage.drag(from: CGPoint(x: 548, y: 244), to: CGPoint(x: 680, y: 296), 0.7)
            await stage.wait(0.3)
            await stage.move(to: CGPoint(x: 400, y: 70), 0.35)
            stage.usesCrosshair = false
            await stage.click(at: toolPoint(.rectangle), 0.3) { model.selectTool(.rectangle) }
            await stage.wait(0.15)
            stage.usesCrosshair = true
            await stage.drag(from: CGPoint(x: 320, y: 195), to: CGPoint(x: 462, y: 262), 0.7)
            await stage.wait(0.3)
            await stage.move(to: CGPoint(x: 420, y: 70), 0.35)
            stage.usesCrosshair = false
            await stage.click(at: toolPoint(.pixelate), 0.3) { model.selectTool(.pixelate) }
            await stage.wait(0.15)
            stage.usesCrosshair = true
            await stage.drag(from: CGPoint(x: 322, y: 394), to: CGPoint(x: 476, y: 444), 0.8)
            await stage.wait(1.1)
        }
        window.close()
    }

    static func background(_ stage: DemoStage, _ temporary: URL) async {
        guard let window = editorWindow(stage, temporary) else { return }
        let model = window.model
        await settle(1.5)
        stage.place(CGPoint(x: 480, y: 470))
        func swatch(_ index: Int) -> CGPoint { editorPoint("editor.bottom.leading", x: 14 + CGFloat(index) * 32) }
        func pick(_ index: Int, _ duration: Double) async {
            await stage.click(at: swatch(index), duration) { withAnimation(Theme.spring) { model.background = BackgroundStyle.all[index] } }
            await stage.wait(0.45)
        }
        func slide(_ start: CGFloat, _ value: Double, _ target: Double, _ upper: Double, _ duration: Double, _ apply: @escaping (Double) -> Void) async {
            let knob = { (value: Double) in editorPoint("editor.bottom.center", x: start + 8 + 60 * value / upper) }
            let low = knob(0).x
            let high = knob(upper).x
            await stage.drag(from: knob(value), to: knob(target), duration, sends: false) { point in
                apply(min(upper, max(0, Double((point.x - low) / (high - low)) * upper)))
            }
        }
        await stage.record {
            await stage.wait(0.35)
            await pick(2, 0.6)
            await pick(3, 0.25)
            await pick(6, 0.35)
            await slide(Demo.marginSlider, 56, 120, 160, 0.7) { model.padding = $0 }
            await stage.wait(0.2)
            await slide(Demo.marginSlider, 120, 40, 160, 0.7) { model.padding = $0 }
            await stage.wait(0.2)
            await slide(Demo.cornerSlider, 12, 34, 40, 0.7) { model.cornerRadius = $0 }
            await stage.wait(1)
        }
        window.close()
    }

    static let marginSlider: CGFloat = 52
    static let cornerSlider: CGFloat = 196

    static func capture(_ stage: DemoStage, _ temporary: URL) async {
        let library = Library.shared
        let disk = LibraryDisk.standard
        let app = CGRect(x: 36, y: 44, width: 560, height: 380)
        let chat = CGRect(x: 622, y: 70, width: 302, height: 480)
        let selection = CGRect(x: 164, y: 84, width: 420, height: 328)
        var selectionEnd: CGPoint?
        var keysFrom: Double?
        var pastedAt: Double?
        var framed: CGImage?
        var flashAt: Double?
        let model = QuickPreviewModel(thumbnail: DemoMock.image(size: app.size, crop: selection.offsetBy(dx: -app.minX, dy: -app.minY)), framed: Data(), name: "x")
        var current = model
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: QuickPreviewView.size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        let corner = CGRect(x: 960 - QuickPreviewView.size.width, y: 600 - QuickPreviewView.size.height, width: QuickPreviewView.size.width, height: QuickPreviewView.size.height)
        var showsPreview = false
        stage.views = [(host, { corner }, { showsPreview ? 1 : 0 })]
        stage.backdrop = { ctx, time in
            DemoMock.drawDesktop(ctx)
            DemoMock.drawApp(in: app, ctx: ctx, shadow: true)
            let progress = pastedAt.map { min(1, (time - $0) / 0.3) } ?? 0
            DemoMock.drawChat(in: chat, pasted: framed, progress: progress, ctx: ctx)
        }
        stage.overlay = { ctx, time in
            if let end = selectionEnd {
                let rect = CGRect(x: selection.minX, y: selection.minY, width: end.x - selection.minX, height: end.y - selection.minY)
                DemoMock.drawSelection(rect, ctx: ctx)
            }
            if let keysFrom, time - keysFrom < 1.15 {
                let age = time - keysFrom
                DemoMock.drawKeys(["⌘", "⇧", "4"], center: CGPoint(x: 316, y: 515), alpha: min(1, age / 0.15, (1.15 - age) / 0.25), ctx: ctx)
            }
            if let flashAt, time - flashAt < 1.15 {
                let age = time - flashAt
                DemoMock.drawKeys(["⌘", "V"], center: CGPoint(x: chat.midX, y: chat.maxY - 82), alpha: min(1, age / 0.15, (1.15 - age) / 0.25), ctx: ctx)
            }
        }
        stage.place(CGPoint(x: 130, y: 480))
        await settle(0.5)
        await stage.record {
            await stage.wait(0.4)
            keysFrom = stage.now
            await stage.wait(0.45)
            stage.usesCrosshair = true
            await stage.drag(from: selection.origin, to: CGPoint(x: selection.maxX, y: selection.maxY), 0.95, sends: false) { selectionEnd = $0 }
            selectionEnd = nil
            stage.usesCrosshair = false
            let file = temporary.appendingPathComponent("capture.png")
            DemoMock.writePNG(size: app.size, crop: selection.offsetBy(dx: -app.minX, dy: -app.minY), to: file)
            let stored: URL? = await withCheckedContinuation { continuation in
                library.store(temporary: file, pixelScale: 2, source: nil) { url, _ in continuation.resume(returning: url) }
            }
            if let stored, let scene = disk.scene(for: stored, defaultFrame: library.defaultFrame), let png = Renderer.renderPNG(scene),
               let thumbnail = disk.renderThumbnail(for: stored, defaultFrame: library.defaultFrame) {
                framed = NSBitmapImageRep(data: png)?.cgImage
                current = QuickPreviewModel(thumbnail: thumbnail, framed: png, name: "x")
                host.rootView = AnyView(QuickPreviewView(model: current).demoPace())
                showsPreview = true
                await settle(0.2)
                withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) { current.isShown = true }
            }
            await stage.wait(1.5)
            await stage.click(at: CGPoint(x: 668, y: 520), 0.55) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { current.isShown = false }
            }
            await stage.wait(0.2)
            showsPreview = false
            flashAt = stage.now
            await stage.wait(0.3)
            pastedAt = stage.now
            await stage.wait(1.7)
        }
        window.close()
    }
}
#endif
