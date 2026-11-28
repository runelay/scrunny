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

struct ClickableCursor: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.pointerStyle(isEnabled ? .link : nil)
        } else {
            content.overlay(CursorRect(cursor: isEnabled ? .pointingHand : nil))
        }
    }
}

extension View {
    func clickableCursor() -> some View {
        modifier(ClickableCursor())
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
