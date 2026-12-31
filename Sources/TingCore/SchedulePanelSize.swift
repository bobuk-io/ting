import BobukCore
import Foundation

/// The schedule panel's size in points: the size the person dragged, as Chatta's window. ⌘+ and ⌘− change
/// the text; the panel widens only when it is narrower than the minimum width for the text scale.
/// The card fills the window, so its edges are the resize edges.
public enum SchedulePanelSize {
    public static let standard = CGSize(width: 600, height: 680)
    public static let minimum = CGSize(width: 600, height: 520)
    /// Below this height the card cannot show its header, a few rows and the footer.
    public static let floorHeight: CGFloat = 400

    /// `available` is the room on the screen: its width less margins, and the height below the panel's top.
    /// `textScale` is the panel text scale: event titles need `minimum.width` at 100 %, more when larger.
    public static func size(stored: CGSize?, available: CGSize, textScale: CGFloat = 1) -> CGSize {
        let wanted = stored ?? standard
        let width = min(max(wanted.width, minimumWidth(textScale: textScale)), available.width)
        let height = max(floorHeight, min(max(wanted.height, minimum.height), available.height))
        return CGSize(width: width, height: height)
    }

    /// The smallest size dragging may reach, never more than the screen allows.
    public static func minimumSize(available: CGSize, textScale: CGFloat = 1) -> CGSize {
        CGSize(width: min(minimumWidth(textScale: textScale), available.width),
               height: min(minimum.height, max(floorHeight, available.height)))
    }

    /// The size to remember after a drag.
    public static func stored(from size: CGSize) -> CGSize {
        CGSize(width: size.width.rounded(), height: size.height.rounded())
    }

    /// The size to remember after a drag from `before` to `after`. A side that changed takes its new rounded
    /// value; a side that did not keeps what was stored (or the standard size), so dragging only the bottom
    /// edge while ⌘+ widened the panel does not turn that widened width into a stored one.
    /// When neither side changed, the previous value stays as it was.
    public static func stored(after: CGSize, before: CGSize, previous: CGSize?) -> CGSize? {
        let (newSize, oldSize) = (stored(from: after), stored(from: before))
        let widthChanged = newSize.width != oldSize.width
        let heightChanged = newSize.height != oldSize.height
        guard widthChanged || heightChanged else { return previous }
        let base = previous ?? standard
        return CGSize(width: widthChanged ? newSize.width : base.width,
                      height: heightChanged ? newSize.height : base.height)
    }

    /// Where the panel opens in `visible`: centered near the top, or `offset` from there (up is positive) as the person
    /// dragged it, and then whole on the screen.
    public static func frame(size: CGSize, in visible: CGRect, offset: CGSize?) -> CGRect {
        let top = PanelPlacement.top(in: visible, anchor: .upper())
        let own = CGRect(x: visible.midX - size.width / 2, y: top - size.height, width: size.width, height: size.height)
        guard let offset else { return own }
        let x = max(visible.minX, min(own.minX + offset.width, visible.maxX - size.width))
        // The top stays in view when the panel is taller than the screen.
        let maxY = min(visible.maxY, max(own.maxY + offset.height, visible.minY + size.height))
        return CGRect(x: x, y: maxY - size.height, width: size.width, height: size.height)
    }

    /// How far the top center of `frame` is from the panel's own place, so that another size or screen keeps it.
    public static func offset(of frame: CGRect, in visible: CGRect) -> CGSize {
        CGSize(width: (frame.midX - visible.midX).rounded(),
               height: (frame.maxY - PanelPlacement.top(in: visible, anchor: .upper())).rounded())
    }

    /// The pane beside a view: the narrowest one, and what the view keeps, both at 100 % text.
    public static let minimumPaneWidth: CGFloat = 150
    public static let minimumViewWidth: CGFloat = 300

    /// The pane's width at 100 % text: the dragged one, or the view's own, as far as the view beside it keeps its room.
    /// `contentWidth` is what the view and the pane share.
    public static func paneWidth(stored: CGFloat?, standard: CGFloat, contentWidth: CGFloat, textScale: CGFloat = 1) -> CGFloat {
        guard let stored, stored.isFinite else { return standard }
        let widest = max(standard, (contentWidth / textScale - minimumViewWidth).rounded(.down))
        return min(max(stored, minimumPaneWidth), widest)
    }

    /// The narrowest panel for the text scale: wide enough for event titles beside the times and badges.
    public static func minimumWidth(textScale: CGFloat) -> CGFloat {
        (minimum.width * max(1, textScale)).rounded()
    }
}
