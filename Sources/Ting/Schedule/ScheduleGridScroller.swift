import AppKit
import SwiftUI
import TingCore

/// How many events each day of the grid has out of view, for the marks at its edges. Observed by them alone and set only
/// when a count changes: a scroll redraws no part of the grid.
@MainActor
@Observable
final class ScheduleGridMarks {
    fileprivate(set) var counts: [Date: ScheduleHiddenEvents.Counts] = [:]
}

/// Where the hour grid of Day and Week is scrolled: kept in hours, so that another week, another size or all-day events
/// over it leave every hour in its place.
@MainActor
final class ScheduleGridScroller {
    fileprivate(set) weak var scrollView: NSScrollView?
    /// The hour at the top edge, under the all-day events; below 0 when they stand above midnight.
    private var top: CGFloat = 0
    /// Set once the events are read, as the all-day ones move the start, or the person scrolls.
    private var startedWith: ScheduleGridWatcher.Start?
    private var revealed: String?
    private var clicked: String?
    let marks = ScheduleGridMarks()
    /// The grid as it was last laid out.
    private var shown: ScheduleGridWatcher?

    /// The room a mark takes at the edge, at 100 % text: an event that a mark brings in view stops clear of the next one.
    static let markHeight: CGFloat = 18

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
            top = CGFloat(min(watcher.start.hour, 24 - watcher.start.shown)) - covered
            revealed = nil
            clicked = nil
            if watcher.isLoaded { startedWith = watcher.start }
        }
        if watcher.focusedHours == nil, watcher.isLoaded { revealed = nil }
        if let id = watcher.focusedID, id != revealed, let event = watcher.focusedHours {
            revealed = id
            if id != clicked {
                top = Self.top(showing: event, from: top, visible: scrollView.contentView.bounds.height / watcher.hourHeight,
                               covered: covered)
            }
        }
        clicked = nil
        shown = watcher
        scroll(scrollView, watcher)
        countHidden()
    }

    /// Puts `top` at the upper edge, as far as the day goes.
    private func scroll(_ scrollView: NSScrollView, _ watcher: ScheduleGridWatcher) {
        let clip = scrollView.contentView
        let y = max(-watcher.covered, min(top * watcher.hourHeight, 24 * watcher.hourHeight - clip.bounds.height))
        guard abs(clip.bounds.minY - y) > 0.5 else { return }
        clip.setBoundsOrigin(NSPoint(x: clip.bounds.minX, y: y))
        scrollView.reflectScrolledClipView(clip)
    }

    /// The hours between the all-day events and the lower edge.
    private var visibleHours: ClosedRange<Double>? {
        guard let clip = scrollView?.contentView.bounds, let shown, shown.hourHeight > 0 else { return nil }
        return ScheduleHiddenEvents.visibleHours(top: clip.minY / shown.hourHeight, height: clip.height / shown.hourHeight,
                                                 covered: shown.covered / shown.hourHeight)
    }

    /// Half a point, which is also as exact as the grid is scrolled.
    private static func tolerance(_ watcher: ScheduleGridWatcher) -> Double { 0.5 / watcher.hourHeight }

    /// After every scroll, by hand or not, and every layout.
    fileprivate func countHidden() {
        var counts: [Date: ScheduleHiddenEvents.Counts] = [:]
        if let shown, let visible = visibleHours {
            counts = shown.blocks.mapValues { ScheduleHiddenEvents.counts($0, visible: visible, tolerance: Self.tolerance(shown)) }
        }
        if marks.counts != counts { marks.counts = counts }
    }

    /// A click on a mark: scrolls the nearest event past `edge` of `day` into view and does nothing else. `margin` is the
    /// height of a mark.
    func reveal(_ edge: ScheduleHiddenEvents.Edge, of day: Date, margin: CGFloat) {
        guard let scrollView, let shown, let visible = visibleHours,
              let event = ScheduleHiddenEvents.nearest(shown.blocks[day] ?? [], past: edge, of: visible, tolerance: Self.tolerance(shown))
        else { return }
        let (margin, clip) = (margin / shown.hourHeight, scrollView.contentView)
        top = Self.top(showing: event.lowerBound...(event.upperBound + margin), from: clip.bounds.minY / shown.hourHeight,
                       visible: clip.bounds.height / shown.hourHeight, covered: shown.covered / shown.hourHeight + margin)
        scroll(scrollView, shown)
        scrolled(shown)
    }

    fileprivate func scrolled(_ watcher: ScheduleGridWatcher) {
        guard let scrollView, watcher.hourHeight > 0 else { return }
        top = scrollView.contentView.bounds.minY / watcher.hourHeight
        startedWith = watcher.start
    }
}

/// Finds the grid's scroll view, puts it on its hour and listens to it.
struct ScheduleGridWatcher: NSViewRepresentable {
    /// The grid goes back to `hour` when any of these changes.
    struct Start: Equatable {
        var hour: Int
        var shown: Int
        /// `ScheduleModel.gridStarts`.
        var count: Int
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
    /// The hours that the timed events of each day take in its column.
    let blocks: [Date: [ClosedRange<Double>]]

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
        private var observers: [NSObjectProtocol] = []

        func attach(to scrollView: NSScrollView?) {
            guard let scrollView, let watcher else { return }
            // A scroller with its own width would push the columns away from their day names.
            scrollView.scrollerStyle = .overlay
            if watcher.scroller.scrollView !== scrollView {
                watcher.scroller.scrollView = scrollView
                observers.forEach(NotificationCenter.default.removeObserver)
                let clip = scrollView.contentView
                clip.postsBoundsChangedNotifications = true
                observers = [
                    // Only what the person scrolls.
                    NotificationCenter.default.addObserver(
                        forName: NSScrollView.didLiveScrollNotification, object: scrollView, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated {
                            guard let watcher = self?.watcher else { return }
                            watcher.scroller.scrolled(watcher)
                        }
                    },
                    // Also a key, T or a mark.
                    NotificationCenter.default.addObserver(
                        forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { self?.watcher?.scroller.countHidden() }
                    },
                ]
            }
            watcher.scroller.update(watcher)
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}
