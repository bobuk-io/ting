import AppKit
import SwiftUI

/// Where the hour grid of Day and Week is scrolled: kept in hours, so that another week, another size or all-day events
/// over it leave every hour in its place.
@MainActor
final class ScheduleGridScroller {
    fileprivate(set) weak var scrollView: NSScrollView?
    /// The hour at the top edge, under the all-day events; below 0 when they stand above midnight.
    private var top: CGFloat = 0
    private var startedWith: ScheduleGridWatcher.Start?
    /// The start waits for the events: the all-day ones move it down.
    private var isStarting = false
    private var revealed: String?
    private var clicked: String?

    /// A click does not scroll: the second one of a double-click would fall on something else.
    func click(_ id: String) { clicked = id }

    /// Just far enough for the whole event, or for its start if it is longer than the view. `covered` of the `visible`
    /// hours lie under the all-day events.
    nonisolated static func top(showing event: ClosedRange<Double>, from top: Double, visible: Double, covered: Double = 0) -> Double {
        let start = event.lowerBound - covered
        return start < top ? start : max(top, min(start, event.upperBound - visible))
    }

    fileprivate func update(_ watcher: ScheduleGridWatcher) {
        guard let scrollView, watcher.hourHeight > 0 else { return }
        let covered = watcher.covered / watcher.hourHeight
        if startedWith != watcher.start {
            startedWith = watcher.start
            isStarting = true
        }
        if isStarting {
            top = CGFloat(min(watcher.start.hour, 24 - watcher.start.shown)) - covered
            revealed = nil
            isStarting = !watcher.isLoaded
        }
        if watcher.focusedID == nil { revealed = nil }
        if let id = watcher.focusedID, id != revealed, let event = watcher.focusedHours {
            revealed = id
            if id != clicked {
                top = Self.top(showing: event, from: top, visible: scrollView.contentView.bounds.height / watcher.hourHeight,
                               covered: covered)
            }
        }
        clicked = nil
        let clip = scrollView.contentView
        // Lets the first hours out from under the all-day events.
        scrollView.automaticallyAdjustsContentInsets = false
        if scrollView.contentInsets.top != watcher.covered { scrollView.contentInsets.top = watcher.covered }
        let y = max(-watcher.covered, min(top * watcher.hourHeight, 24 * watcher.hourHeight - clip.bounds.height))
        guard abs(clip.bounds.minY - y) > 0.5 else { return }
        clip.setBoundsOrigin(NSPoint(x: clip.bounds.minX, y: y))
        scrollView.reflectScrolledClipView(clip)
    }

    fileprivate func scrolled(hourHeight: CGFloat) {
        guard let scrollView, hourHeight > 0 else { return }
        top = scrollView.contentView.bounds.minY / hourHeight
        isStarting = false
    }
}

/// Finds the grid's scroll view, puts it on its hour and listens to it.
struct ScheduleGridWatcher: NSViewRepresentable {
    /// The grid goes back to `hour` when any of these changes.
    struct Start: Equatable {
        var hour: Int
        var shown: Int
        /// Counts the openings that did not keep the place.
        var opening: Int
    }

    let scroller: ScheduleGridScroller
    let start: Start
    let hourHeight: CGFloat
    /// The height of the all-day events, which lie over the top of the grid.
    let covered: CGFloat
    let isLoaded: Bool
    let focusedID: String?
    /// nil for an all-day event and before the event is read.
    let focusedHours: ClosedRange<Double>?

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        coordinator.watcher = self
        // After this update's layout.
        DispatchQueue.main.async { coordinator.attach(to: view.enclosingScrollView) }
    }

    @MainActor
    final class Coordinator {
        var watcher: ScheduleGridWatcher?
        private var observer: NSObjectProtocol?

        func attach(to scrollView: NSScrollView?) {
            guard let scrollView, let watcher else { return }
            // A scroller with its own width would push the columns away from their day names.
            scrollView.scrollerStyle = .overlay
            if watcher.scroller.scrollView !== scrollView {
                watcher.scroller.scrollView = scrollView
                if let observer { NotificationCenter.default.removeObserver(observer) }
                // Only what the person scrolls.
                observer = NotificationCenter.default.addObserver(
                    forName: NSScrollView.didLiveScrollNotification, object: scrollView, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let watcher = self?.watcher else { return }
                        watcher.scroller.scrolled(hourHeight: watcher.hourHeight)
                    }
                }
            }
            watcher.scroller.update(watcher)
        }

        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
}
