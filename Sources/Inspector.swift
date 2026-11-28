import AppKit
import SwiftUI

@MainActor
enum Inspector {
    nonisolated(unsafe) static var isActive = false
    static var frames: [String: CGRect] = [:]
    static var hoveredFolder = 0

    static func forcesHover(_ index: Int) -> Bool {
        isActive && index == hoveredFolder
    }

    static func runIfRequested() {
        guard let index = CommandLine.arguments.firstIndex(of: "--inspect"), CommandLine.arguments.count > index + 1 else { return }
        isActive = true
        setvbuf(stdout, nil, _IOLBF, 0)
        let target = CommandLine.arguments[index + 1]
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("ScrunnyInspect-\(UUID().uuidString)", isDirectory: true)
        LibraryDisk.standard = LibraryDisk(root: temporary)
        Task {
            switch target {
            case "setup": await inspectSetup()
            case "editor": await inspectEditor(temporary)
            case "library": await inspectLibrary(temporary)
            case "preview": await inspectPreview(temporary)
            #if DEMO
            case "demo":
                let arguments = CommandLine.arguments
                await Demo.run(arguments[index + 2], output: arguments[index + 3], temporary: temporary)
            #endif
            default: print("unknown target")
            }
            try? FileManager.default.removeItem(at: temporary)
            exit(0)
        }
        application.run()
    }

