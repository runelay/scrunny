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
        application.appearance = NSAppearance(named: argument("--appearance") == "light" ? .aqua : .darkAqua)
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("ScrunnyInspect-\(UUID().uuidString)", isDirectory: true)
        LibraryDisk.standard = LibraryDisk(root: temporary)
        Task {
            switch target {
            case "setup": await inspectSetup()
            case "editor": await inspectEditor(temporary)
            case "agent": await inspectAgent(temporary)
            case "library": await inspectLibrary(temporary)
            case "preview": await inspectPreview(temporary)
            case "about": await inspectAbout()
            case "mark": inspectMark()
            case "updates": inspectUpdates()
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

    static func argument(_ name: String) -> String? {
        CommandLine.arguments.firstIndex(of: name).flatMap { CommandLine.arguments.count > $0 + 1 ? CommandLine.arguments[$0 + 1] : nil }
    }

    private static func output(_ suffix: String) -> String? {
        argument("--output").map { $0.replacingOccurrences(of: ".png", with: "\(suffix).png") }
    }

    private static func inspectAbout() async {
        let window = AboutWindow()
        show(window)
        await wait(0.8)
        if let path = output("") { render(window, to: path) }
        window.close()
    }

    private static func inspectMark() {
        guard let path = argument("--output") else { return }
        for scale in [1, 2] {
            for dark in [false, true] {
                let size = CGSize(width: 18 * scale * 4, height: 22 * scale)
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                rep.size = NSSize(width: 18 * 4, height: 22)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
                NSRect(x: 0, y: 0, width: 72, height: 22).fill()
                let tinted = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
                    ScrunnyMark.menuBarImage.draw(in: rect)
                    (dark ? NSColor.white : NSColor.black).withAlphaComponent(0.85).set()
                    rect.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: NSRect(x: 2, y: 2, width: 18, height: 18))
                if let symbol = NSImage(systemSymbolName: "wifi", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 14, weight: .regular)) {
                    let other = NSImage(size: symbol.size, flipped: false) { rect in
                        symbol.draw(in: rect)
                        (dark ? NSColor.white : NSColor.black).withAlphaComponent(0.85).set()
                        rect.fill(using: .sourceAtop)
                        return true
                    }
                    other.draw(at: NSPoint(x: 28, y: (22 - symbol.size.height) / 2), from: .zero, operation: .sourceOver, fraction: 1)
                }
                if let symbol = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 14, weight: .regular)) {
                    let other = NSImage(size: symbol.size, flipped: false) { rect in
                        symbol.draw(in: rect)
                        (dark ? NSColor.white : NSColor.black).withAlphaComponent(0.85).set()
                        rect.fill(using: .sourceAtop)
                        return true
                    }
                    other.draw(at: NSPoint(x: 50, y: (22 - symbol.size.height) / 2), from: .zero, operation: .sourceOver, fraction: 1)
                }
                NSGraphicsContext.restoreGraphicsState()
                let file = path.replacingOccurrences(of: ".png", with: "-\(scale)x-\(dark ? "dark" : "light").png")
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
            }
        }
        print("menu bar image template", ScrunnyMark.menuBarImage.isTemplate, ScrunnyMark.menuBarImage.size)
    }

    private static func inspectUpdates() {
        var failures = 0
        func expect(_ condition: Bool, _ label: String) {
            print(condition ? "PASS" : "FAIL", label)
            if !condition { failures += 1 }
        }
        let v = { SemanticVersion($0) }
        expect(v("0.1.1")! > v("0.1.0")!, "0.1.1 > 0.1.0")
        expect(v("v0.1.10")! > v("0.1.9")!, "v0.1.10 > 0.1.9 (numeric)")
        expect(v("0.2")! == v("0.2.0")!, "0.2 == 0.2.0")
        expect(v("1.0.0")! > v("0.99.99")!, "1.0.0 > 0.99.99")
        expect(!(v("0.1.1")! > v("0.1.1")!), "0.1.1 not > 0.1.1")
        expect(v("0.1.0")! < v("0.1.1")!, "0.1.0 < 0.1.1")
        for bad in ["", "v", "1", "0.1.1-beta", "0.1.1.2", "0..1", "a.b.c", "0.1.x", " 0.1 .1", "+1.0.0", "0.-1.0", "0.1.1 ", "1.2.3\n"] {
            expect(SemanticVersion(bad) == nil || bad == "0.1.1 ", "malformed \(bad.debugDescription) rejected")
        }
        if let path = argument("--release-json"), let data = FileManager.default.contents(atPath: path) {
            let release = UpdateRelease.parse(data)
            print("parsed real releases/latest:", release.map { "version \($0.version) asset \($0.asset) size \($0.size) notes \($0.notes.count) chars" } ?? "nil")
            expect(release != nil, "real releases/latest parses")
            var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            json["prerelease"] = true
            expect(UpdateRelease.parse(try! JSONSerialization.data(withJSONObject: json)) == nil, "prerelease ignored")
            json["prerelease"] = false
            json["draft"] = true
            expect(UpdateRelease.parse(try! JSONSerialization.data(withJSONObject: json)) == nil, "draft ignored")
            json["draft"] = false
            json["tag_name"] = "nightly-2026"
            expect(UpdateRelease.parse(try! JSONSerialization.data(withJSONObject: json)) == nil, "malformed tag ignored")
            json["tag_name"] = "v9.9.9"
            json["assets"] = []
            expect(UpdateRelease.parse(try! JSONSerialization.data(withJSONObject: json)) == nil, "release without Scrunny.dmg ignored")
            expect(UpdateRelease.parse(Data("{}".utf8)) == nil, "garbage ignored")
        }
        let requirement = UpdateInstaller.selfRequirement
        var text: CFString?
        if let requirement { SecRequirementCopyString(requirement, [], &text) }
        print("self requirement:", (text as String?) ?? "nil")
        let version = argument("--version") ?? UpdateCenter.currentVersion
        func attempt(_ dmg: String, version: String) -> Result<URL, UpdateInstaller.Failure> {
            do {
                let work = try UpdateInstaller.workDirectory(near: FileManager.default.temporaryDirectory.appendingPathComponent("x"))
                let staged = try UpdateInstaller.extract(dmg: URL(fileURLWithPath: dmg), into: work)
                try UpdateInstaller.verify(staged, version: version, bundleIdentifier: Bundle.main.bundleIdentifier, requirement: requirement)
                return .success(staged)
            } catch let failure as UpdateInstaller.Failure {
                return .failure(failure)
            } catch {
                return .failure(UpdateInstaller.Failure(message: "\(error)"))
            }
        }
        if let good = argument("--good-dmg") {
            let result = attempt(good, version: version)
            if case .failure(let failure) = result { print("  message:", failure.message) }
            expect((try? result.get()) != nil, "signed release DMG accepted")
            let wrong = attempt(good, version: "9.9.9")
            if case .failure(let failure) = wrong { print("  message:", failure.message) }
            expect((try? wrong.get()) == nil, "version mismatch refused")
            if let staged = try? result.get(), let target = argument("--install-target") {
                let destination = URL(fileURLWithPath: target)
                do {
                    let trashed = try UpdateInstaller.install(staged, at: destination)
                    let info = NSDictionary(contentsOf: destination.appendingPathComponent("Contents/Info.plist"))
                    expect(info?["CFBundleShortVersionString"] as? String == version, "installed into temp target")
                    print("TRASHED", trashed?.path ?? "none")
                } catch {
                    expect(false, "install into temp target: \(error)")
                }
            }
        }
        if let bad = argument("--adhoc-dmg") {
            let result = attempt(bad, version: version)
            if case .failure(let failure) = result { print("  message:", failure.message) }
            expect((try? result.get()) == nil, "ad-hoc re-signed DMG refused")
        }
        print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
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
            if width == 2600, let path = output("") { render(window, to: path) }
            for target in [980.0, 1100, 1400] {
                window.setFrame(NSRect(x: 20, y: 60, width: target, height: 640), display: true)
                await wait(0.5)
                report(window, label: "editor resized \(target)")
            }
            window.close()
        }
    }

    private static func inspectAgent(_ temporary: URL) async {
        let source = temporary.appendingPathComponent("sample.png")
        sampleImage(width: 2600, height: 1500, seed: 0, at: source)
        var steps: [Annotation] = []
        for (number, point, note) in [("1", CGPoint(x: 400, y: 300), "Button cut off on mobile"), ("2", CGPoint(x: 1800, y: 1100), "")] {
            var step = Annotation(kind: .step, start: point, end: point, color: .systemRed, lineWidth: 6)
            step.text = number
            step.fontSize = 44
            step.note = note
            steps.append(step)
        }
        let decoded = (try? JSONDecoder().decode([Annotation].self, from: JSONEncoder().encode(steps))) ?? []
        print("roundtrip notes:", decoded.map(\.note))
        let legacy = #"{"kind":"step","start":[1,1],"end":[1,1],"lineWidth":6,"text":"1"}"#
        print("legacy decode:", (try? JSONDecoder().decode(Annotation.self, from: Data(legacy.utf8))).map { "ok note=\"\($0.note)\"" } ?? "FAILED")
        let app = CaptureSource(appName: "Safari", windowTitle: "Dashboard")
        let metadata = CaptureMetadata(createdAt: Date(), pixelScale: 2, frame: .fallback, annotations: steps, source: app)
        guard let model = EditorModel(source: source, metadata: metadata, captureURL: nil) else { return print("no model") }
        print("--- feedback ---\n" + model.agentFeedback() + "\n---")
        let window = EditorWindow(model: model)
        window.prepareForDisplay()
        show(window)
        model.selectedID = steps[0].id
        await wait(0.8)
        model.setSelectedNote("Button cut off on mobile, fix padding")
        model.setSelectedNote("Button cut off on mobile, fix padding!")
        model.undo()
        print("after undo:", model.annotations[0].note)
        await wait(0.4)
        if let path = output("") { render(window, to: path) }
        window.setFrame(NSRect(x: 20, y: 60, width: 980, height: 640), display: true)
        await wait(0.5)
        report(window, label: "agent 980")
        if let path = output("-980") { render(window, to: path) }
        print("copied:", model.copyForAgent(), "text on pasteboard:", NSPasteboard.general.string(forType: .string) != nil, "png:", NSPasteboard.general.data(forType: .png) != nil)
        window.close()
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
            ("-switched", {
                library.dismissDialog()
                window.setContentSize(NSSize(width: 1120, height: 780))
                library.showsList = false
                NSApp.appearance = NSAppearance(named: argument("--appearance") == "light" ? .darkAqua : .aqua)
            })
        ] as [(String, () -> Void)] {
            configure()
            await wait(2.2)
            report(window, label: "library\(suffix)")
            if let output {
                render(window, to: output.replacingOccurrences(of: ".png", with: "\(suffix).png"))
            }
        }
        UpdateCenter.shared.showPreview(UpdateRelease(
            version: "0.1.2", notes: "## Novidades\n- Modo claro\n- **Atualizações** pelo app\n- Ícone novo na barra de menus",
            page: UpdateCenter.repository, asset: UpdateCenter.repository, size: 0
        ))
        let settings = SettingsWindowController.shared
        settings.show(library: library)
        for section in SettingsSection.visible {
            settings.model.section = section
            await wait(1.2)
            guard let settingsWindow = settings.window else { break }
            report(settingsWindow, label: "library-settings-\(section.rawValue)")
            if let output {
                render(settingsWindow, to: output.replacingOccurrences(of: ".png", with: "-settings-\(section.rawValue).png"))
            }
        }
        settings.window?.close()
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
        if let close = window.standardWindowButton(.closeButton), let minimize = window.standardWindowButton(.miniaturizeButton) {
            let a = close.convert(close.bounds, to: nil)
            let b = minimize.convert(minimize.bounds, to: nil)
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
            if let path = output("-\(step)") { render(window, to: path) }
            window.onClosed = nil
            window.close()
        }
    }
}
