import AppKit
import SwiftUI

/// Behind the header: a drag moves the panel, a double-click brings it back to its own place.
struct ScheduleDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) {}

    /// Moves the panel itself and not with `performDrag`: the panel is not movable for macOS, so its hidden title bar
    /// takes no clicks from the tabs and no screen edge tiles it.
    final class Area: NSView {
        /// On the screen: a point in the window would move along with it.
        var pointer: () -> NSPoint = { NSEvent.mouseLocation }
        private var start: (pointer: NSPoint, origin: NSPoint)?
        private var moves = false
        /// A click that slips by less moves nothing.
        private static let threshold: CGFloat = 3

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let panel = window as? SchedulePanel else { return }
            moves = false
            guard event.clickCount < 2 else {
                start = nil
                panel.onResetPlace?()
                return
            }
            start = (pointer(), panel.frame.origin)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start, let window else { return }
            let now = pointer()
            let (dx, dy) = (now.x - start.pointer.x, now.y - start.pointer.y)
            guard moves || hypot(dx, dy) >= Self.threshold else { return }
            moves = true
            window.setFrameOrigin(NSPoint(x: start.origin.x + dx, y: start.origin.y + dy))
        }

        override func mouseUp(with event: NSEvent) {
            if moves { (window as? SchedulePanel)?.onMoved?() }
            (start, moves) = (nil, false)
        }
    }
}