    private static func wait(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private static func show(_ window: NSWindow) {
        window.alphaValue = 0.02
        window.ignoresMouseEvents = true
        if CommandLine.arguments.contains("--key") {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            window.orderFrontRegardless()
        }
    }

    static func sampleImage(width: Int, height: Int, seed: Int, at url: URL) {
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        ctx.setFillColor(BackgroundStyle.rgb(seed % 2 == 0 ? 0xF4F5F7 : 0x1B1D22).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for line in 0..<14 {
            let tone: UInt32 = line == 13 ? [0x4F7BFF, 0xFF4E8A, 0x3CC6A4, 0xFF9A3C][seed % 4] : (seed % 2 == 0 ? 0xC9CDD6 : 0x3A3F48)
            ctx.setFillColor(BackgroundStyle.rgb(tone).cgColor)
            let length = width / 3 + (line * 137 + seed * 71) % (width / 2)
            ctx.fill(CGRect(x: width / 12, y: height / 16 + line * height / 16, width: length, height: height / 40))
        }
        guard let image = ctx.makeImage() else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func inspectEditor(_ temporary: URL) async {
        let source = temporary.appendingPathComponent("sample.png")
        for (width, height) in [(600, 400), (2600, 1500), (5000, 3200)] {
            sampleImage(width: width, height: height, seed: 0, at: source)
            let metadata = CaptureMetadata(createdAt: Date(), pixelScale: 2, frame: .fallback, annotations: [])
            guard let model = EditorModel(source: source, metadata: metadata, captureURL: nil) else { continue }
            let window = EditorWindow(model: model)
            window.prepareForDisplay()
            show(window)
            await wait(0.8)
            report(window, label: "editor \(width)x\(height)")
            for target in [980.0, 1100, 1400] {
                window.setFrame(NSRect(x: 20, y: 60, width: target, height: 640), display: true)
                await wait(0.5)
                report(window, label: "editor resized \(target)")
            }
            window.close()
        }
    }

    static func seedLibrary(_ temporary: URL) {
        let disk = LibraryDisk.standard
        try? disk.prepare()
        let samples: [(app: String, name: String, title: String?, count: Int)] = [
            ("com.apple.Safari", "Safari", "Pull requests | Projeto", 5),
            ("com.apple.Safari", "Safari", "Componentes | Design", 4),
            ("com.apple.Safari", "Safari", "Bolo de cenoura | Receitas", 2),
            ("com.apple.finder", "Finder", "Downloads", 3),
            ("com.apple.Notes", "Notas", "Ideias", 4),
            ("com.apple.Terminal", "Terminal", "zsh", 2),
            ("com.apple.MobileSMS", "Mensagens", "Equipe", 3)
        ]
        var seed = 0
        for sample in samples {
            for _ in 0..<sample.count {
                seed += 1
                let file = temporary.appendingPathComponent(".scrunny/sample-\(seed).png")
                sampleImage(width: 1400 + (seed % 3) * 200, height: 900, seed: seed, at: file)
                let source = CaptureSource(appBundleID: sample.app, appName: sample.name, windowBundleID: sample.app, windowAppName: sample.name, windowTitle: sample.title)
                let frame = FrameSettings(background: BackgroundStyle.all[1 + seed % 8], padding: 56, cornerRadius: 12)
                let date = Date(timeIntervalSinceNow: -Double(seed * seed) * 2400)
                let metadata = CaptureMetadata(createdAt: date, pixelScale: 2, frame: frame, annotations: [], source: source)
                if let stored = try? disk.storeCapture(from: file, metadata: metadata), seed % 9 != 0 {
                    _ = disk.organize(disk.organizePlan(for: [stored], rules: []))
                }
            }
        }
        _ = try? disk.createFolder(named: "Arquivo")
    }

    private static func inspectLibrary(_ temporary: URL) async {
        seedLibrary(temporary)
        let library = Library.shared
        let output = CommandLine.arguments.firstIndex(of: "--output").flatMap { CommandLine.arguments.count > $0 + 1 ? CommandLine.arguments[$0 + 1] : nil }
        library.activate()
        let window = LibraryWindow(library: library) { _ in }
        window.setContentSize(NSSize(width: 1120, height: 780))
        window.prepareForDisplay()
        show(window)
        for (suffix, configure) in [
            ("", { library.showsList = true }),
            ("-grid", { library.showsList = false }),
            ("-folder", { library.showsList = true; library.section = .folder("Safari") }),
            ("-empty", { library.section = .folder("Arquivo") }),
            ("-settings", { library.present(.settings) })
        ] as [(String, () -> Void)] {
            configure()
            await wait(2.2)
            report(window, label: "library\(suffix)")
            if let output {
                render(window, to: output.replacingOccurrences(of: ".png", with: "\(suffix).png"))
            }
        }
        window.close()
    }

    private static func inspectPreview(_ temporary: URL) async {
        let disk = LibraryDisk.standard
        try? disk.prepare()
        let output = CommandLine.arguments.firstIndex(of: "--output").flatMap { CommandLine.arguments.count > $0 + 1 ? CommandLine.arguments[$0 + 1] : nil }
        for (index, size) in [(1600, 1000), (2600, 300), (400, 1800)].enumerated() {
            let file = temporary.appendingPathComponent("sample.png")
            sampleImage(width: size.0, height: size.1, seed: index, at: file)
            let metadata = CaptureMetadata(createdAt: Date(), pixelScale: 2, frame: .fallback, annotations: [])
            guard
                let url = try? disk.storeCapture(from: file, metadata: metadata),
                let thumbnail = disk.renderThumbnail(for: url, defaultFrame: .fallback)
            else { continue }
            let model = QuickPreviewModel(thumbnail: thumbnail, framed: Data(), name: "x")
            model.isShown = true
            let host = QuickPreviewHost(rootView: QuickPreviewView(model: model))
            host.frame = NSRect(origin: .zero, size: QuickPreviewView.size)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            show(window)
            await wait(0.8)
            if let output {
                render(window, to: output.replacingOccurrences(of: ".png", with: "-\(index).png"))
            }
            window.orderOut(nil)
        }
        let preview = QuickPreview()
        let before = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let file = temporary.appendingPathComponent("sample.png")
        sampleImage(width: 800, height: 500, seed: 1, at: file)
        guard let image = ImageLoading.full(file) else { return }
        let model = QuickPreviewModel(thumbnail: image, framed: Data(), name: "x")
        preview.show(model, on: NSWindow.visibleFrameUnderMouse)
        for second in 0..<8 {
            await wait(1)
            let panels = NSApp.windows.filter { $0 is QuickPreviewPanel && $0.isVisible }
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
            print("t", second + 1, "panels", panels.count, panels.first.map { "\($0.frame) key \($0.isKeyWindow)" } ?? "", "appActive", NSApp.isActive, "frontUnchanged", front == before)
        }
    }

    private static func render(_ window: NSWindow, to path: String) {
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private static func report(_ window: NSWindow, label: String) {
        let visible = NSWindow.visibleFrameUnderMouse
        print("==", label, "window", window.frame, "midX-visibleMidX", window.frame.midX - visible.midX, "midY-visibleMidY", window.frame.midY - visible.midY)
        for (name, frame) in frames.sorted(by: { $0.key < $1.key }) {
            print("  ", name, "x", frame.minX, "w", frame.width, "centerOffset", frame.midX - window.frame.width / 2, "midY", frame.midY)
        }
        if let close = window.standardWindowButton(.closeButton), let zoom = window.standardWindowButton(.zoomButton) {
            let a = close.convert(close.bounds, to: nil)
            let b = zoom.convert(zoom.bounds, to: nil)
            print("   lights x", a.minX, "to", b.maxX, "midY from top", window.frame.height - a.midY)
        }
        if let top = frames["editor.top.content"], let root = window.contentView?.superview {
            let point = NSPoint(x: top.minX + 20, y: window.frame.height - top.midY)
            print("   hit at first tool:", root.hitTest(point).map { String(describing: type(of: $0)) } ?? "nil")
        }
    }

    private static func inspectSetup() async {
        for step in SetupStep.allCases {
            let model = SetupModel(step: step, isRepair: false)
            let window = SetupWindow(model: model)
            show(window)
            if CommandLine.arguments.contains("--helper") {
                model.onHelperNeeded?(step == .screen)
            }
            for tick in 0..<4 {
                await wait(0.6)
                model.requestedScreenAccess = tick > 0
                model.showsResetHelp = tick > 1
                if step == .test, tick == 1 {
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("scrunny-inspect.png")
                    sampleImage(width: 1200, height: 1200, seed: 1, at: url)
                    if let image = ImageLoading.full(url) {
                        let metadata = CaptureMetadata(createdAt: Date(), pixelScale: 2, frame: .fallback, annotations: [])
                        model.receive(SetupModel.TestCapture(image: image, imageSize: CGSize(width: 1200, height: 1200), metadata: metadata, url: nil))
                    }
                    try? FileManager.default.removeItem(at: url)
                }
                print("setup", step, "tick", tick, "window", window.frame, "step", frames["setup.step"] ?? .zero)
            }
            window.onClosed = nil
            window.close()
        }
    }
}
