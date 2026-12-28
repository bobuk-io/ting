import AppKit
import SwiftUI

/// Keeps the Schedule list in place while days are added or let go above what is on screen, and tells when an end
/// is near. SwiftUI's own scroll view would jump by the height of what changed above.
@MainActor
final class ScheduleListScroller {
    nonisolated static let space = "schedule-list"
    fileprivate(set) weak var scrollView: NSScrollView?
    /// Where each day is in the list.
    private var frames: [Date: CGRect] = [:]
    /// The day on screen when more days were asked for: it keeps its place.
    private var held: Date?
    /// A day to bring in view once it is laid out.
    private var awaited: Date?

    /// The row just clicked. The list does not scroll to it: the second click of a double-click would fall on another.
    var clicked: String?

    func place(_ day: Date, at frame: CGRect) {
        let old = frames.updateValue(frame, forKey: day)
        if day == held, let old, abs(frame.minY - old.minY) > 0.5, let scrollView {
            scroll(to: scrollView.contentView.bounds.minY + frame.minY - old.minY)
        }
        if day == awaited { reveal(day) }
    }

    func hold() { held = visibleDay }

    /// Scrolls just enough to show the whole day, or its start if it is longer than the view.
    func reveal(_ day: Date) {
        guard let frame = frames[day], let shown = scrollView?.contentView.bounds else {
            awaited = day
            return
        }
        awaited = nil
        guard frame.minY < shown.minY || frame.maxY > shown.maxY else { return }
        scroll(to: frame.minY < shown.minY ? frame.minY : min(frame.minY, frame.maxY - shown.height))
    }

    private func scroll(to y: CGFloat) {
        guard let scrollView else { return }
        let clip = scrollView.contentView
        clip.setBoundsOrigin(NSPoint(x: clip.bounds.minX, y: y))
        scrollView.reflectScrolledClipView(clip)
    }

    fileprivate func keep(_ days: [Date]) {
        let days = Set(days)
        frames = frames.filter { days.contains($0.key) }
    }

    /// The day at the top of the view.
    var visibleDay: Date? {
        guard let y = scrollView?.contentView.bounds.minY else { return nil }
        return frames.filter { $0.value.minY <= y + 24 }.max { $0.value.minY < $1.value.minY }?.key ?? frames.keys.min()
    }

    /// The end with less than a page left, the later one first.
    fileprivate func nearEnd() -> (sign: Int, day: Date)? {
        guard let scrollView, let height = scrollView.documentView?.frame.height, let day = visibleDay else { return nil }
        let shown = scrollView.contentView.bounds
        guard shown.height > 0 else { return nil }
        let sign = height - shown.maxY < shown.height ? 1 : (shown.minY < shown.height / 2 ? -1 : 0)
        guard sign != 0 else { return nil }
        held = day
        return (sign, day)
    }
}

/// Finds the list's scroll view and listens to it.
struct ScheduleListWatcher: NSViewRepresentable {
    let scroller: ScheduleListScroller
    let days: [Date]
    /// Also the days without events, which the list leaves out.
    let loadedDays: Int
    let onScroll: (Date) -> Void
    let onNearEnd: (_ sign: Int, _ day: Date, _ byHand: Bool) -> Void

    /// A list too short to scroll grows by itself, up to about three months: each week is a read of the calendar.
    private static let quietDays = 90

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        coordinator.watcher = self
        scroller.keep(days)
        // After this update's layout.
        DispatchQueue.main.async { coordinator.attach(to: view.enclosingScrollView) }
    }

    @MainActor
    final class Coordinator {
        var watcher: ScheduleListWatcher?
        private var observer: NSObjectProtocol?

        func attach(to scrollView: NSScrollView?) {
            guard let scrollView, let watcher else { return }
            if watcher.scroller.scrollView !== scrollView {
                watcher.scroller.scrollView = scrollView
                if let observer { NotificationCenter.default.removeObserver(observer) }
                // Only what the person scrolls: not the list following the selection.
                observer = NotificationCenter.default.addObserver(
                    forName: NSScrollView.didLiveScrollNotification, object: scrollView, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.scrolled() }
                }
            }
            // Also after a load or a step: the next scroll already has somewhere to go.
            guard watcher.loadedDays < ScheduleListWatcher.quietDays else { return }
            checkEnds(byHand: false)
        }

        private func scrolled() {
            guard let watcher else { return }
            if let day = watcher.scroller.visibleDay { watcher.onScroll(day) }
            checkEnds(byHand: true)
        }

        private func checkEnds(byHand: Bool) {
            guard let watcher, let (sign, day) = watcher.scroller.nearEnd() else { return }
            watcher.onNearEnd(sign, day, byHand)
        }

        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
}
