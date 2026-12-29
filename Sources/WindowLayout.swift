import AppKit
import SwiftUI

extension NSWindow {
    func host<Content: View>(_ view: Content) {
        let hosting = NSHostingView(rootView: view.localizedRoot().demoPace())
        hosting.sizingOptions = []
        hosting.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView(frame: NSRect(origin: .zero, size: contentRect(forFrameRect: frame).size))
        container.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: container.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        contentView = container
    }

    static var visibleFrameUnderMouse: NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        return screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
    }

    func center(size: NSSize, in visible: NSRect) {
        let width = min(size.width, visible.width)
        let height = min(size.height, visible.height)
        setFrame(
            NSRect(x: (visible.midX - width / 2).rounded(), y: (visible.midY - height / 2).rounded(), width: width, height: height),
            display: true
        )
    }

    func keepInsideVisibleFrame() {
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { return }
        var target = frame
        target.size.width = min(target.width, visible.width)
        target.size.height = min(target.height, visible.height)
        target.origin.x = min(max(target.minX, visible.minX), visible.maxX - target.width)
        target.origin.y = min(max(target.minY, visible.minY), visible.maxY - target.height)
        if target != frame {
            setFrame(target, display: true)
        }
    }

    func keepTrafficLightsCentered(inBarOfHeight height: CGFloat, leading: CGFloat) -> [NSObjectProtocol] {
        centerTrafficLights(inBarOfHeight: height, leading: leading)
        let names = [
            NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
            NSWindow.didExitFullScreenNotification, NSWindow.didChangeBackingPropertiesNotification
        ]
        return names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: self, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.centerTrafficLights(inBarOfHeight: height, leading: leading) }
            }
        }
    }

    func centerTrafficLights(inBarOfHeight height: CGFloat, leading: CGFloat) {
        guard !styleMask.contains(.fullScreen) else { return }
        standardWindowButton(.zoomButton)?.isHidden = true
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton].compactMap(standardWindowButton)
        guard let container = buttons.first?.superview?.superview else { return }
        container.frame = NSRect(x: 0, y: frame.height - height, width: frame.width, height: height)
        for (index, button) in buttons.enumerated() {
            button.superview?.frame = container.bounds
            button.setFrameOrigin(NSPoint(
                x: leading + CGFloat(index) * (button.frame.width + 6),
                y: ((height - button.frame.height) / 2).rounded()
            ))
        }
    }
}

final class WindowDragView: NSView {
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.performZoom(nil)
        } else {
            window?.performDrag(with: event)
        }
    }
}

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragView { WindowDragView() }
    func updateNSView(_ nsView: WindowDragView, context: Context) {}
}

struct CenteredBarLayout: Layout {
    var spacing: CGFloat = 16
    var minimumLeading: CGFloat = 120

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let ideal = sizes.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(0, sizes.count - 1))
        return CGSize(width: proposal.width ?? ideal, height: proposal.height ?? sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let leading = subviews[0].sizeThatFits(.unspecified).width
        let center = subviews[1].sizeThatFits(.unspecified).width
        let trailing = subviews[2].sizeThatFits(.unspecified).width
        var centerX = bounds.midX - center / 2
        var leadingWidth = min(leading, centerX - spacing - bounds.minX)
        let fits = leadingWidth >= min(leading, minimumLeading) && centerX + center + spacing <= bounds.maxX - trailing
        if !fits {
            leadingWidth = max(0, min(leading, bounds.width - center - trailing - spacing * 2))
            let gap = max(spacing, (bounds.width - leadingWidth - center - trailing) / 2)
            centerX = bounds.minX + leadingWidth + gap
        }
        let place = { (index: Int, x: CGFloat, width: CGFloat) in
            subviews[index].place(
                at: CGPoint(x: x, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: width, height: bounds.height)
            )
        }
        place(0, bounds.minX, leadingWidth)
        place(1, centerX, center)
        place(2, bounds.maxX - trailing, trailing)
    }
}

extension View {
    func demoPace() -> some View {
        #if DEMO
        transaction { $0.animation = $0.animation?.speed(1 / Demo.slowdown) }
        #else
        self
        #endif
    }

    @ViewBuilder
    func inspectFrame(_ name: String) -> some View {
        if Inspector.isActive {
            background(GeometryReader { proxy in
                Color.clear.onChange(of: proxy.frame(in: .global)) { Inspector.frames[name] = $0 }
                    .onAppear { Inspector.frames[name] = proxy.frame(in: .global) }
            })
        } else {
            self
        }
    }
}
