import AppKit
import SwiftUI

final class CursorRectView: NSView {
    var cursor: NSCursor? {
        didSet {
            if cursor !== oldValue {
                window?.invalidateCursorRects(for: self)
            }
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func resetCursorRects() {
        if let cursor {
            addCursorRect(bounds, cursor: cursor)
        }
    }
}

struct CursorRect: NSViewRepresentable {
    let cursor: NSCursor?

    func makeNSView(context: Context) -> CursorRectView {
        let view = CursorRectView()
        view.cursor = cursor
        return view
    }

    func updateNSView(_ nsView: CursorRectView, context: Context) {
        nsView.cursor = cursor
    }
}

enum PointerKind {
    case link, resize, grab, grabbing, crosshair

    var cursor: NSCursor {
        switch self {
        case .link: return .pointingHand
        case .resize: return .resizeLeftRight
        case .grab: return .openHand
        case .grabbing: return .closedHand
        case .crosshair: return .crosshair
        }
    }

    @available(macOS 15.0, *)
    var style: PointerStyle {
        switch self {
        case .link: return .link
        case .resize: return .columnResize
        case .grab: return .grabIdle
        case .grabbing: return .grabActive
        case .crosshair: return .rectSelection
        }
    }
}

struct PointerCursor: ViewModifier {
    let kind: PointerKind
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.pointerStyle(isEnabled ? kind.style : nil)
        } else {
            content.overlay(CursorRect(cursor: isEnabled ? kind.cursor : nil))
        }
    }
}

extension View {
    func pointer(_ kind: PointerKind) -> some View {
        modifier(PointerCursor(kind: kind))
    }

    func clickableCursor() -> some View {
        pointer(.link)
    }
}

struct ClickableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .clickableCursor()
    }
}

enum BackgroundCursor {
    static let enable: Void = {
        typealias Connection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard
            let handle = dlopen(nil, RTLD_NOW),
            let connection = dlsym(handle, "_CGSDefaultConnection"),
            let setProperty = dlsym(handle, "CGSSetConnectionProperty")
        else { return }
        let id = unsafeBitCast(connection, to: Connection.self)()
        _ = unsafeBitCast(setProperty, to: SetProperty.self)(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }()
}

final class AlwaysPointerView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        NSCursor.pointingHand.set()
    }

    override func mouseMoved(with event: NSEvent) {
        NSCursor.pointingHand.set()
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
    }
}

struct AlwaysPointer: NSViewRepresentable {
    func makeNSView(context: Context) -> AlwaysPointerView {
        _ = BackgroundCursor.enable
        return AlwaysPointerView()
    }

    func updateNSView(_ nsView: AlwaysPointerView, context: Context) {}
}
