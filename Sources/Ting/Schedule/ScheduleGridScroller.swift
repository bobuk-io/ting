import AppKit
import SwiftUI

/// Where the hour grid of Day and Week is scrolled: kept in hours, so that another week, another size or an all-day
/// event above it leaves the same hour at the top.
@MainActor
final class ScheduleGridScroller {
    fileprivate(set) weak var scrollView: NSScrollView?
    private var top: CGFloat = 0
    private var startedWith: ScheduleGridWatcher.Start?
    private var revealed: String?
    private var clicked: String?

    /// A click does not scroll: the second one of a double-click would fall on something else.
    func click(_ id: String) { clicked = id }

    /// Just far enough for the whole event, or for its start if it is longer than the view.
    nonisolated static func top(showing event: ClosedRange<Double>, from top: Double, visible: Double) -> Double {
        if event.lowerBound < top { return event.lowerBound }
        return max(top, min(event.lowerBound, event.upperBound - visible))
    }

    fileprivate func update(_ watcher: ScheduleGridWatcher) {
        guard let scrollView, watcher.hourHeight > 0 else { return }
        if startedWith != watcher.start {
            startedWith = watcher.start
            top = CGFloat(min(watcher.start.hour, 24 - watcher.start.shown))
            revealed = nil
        }
        if watcher.focusedID == nil { revealed = nil }
        if let id = watcher.focusedID, id != revealed, let event = watcher.focusedHours {
            revealed = id
            if id != clicked {
                top = Self.top(showing: event, from: top, visible: scrollView.contentView.bounds.height / watcher.hourHeight)
            }
        }
        clicked = nil
        let clip = scrollView.contentView
        let y = min(top * watcher.hourHeight, max(0, 24 * watcher.hourHeight - clip.bounds.height))
        guard abs(clip.bounds.minY - y) > 0.5 else { return }
        clip.setBoundsOrigin(NSPoint(x: clip.bounds.minX, y: y))
        scrollView.reflectScrolledClipView(clip)
    }

    fileprivate func scrolled(hourHeight: CGFloat) {
        guard let scrollView, hourHeight > 0 else { return }
        top = scrollView.contentView.bounds.minY / hourHeight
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
