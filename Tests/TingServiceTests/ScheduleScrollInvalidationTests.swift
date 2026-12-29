import AppKit
import BobukUI
import SwiftUI
import TingCore
import XCTest
@testable import Ting

/// What a scroll of the Schedule list redraws. The real panel, never on a screen, with made-up days read before: the scroll
/// view is moved and posts its own notification, so all of `ScheduleListWatcher` → `listScrolled` → `markedDay` → views runs.
///
/// Two measures. `ScheduleUpdates` counts the bodies that SwiftUI builds. The picture of the panel before the notification
/// (the list already moved) and after it shows which points were drawn otherwise.
@MainActor
final class ScheduleScrollInvalidationTests: XCTestCase {
    private var root: URL!
    private var savedConfig: String?
    private var suite = ""
    private var controller: ScheduleController!
    private var panel: SchedulePanel!
    private var model: ScheduleModel { controller.model }
    private var restore: () -> Void = {}
    private var updates: [ScheduleUpdates.Part: Int] = [:]

    private struct MadeUpDays: ScheduleServing {
        let events: [ScheduleEvent]

        func load(from start: Date, to end: Date, calendarIDs: [String]?, meetingHosts: [ScheduleMeetingHost]) async throws -> ScheduleData {
            ScheduleData(access: .fullAccess, calendars: [ScheduleCalendarInfo(id: "c", title: "Made up", source: "Test", colorHex: "579BFF")],
                         events: events.filter { $0.end > start && $0.start < end })
        }

        func requestAccess() async throws -> ScheduleAccess { .fullAccess }
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ting-schedule-scroll-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        savedConfig = ProcessInfo.processInfo.environment["TING_CONFIG"]
        setenv("TING_CONFIG", root.appendingPathComponent("config.json").path, 1)
        let (scale, save, appearance, theme) = (PanelTextScale.ting.value, PanelTextScale.save, NSApp.appearance, ThemeStore.ting.appearance)
        restore = {
            PanelTextScale.ting.value = scale
            PanelTextScale.save = save
            NSApp.appearance = appearance
            ThemeStore.ting.appearance = theme
        }
        PanelTextScale.save = { _ in }
        PanelTextScale.ting.value = 1
        ThemeStore.ting.appearance = .dark
        NSApp.appearance = ThemeStore.ting.chromeAppearance
        suite = "ting.schedule.scroll.\(UUID().uuidString)"
        ScheduleUpdates.onUpdate = { [unowned self] in updates[$0, default: 0] += 1 }
    }

    override func tearDown() async throws {
        ScheduleUpdates.onUpdate = nil
        XCTAssertFalse(panel?.isVisible ?? false)
        controller?.close()
        panel?.close()
        (controller, panel) = (nil, nil)
        restore()
        ScheduleFormat.calendar = .current
        UserDefaults.standard.removePersistentDomain(forName: suite)
        if let savedConfig { setenv("TING_CONFIG", savedConfig, 1) } else { unsetenv("TING_CONFIG") }
        try? FileManager.default.removeItem(at: root)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_GB")
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2
        return calendar
    }

    /// Day 1 is 1 June 2026, day 31 is 1 July.
    private func june(_ day: Int, _ hour: Double = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: day))!.addingTimeInterval(hour * 3_600)
    }

    /// The panel on 10 June with `density` events a day, and `weeks` more weeks read after the first.
    private func open(density: Int, weeks: Int) async throws {
        let events = (-60..<120).flatMap { day in
            (0..<density).map { index in
                ScheduleEvent(id: "e\(day)-\(index)", calendarID: "c", calendarTitle: "Made up", title: "Event \(index + 1)",
                              start: june(day, 8 + Double(index) * 0.6), end: june(day, 8.5 + Double(index) * 0.6))
            }
        }
        controller = ScheduleController(model: ScheduleModel(service: MadeUpDays(events: events)), presentsWindow: false,
                                        canOpenAppURL: { _ in false }, openURL: { _ in false }, defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        panel = controller.makePanel()
        panel.setFrame(NSRect(x: 0, y: 0, width: 800, height: 700), display: false)
        model.maxCardWidth = 800
        model.setOpen(true)
        await model.refresh(at: june(10, 7), calendar: calendar)
        controller.perform(.switchMode(.schedule))
        controller.perform(.today)
        await model.loadBrowse()
        await settle()
        for _ in 0..<weeks { await model.extendList(1, showing: june(10)) }
        await settle()
    }

    private func settle() async {
        for _ in 0..<4 {
            panel.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private func list() throws -> NSScrollView {
        func all(_ view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(all) }
        return try XCTUnwrap(panel.contentView.map(all)?.first { ($0.documentView?.frame.height ?? 0) > $0.frame.height * 1.3 })
    }

    /// A day of the list is this high: all have the same events.
    private func dayHeight(_ list: NSScrollView) -> CGFloat {
        (list.documentView?.frame.height ?? 0) / CGFloat(model.dayPlan.days.filter { !$0.events.isEmpty }.count)
    }

    /// Moves the list; nothing listens to that alone.
    private func move(_ list: NSScrollView, by points: CGFloat) async {
        list.contentView.scroll(to: NSPoint(x: 0, y: list.contentView.bounds.minY + points))
        list.reflectScrolledClipView(list.contentView)
        await settle()
    }

    /// The person's scroll, up to the end of the layout it causes, in milliseconds.
    private func notify(_ list: NSScrollView) -> Double {
        let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: list)
        // SwiftUI takes a change at the end of the run loop's turn.
        CATransaction.flush()
        panel.contentView?.layoutSubtreeIfNeeded()
        return Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1e6
    }

    private func picture() throws -> NSBitmapImageRep {
        let content = try XCTUnwrap(panel.contentView)
        let size = content.bounds.size
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                                                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                    bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = size
        content.cacheDisplay(in: content.bounds, to: bitmap)
        return bitmap
    }

    /// The points that differ, from the top left.
    private func changed(_ old: NSBitmapImageRep, _ new: NSBitmapImageRep) throws -> [CGPoint] {
        let (one, two) = (try XCTUnwrap(old.bitmapData), try XCTUnwrap(new.bitmapData))
        var points: [CGPoint] = []
        // Row by row: nearly all are the same.
        for y in 0..<old.pixelsHigh where memcmp(one + y * old.bytesPerRow, two + y * old.bytesPerRow, old.pixelsWide * 4) != 0 {
            for x in 0..<old.pixelsWide {
                let place = y * old.bytesPerRow + x * 4
                if (0..<4).contains(where: { abs(Int(one[place + $0]) - Int(two[place + $0])) > 8 }) { points.append(CGPoint(x: x, y: y)) }
            }
        }
        return points
    }

    private func counts() -> String { ScheduleUpdates.Part.allCases.map { "\($0) \(updates[$0] ?? 0)" }.joined(separator: ", ") }

    /// Moves the list to the start of the first day `days` after the one at the top.
    private func step(_ list: NSScrollView, height: CGFloat, days: CGFloat = 1) async -> (day: Date, before: Date, time: Double) {
        let before = model.markedDay
        await move(list, by: height * days)
        updates = [:]
        let time = notify(list)
        await settle()
        return (model.markedDay, before, time)
    }

    private func assertScrollIsNarrow(density: Int) async throws {
        try await open(density: density, weeks: 4)
        let list = try list()
        let height = dayHeight(list)
        // Off the ends, so that no days are read, and before the end of June.
        _ = await step(list, height: height, days: 16)
        let range = model.browser.listRange
        let start = model.markedDay
        XCTAssertGreaterThan(start, june(23))
        XCTAssertLessThan(start, june(29))

        // The time and the counters of each new day at the top, down into July and back.
        var times: [Double] = []
        var idle: [Double] = []
        var total: [ScheduleUpdates.Part: Int] = [:]
        var crossings = 0
        for index in 0..<14 {
            let (day, before, time) = await step(list, height: index < 7 ? height : -height)
            times.append(time)
            for (part, count) in updates { total[part, default: 0] += count }
            XCTAssertNotEqual(day, before, "a new day at the top")
            let crossed = !calendar.isDate(day, equalTo: before, toGranularity: .month)
            if crossed { crossings += 1 }
            XCTAssertEqual(updates, crossed ? [.month: 1, .heading: 1] : [.month: 1], "\(day): \(counts())")

            // More of the same day: nothing.
            updates = [:]
            for _ in 0..<5 { idle.append(notify(list)) }
            XCTAssertEqual(updates, [:], "\(day): repeated")
        }
        XCTAssertEqual(crossings, 2, "into July and back")
        times.sort()
        idle.sort()
        updates = total
        print(String(format: "SCROLL %d events a day: %d new top days, %d of them in another month: \(counts()); median %.1f ms, longest %.1f ms; the same day again: median %.2f ms",
                     density, times.count, crossings, times[times.count / 2], times.last ?? 0, idle[idle.count / 2]))

        // Drawn otherwise: the small month at the right, and in another month the title above the list.
        let edge = list.convert(list.bounds, to: nil).maxX
        let titleEnd = (panel.contentView?.bounds.height ?? 0) - list.convert(list.bounds, to: nil).maxY
        var drawn: [Bool: Int] = [:]
        while drawn.count < 2 {
            let before = model.markedDay
            await move(list, by: height)
            let old = try picture()
            _ = notify(list)
            await settle()
            let crossed = !calendar.isDate(model.markedDay, equalTo: before, toGranularity: .month)
            guard drawn[crossed] == nil else { continue }
            let points = try changed(old, try picture())
            drawn[crossed] = points.count
            let month = points.filter { $0.x > edge }, others = points.filter { $0.x <= edge }
            XCTAssertFalse(month.isEmpty, "the mark moved")
            XCTAssertEqual(others.filter { $0.y > titleEnd }.count, 0, "the list and the footer")
            XCTAssertEqual(!others.isEmpty, crossed, "the title")
        }
        print("SCROLL \(density) events a day: points drawn otherwise of \(800 * 700): another day \(drawn[false] ?? 0), another month \(drawn[true] ?? 0)")
        XCTAssertEqual(model.browser.listRange, range, "nothing was read")
    }

    func testAScrollOfSixEventsADayUpdatesOnlyTheMonthAndTheHeading() async throws { try await assertScrollIsNarrow(density: 6) }
    func testAScrollOfTwentyEventsADayUpdatesOnlyTheMonthAndTheHeading() async throws { try await assertScrollIsNarrow(density: 20) }

    /// Near an end more days come. Those are built, and the days that were there are not built again and keep their place.
    func testMoreDaysAtTheEndBuildOnlyTheNewOnes() async throws {
        for density in [6, 20] {
            try await open(density: density, weeks: 1)
            let list = try list()
            let height = dayHeight(list)
            let days = model.dayPlan.days.count
            let range = model.browser.listRange
            // The last page begins: the watcher asks for another week.
            await move(list, by: (list.documentView?.frame.height ?? 0) - list.contentView.bounds.maxY - 10)
            let place = list.contentView.bounds.minY
            updates = [:]
            let time = notify(list)
            for _ in 0..<200 where model.browser.listRange == range || !model.browser.isListLoaded { try await Task.sleep(for: .milliseconds(5)) }
            // On a busy Mac the watcher may look before the new days are laid out: the end is still near, and it asks for one more week.
            var seen: Range<Date>
            repeat {
                seen = model.browser.listRange
                await settle()
                for _ in 0..<200 where !model.browser.isListLoaded { try await Task.sleep(for: .milliseconds(5)) }
            } while model.browser.listRange != seen
            let added = model.dayPlan.days.count - days
            let weeks = try XCTUnwrap(calendar.dateComponents([.day], from: range.upperBound, to: seen.upperBound).day) / 7
            print(String(format: "SCROLL %d events a day: %d more days: \(counts()); %.1f ms until they are asked for", density, added, time))
            XCTAssertGreaterThanOrEqual(added, 7)
            XCTAssertEqual(updates[.day], added, "only the new days")
            XCTAssertLessThanOrEqual(updates[.list] ?? 0, 2 * weeks, "the list takes them in: for each week asked for, its range and its events")
            XCTAssertGreaterThan(updates[.list] ?? 0, 0)
            XCTAssertEqual(list.contentView.bounds.minY, place, accuracy: 1, "the list stays where it is")

            // And from there each new day is as narrow as before.
            _ = await step(list, height: -height * 3, days: 1)
            _ = await step(list, height: -height)
            XCTAssertEqual(updates, [.month: 1])
            controller.close()
            panel.close()
        }
    }
}
