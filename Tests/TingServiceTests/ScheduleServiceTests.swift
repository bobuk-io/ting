import AppKit
import EventKit
import Foundation
import SwiftUI
import XCTest
import BobukSystem
import BobukUI
import TingCore
@testable import Ting

private actor FakeScheduleService: ScheduleServing {
    var data: ScheduleData
    var requestedAccess: ScheduleAccess
    var loads: [[String]?] = []
    var meetingHostLoads: [[ScheduleMeetingHost]] = []
    private(set) var ranges: [Range<Date>] = []
    var requests = 0
    private var nextLoadError: (any Error)?

    init(data: ScheduleData, requestedAccess: ScheduleAccess = .fullAccess) {
        self.data = data
        self.requestedAccess = requestedAccess
    }

    func load(from start: Date, to end: Date, calendarIDs: [String]?, meetingHosts: [ScheduleMeetingHost]) async throws -> ScheduleData {
        loads.append(calendarIDs)
        meetingHostLoads.append(meetingHosts)
        ranges.append(start..<end)
        if let nextLoadError {
            self.nextLoadError = nil
            throw nextLoadError
        }
        return data
    }

    func requestAccess() async throws -> ScheduleAccess {
        requests += 1
        data.access = requestedAccess
        return requestedAccess
    }

    func recordedLoads() -> [[String]?] { loads }
    func recordedMeetingHosts() -> [[ScheduleMeetingHost]] { meetingHostLoads }
    func clearLoads() { loads.removeAll() }
    func failNextLoad(with error: any Error) { nextLoadError = error }
    func replaceEvents(_ events: [ScheduleEvent]) { data.events = events }
    func requestCount() -> Int { requests }
}

/// Answers each read only when the test says so, with the events of the read's range.
private actor HeldScheduleService: ScheduleServing {
    private let calendars: [ScheduleCalendarInfo]
    private var events: [ScheduleEvent]
    private var access = ScheduleAccess.fullAccess
    private var held = false
    private var reads: [(range: Range<Date>, answer: CheckedContinuation<Void, any Error>)] = []

    init(calendars: [ScheduleCalendarInfo], events: [ScheduleEvent]) {
        self.calendars = calendars
        self.events = events
    }

    var waiting: Int { reads.count }
    func hold() { held = true }
    func release() { held = false }
    func replace(_ events: [ScheduleEvent]) { self.events = events }
    func setAccess(_ access: ScheduleAccess) { self.access = access }

    func answer(_ range: Range<Date>, failure: (any Error)? = nil, file: StaticString = #filePath, line: UInt = #line) {
        guard let index = reads.firstIndex(where: { $0.range == range }) else {
            return XCTFail("no read of \(range), only \(reads.map(\.range))", file: file, line: line)
        }
        let read = reads.remove(at: index)
        if let failure { read.answer.resume(throwing: failure) } else { read.answer.resume() }
    }

    func load(from start: Date, to end: Date, calendarIDs: [String]?, meetingHosts: [ScheduleMeetingHost]) async throws -> ScheduleData {
        // The calendar as it is when the read begins, as EventKit gives it.
        let data = ScheduleData(access: access, calendars: calendars,
                                events: access.canRead ? events.filter { $0.end > start && $0.start < end } : [])
        if held { try await withCheckedThrowingContinuation { reads.append((start..<end, $0)) } }
        return data
    }

    func requestAccess() async throws -> ScheduleAccess { access }
}

@MainActor
final class ScheduleServiceTests: XCTestCase {
    private let calendar = ScheduleCalendarInfo(id: "work", title: "Work", source: "iCloud", colorHex: "FF8800")

    /// A start later today, whenever the test runs: Week does not show the next week.
    private static func soon() -> Date {
        let now = Date()
        return now.addingTimeInterval(min(1_800, ScheduleDates.day(1, after: now, calendar: .autoupdatingCurrent).timeIntervalSince(now) / 2))
    }

    private func event() -> ScheduleEvent {
        let start = Self.soon()
        return ScheduleEvent(id: "meeting", calendarID: "work", calendarTitle: "Work", calendarColorHex: "FF8800",
                             title: "Planning", location: "Room 1", start: start,
                             end: start.addingTimeInterval(1_800))
    }

    func testModelLoadsSelectedCalendarsAndBuildsPlan() async throws {
        let host = try XCTUnwrap(ScheduleMeetingHost(host: "https://VC.Company.com/c/123", platform: .trueConf))
        let expectedHost = try XCTUnwrap(ScheduleMeetingHost(host: "vc.company.com", platform: .trueConf))
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: [event()]))
        let model = ScheduleModel(service: service)
        var config = Config()
        config.schedule.calendars = ["work"]
        config.schedule.meetingHosts = [host]
        model.configure(config)
        await model.refresh()

        let loads = await service.recordedLoads()
        let hostLoads = await service.recordedMeetingHosts()
        XCTAssertEqual(model.access, .fullAccess)
        XCTAssertEqual(model.calendars, [calendar])
        XCTAssertEqual(model.events.map(\.id), ["meeting"])
        XCTAssertEqual(loads, [["work"]])
        XCTAssertEqual(hostLoads, [[expectedHost]])
        XCTAssertTrue(model.calendarIsSelected("work"))
        XCTAssertFalse(model.calendarIsSelected("home"))
    }

    func testRequestAccessReloadsEvents() async {
        let service = FakeScheduleService(data: ScheduleData(access: .notDetermined, calendars: [calendar], events: [event()]))
        let model = ScheduleModel(service: service)
        await model.requestAccess()

        let requests = await service.requestCount()
        let loadCount = await service.recordedLoads().count
        XCTAssertEqual(model.access, .fullAccess)
        XCTAssertEqual(model.events.map(\.id), ["meeting"])
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(loadCount, 1)
    }

    func testDraggingOnlyTheBottomEdgeKeepsTheStandardWidthAfterZoomReset() throws {
        _ = NSApplication.shared
        let suiteName = "ting.schedule.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let previous = PanelTextScale.ting.value
        let previousSave = PanelTextScale.save
        defer { PanelTextScale.ting.value = previous; PanelTextScale.save = previousSave }
        PanelTextScale.save = { _ in }
        PanelTextScale.ting.value = 2

        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar]))
        let controller = ScheduleController(model: ScheduleModel(service: service), presentsWindow: false, defaults: defaults)
        let screen = NSRect(x: 0, y: 0, width: 3_000, height: 2_000)
        let panel = controller.makePanel()
        controller.place(panel, in: screen)
        XCTAssertEqual(panel.frame.size, CGSize(width: 1_200, height: 680))
        XCTAssertNil(defaults.array(forKey: "scheduleCardSize"))

        NotificationCenter.default.post(name: NSWindow.willStartLiveResizeNotification, object: panel)
        var frame = panel.frame
        frame.size.height = 800
        panel.setFrame(frame, display: false)
        NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: panel)
        XCTAssertEqual(defaults.array(forKey: "scheduleCardSize") as? [Double], [600, 800])

        PanelTextScale.ting.value = 1
        controller.open()
        controller.close()
        controller.place(panel, in: screen)
        XCTAssertEqual(panel.frame.size, CGSize(width: 600, height: 800))
    }

    /// The resize loop of macOS 27.3 needs the running app: tests have no SwiftUI `App`, so this checks only the
    /// structure that keeps SwiftUI from resizing the panel's window.
    func testHostingContainerTracksResize() throws {
        _ = NSApplication.shared
        let suiteName = "ting.schedule.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar]))
        let controller = ScheduleController(model: ScheduleModel(service: service), presentsWindow: false, defaults: defaults)
        let panel = controller.makePanel()

        let container = try XCTUnwrap(panel.contentView)
        XCTAssertTrue(type(of: container) == NSView.self, "the content view is \(type(of: container))")
        XCTAssertEqual(container.subviews.count, 1)
        let hosting = try XCTUnwrap(container.subviews.first as? NSHostingView<ScheduleView>)
        XCTAssertEqual(hosting.frame, container.bounds)

        // Wider, taller, then both smaller.
        for size in [NSSize(width: 760, height: 620), NSSize(width: 760, height: 840), NSSize(width: 600, height: 520)] {
            panel.setFrame(NSRect(origin: .zero, size: size), display: false)
            XCTAssertEqual(container.bounds, NSRect(origin: .zero, size: size))
            XCTAssertEqual(hosting.frame, container.bounds)
        }
    }

    func testOffscreenControllerOwnsNoWindowAndClosesCleanly() async {
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar]))
        let controller = ScheduleController(model: ScheduleModel(service: service), presentsWindow: false)
        controller.open()
        XCTAssertTrue(controller.isOpen)
        await Task.yield()
        controller.close()
        XCTAssertFalse(controller.isOpen)
    }

    func testOpenScheduleRefreshesWindowOnlyAtDayOrTimeZoneChange() async throws {
        let midnight = Date(timeIntervalSince1970: 86_400)
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .gmt
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar]))
        let model = ScheduleModel(service: service)
        let controller = ScheduleController(model: model, presentsWindow: false)
        model.setOpen(true)
        await model.refresh(at: midnight.addingTimeInterval(-120), calendar: gregorian)
        await model.loadBrowse()
        XCTAssertNil(controller.glance(at: midnight)) // Selecta disabled

        let beforeMidnight = midnight.addingTimeInterval(-60)
        await controller.advanceClock(to: beforeMidnight, calendar: gregorian)
        XCTAssertEqual(model.now, beforeMidnight)
        // Selecta's seven days, and the same ones for the list. When the day moves, the list reads only the new one.
        func glanceReads() async -> [Range<Date>] { await service.ranges.filter { $0.upperBound.timeIntervalSince($0.lowerBound) == 7 * 86_400 } }
        var reads = await service.ranges.count
        XCTAssertEqual(reads, 2)

        let afterMidnight = midnight.addingTimeInterval(30)
        await controller.advanceClock(to: afterMidnight, calendar: gregorian)
        var glance = await glanceReads()
        XCTAssertEqual(glance.count, 3)
        XCTAssertEqual(glance.last, midnight..<midnight.addingTimeInterval(7 * 86_400))
        XCTAssertEqual(model.browser.cursor.date, midnight, "the list goes along")
        XCTAssertTrue(model.browser.isListLoaded)

        gregorian.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 3_600))
        await controller.advanceClock(to: afterMidnight, calendar: gregorian)
        reads = await service.ranges.count
        await controller.advanceClock(to: afterMidnight.addingTimeInterval(60), calendar: gregorian)
        let finalReads = await service.ranges.count
        XCTAssertEqual(finalReads, reads, "nothing moved")
        glance = await glanceReads()
        XCTAssertEqual(glance.count, 5)
        XCTAssertEqual(glance.last?.lowerBound, midnight.addingTimeInterval(-3_600))
        XCTAssertTrue(model.browser.isListLoaded)
        ScheduleFormat.calendar = .current
        controller.close()
    }

    func testOpenScheduleRetriesFailedMidnightRefreshOnNextTick() async {
        let midnight = Date(timeIntervalSince1970: 86_400)
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .gmt
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar]))
        let model = ScheduleModel(service: service)
        let controller = ScheduleController(model: model, presentsWindow: false)
        model.setOpen(true)
        defer { controller.close(); ScheduleFormat.calendar = .current }
        await model.refresh(at: midnight.addingTimeInterval(-60), calendar: gregorian)
        await model.loadBrowse()

        await service.failNextLoad(with: CocoaError(.fileReadUnknown))
        await controller.advanceClock(to: midnight, calendar: gregorian)
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.isLoading)

        await controller.advanceClock(to: midnight.addingTimeInterval(60), calendar: gregorian)
        XCTAssertNil(model.error)
        await controller.advanceClock(to: midnight.addingTimeInterval(120), calendar: gregorian)
        let ranges = await service.ranges
        let newRange = midnight..<midnight.addingTimeInterval(7 * 86_400)
        XCTAssertEqual(ranges.filter { $0 == newRange }.count, 2, "the failed read and its retry")
    }

    func testNavigationStartsAtNextEventAndMovesWithinBounds() async {
        let now = Calendar.autoupdatingCurrent.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
        let events = [
            ScheduleEvent(id: "past", calendarID: "work", calendarTitle: "Work", title: "Past",
                          start: now.addingTimeInterval(-3_600), end: now.addingTimeInterval(-1_800)),
            ScheduleEvent(id: "next", calendarID: "work", calendarTitle: "Work", title: "Next",
                          start: now.addingTimeInterval(1_800), end: now.addingTimeInterval(3_600)),
            ScheduleEvent(id: "later", calendarID: "work", calendarTitle: "Work", title: "Later",
                          start: now.addingTimeInterval(7_200), end: now.addingTimeInterval(9_000)),
        ]
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: events))
        let model = ScheduleModel(service: service)
        await model.refresh(at: now)
        XCTAssertEqual(model.selectedEventID, "next")
        model.moveSelection(by: 1, over: .events)
        XCTAssertEqual(model.selectedEventID, "later")
        model.moveSelection(by: 8, over: .events)
        XCTAssertEqual(model.selectedEventID, "later")
        model.moveSelection(by: -8, over: .events)
        XCTAssertEqual(model.selectedEventID, "past")
    }

    func testOpenFromSelectaInMyScheduleSelectsVisibleEventRow() async {
        let now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3_600)
        let upcoming = ScheduleEvent(id: "next", calendarID: "work", calendarTitle: "Work", title: "Next",
                                     start: now.addingTimeInterval(60), end: now.addingTimeInterval(1_200))
        let current = ScheduleEvent(id: "current", calendarID: "work", calendarTitle: "Work", title: "Current",
                                    start: now.addingTimeInterval(-60), end: now.addingTimeInterval(600))
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: [current, upcoming]))
        let model = ScheduleModel(service: service)
        await model.refresh(at: now)
        let controller = ScheduleController(model: model, presentsWindow: false, openURL: { _ in
            XCTFail("should not open Calendar"); return false
        })
        var config = Config()
        config.schedule.showInSelecta = true
        controller.configure(config)

        XCTAssertFalse(controller.openFromSelecta(eventID: "missing", at: now))
        XCTAssertFalse(controller.isOpen)
        XCTAssertEqual(model.selectedEventID, current.id)
        XCTAssertTrue(controller.openFromSelecta(eventID: upcoming.id, at: now))
        XCTAssertTrue(controller.isOpen)
        XCTAssertEqual(model.selectedEventID, upcoming.id)
        controller.close()
    }

    func testOpenFromSelectaInCalendarOpensEventKitItem() async throws {
        let now = Date()
        let start = now.addingTimeInterval(300)
        let event = ScheduleEvent(id: "review", calendarID: "work", calendarTitle: "Work", title: "Review",
                                  start: start, end: start.addingTimeInterval(1_800), calendarItemID: "item-1")
        let unlinked = ScheduleEvent(id: "unlinked", calendarID: "work", calendarTitle: "Work", title: "Unlinked",
                                     start: now.addingTimeInterval(-60), end: now.addingTimeInterval(1_800))
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar],
                                                             events: [event, unlinked]))
        let model = ScheduleModel(service: service)
        await model.refresh()
        var opened: [URL] = []
        var result = true
        let controller = ScheduleController(model: model, presentsWindow: false, openURL: { opened.append($0); return result })
        var config = Config()
        config.schedule.showInSelecta = true
        config.schedule.openTarget = .calendar
        controller.configure(config)

        XCTAssertTrue(controller.openFromSelecta(eventID: "review", at: now))
        XCTAssertEqual(opened, [try XCTUnwrap(URL(string: "ical://ekevent/item-1"))])
        XCTAssertFalse(controller.isOpen)
        XCTAssertFalse(controller.openFromSelecta(eventID: "unlinked", at: now))
        XCTAssertFalse(controller.openFromSelecta(eventID: "missing", at: now))
        XCTAssertFalse(controller.openFromSelecta(eventID: "review", at: start.addingTimeInterval(1_800)))

        result = false
        XCTAssertFalse(controller.openFromSelecta(eventID: "review", at: now))
        XCTAssertEqual(opened.count, 2)
        XCTAssertFalse(controller.isOpen)
    }

    func testNavigationStopsAtEachDayCopyOfMultiDayEvent() async {
        let calendar = Calendar.autoupdatingCurrent
        let now = calendar.startOfDay(for: Date()).addingTimeInterval(1_800)
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let events = [
            ScheduleEvent(id: "trip", calendarID: "work", calendarTitle: "Work", title: "Trip",
                          start: today, end: calendar.date(byAdding: .day, value: 2, to: today)!, isAllDay: true),
            ScheduleEvent(id: "flight", calendarID: "work", calendarTitle: "Work", title: "Flight",
                          start: tomorrow.addingTimeInterval(3_600), end: tomorrow.addingTimeInterval(7_200)),
        ]
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [self.calendar], events: events))
        let model = ScheduleModel(service: service)
        await model.refresh(at: now)
        XCTAssertEqual(model.navigableRows.map(\.event.id), ["trip", "trip", "flight"])
        XCTAssertNil(model.selectedEventID, "no timed event is left today")
        model.moveSelection(by: -1, over: .events)
        XCTAssertEqual(model.selectedEventID, "trip")
        model.moveSelection(by: 1, over: .events)
        XCTAssertEqual(model.selectedEventID, "trip")
        model.moveSelection(by: 1, over: .events)
        XCTAssertEqual(model.selectedEventID, "flight")
    }

    func testJoinOpensKnownMeetingAndClosesPanel() async throws {
        let url = try XCTUnwrap(URL(string: "https://meet.google.com/abc-defg-hij"))
        let meeting = ScheduleMeetingLink(url: url, platform: .googleMeet)
        let start = Self.soon()
        let event = ScheduleEvent(id: "join", calendarID: "work", calendarTitle: "Work", title: "Daily",
                                  meeting: meeting, start: start, end: start.addingTimeInterval(1_800))
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: [event]))
        let model = ScheduleModel(service: service)
        await model.refresh()
        var opened: [URL] = []
        let controller = ScheduleController(model: model, presentsWindow: false, openURL: { opened.append($0); return true })
        model.setOpen(true)
        controller.join()
        XCTAssertEqual(opened, [url])
        XCTAssertFalse(controller.isOpen)
    }

    func testJoinWithoutLinkKeepsPanelOpenAndShowsToast() async {
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: [event()]))
        let model = ScheduleModel(service: service)
        await model.refresh()
        let controller = ScheduleController(model: model, presentsWindow: false, openURL: { _ in XCTFail("should not open"); return false })
        model.setOpen(true)
        var toasts: [String] = []
        controller.onToast = { message, kind in toasts.append("\(kind): \(message)") }
        controller.join()
        XCTAssertTrue(controller.isOpen)
        XCTAssertEqual(toasts, ["warning: No meeting link found in this event."])
    }

    func testJoinTrueConfPrefersAppAndFallsBackToBrowser() async throws {
        let webURL = try XCTUnwrap(URL(string: "https://tc3.vc.company.com/c/4159093693"))
        let expectedAppURL = try XCTUnwrap(ScheduleMeetingPlatform.trueConf.appURL(for: webURL))
        let start = Self.soon()
        let meetingEvent = ScheduleEvent(
            id: "trueconf", calendarID: "work", calendarTitle: "Work", title: "Weekly Sync",
            meeting: ScheduleMeetingLink(url: webURL, platform: .trueConf),
            start: start, end: start.addingTimeInterval(1_800))

        func runJoin(for event: ScheduleEvent,
                     canOpen: @escaping ScheduleController.CanOpenAppURL,
                     open: @escaping ScheduleController.OpenURL) async -> Bool {
            let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: [event]))
            let model = ScheduleModel(service: service)
            await model.refresh()
            let controller = ScheduleController(model: model, presentsWindow: false,
                                                canOpenAppURL: canOpen, openURL: open)
            model.setOpen(true)
            controller.join()
            return controller.isOpen
        }

        // 1. Opens deep link when TrueConf client handles trueconf: URLs.
        var checked: [URL] = []
        var opened: [URL] = []
        var stillOpen = await runJoin(for: meetingEvent,
                                      canOpen: { checked.append($0); return true },
                                      open: { opened.append($0); return true })
        XCTAssertEqual(checked, [expectedAppURL])
        XCTAssertEqual(opened, [expectedAppURL])
        XCTAssertFalse(stillOpen)

        // 2. Opens original web URL when TrueConf client is not installed.
        opened = []
        stillOpen = await runJoin(for: meetingEvent,
                                  canOpen: { _ in false },
                                  open: { opened.append($0); return true })
        XCTAssertEqual(opened, [webURL])
        XCTAssertFalse(stillOpen)

        // 3. Falls back to web URL when opening deep link fails.
        opened = []
        stillOpen = await runJoin(for: meetingEvent,
                                  canOpen: { _ in true },
                                  open: { url in
                                      opened.append(url)
                                      return url == webURL
                                  })
        XCTAssertEqual(opened, [expectedAppURL, webURL])
        XCTAssertFalse(stillOpen)

        // 4. Opens /webrtc/<id> links directly in browser without checking app handler.
        let webrtcURL = try XCTUnwrap(URL(string: "https://tc3.vc.company.com/webrtc/4159093693"))
        let webrtcEvent = ScheduleEvent(
            id: "webrtc", calendarID: "work", calendarTitle: "Work", title: "WebRTC Sync",
            meeting: ScheduleMeetingLink(url: webrtcURL, platform: .trueConf),
            start: start, end: start.addingTimeInterval(1_800))
        opened = []
        stillOpen = await runJoin(for: webrtcEvent,
                                  canOpen: { _ in
                                      XCTFail("should not check app handler for webrtc links")
                                      return false
                                  },
                                  open: { opened.append($0); return true })
        XCTAssertEqual(opened, [webrtcURL])
        XCTAssertFalse(stillOpen)
    }

    func testJoinFromSelectaPrefersNativeAppAndFallsBackToBrowser() async throws {
        let now = Date()
        let webURL = try XCTUnwrap(URL(string: "https://vc.company.com/c/4159093693"))
        let expectedAppURL = try XCTUnwrap(ScheduleMeetingPlatform.trueConf.appURL(for: webURL))
        let tcEvent = ScheduleEvent(
            id: "trueconf", calendarID: "work", calendarTitle: "Work", title: "Weekly Sync",
            meeting: ScheduleMeetingLink(url: webURL, platform: .trueConf),
            start: now.addingTimeInterval(-60), end: now.addingTimeInterval(600))

        func runSelectaJoin(for event: ScheduleEvent,
                            canOpen: @escaping ScheduleController.CanOpenAppURL,
                            open: @escaping ScheduleController.OpenURL) async throws -> Bool {
            let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: [event]))
            let model = ScheduleModel(service: service)
            await model.refresh(at: now)
            let controller = ScheduleController(model: model, presentsWindow: false,
                                                canOpenAppURL: canOpen, openURL: open)
            var config = Config()
            config.schedule.showInSelecta = true
            controller.configure(config)
            let target = try XCTUnwrap(controller.glance(at: now)?.join)
            return controller.joinFromSelecta(target, at: now)
        }

        // 1. Opens native app deep link when registered.
        var checked: [URL] = []
        var opened: [URL] = []
        var ok = try await runSelectaJoin(for: tcEvent,
                                          canOpen: { checked.append($0); return true },
                                          open: { opened.append($0); return true })
        XCTAssertTrue(ok)
        XCTAssertEqual(checked, [expectedAppURL])
        XCTAssertEqual(opened, [expectedAppURL])

        // 2. Falls back to web URL when app is not installed.
        opened = []
        ok = try await runSelectaJoin(for: tcEvent,
                                      canOpen: { _ in false },
                                      open: { opened.append($0); return true })
        XCTAssertTrue(ok)
        XCTAssertEqual(opened, [webURL])

        // 3. Falls back to web URL when launching native app fails.
        opened = []
        ok = try await runSelectaJoin(for: tcEvent,
                                      canOpen: { _ in true },
                                      open: { url in
                                          opened.append(url)
                                          return url == webURL
                                      })
        XCTAssertTrue(ok)
        XCTAssertEqual(opened, [expectedAppURL, webURL])

        // 4. Fallback web URL and /webrtc/<id> do not check app handler.
        let webrtcURL = try XCTUnwrap(URL(string: "https://vc.company.com/webrtc/4159093693"))
        let webrtcEvent = ScheduleEvent(
            id: "webrtc", calendarID: "work", calendarTitle: "Work", title: "WebRTC Sync",
            meeting: ScheduleMeetingLink(url: webrtcURL, platform: .trueConf),
            start: now.addingTimeInterval(-60), end: now.addingTimeInterval(600))
        opened = []
        ok = try await runSelectaJoin(for: webrtcEvent,
                                      canOpen: { _ in XCTFail("should not check app handler for webrtc"); return false },
                                      open: { opened.append($0); return true })
        XCTAssertTrue(ok)
        XCTAssertEqual(opened, [webrtcURL])

        let fallbackURL = try XCTUnwrap(URL(string: "https://example.test/room"))
        let fallbackEvent = ScheduleEvent(
            id: "fallback", calendarID: "work", calendarTitle: "Work", title: "External",
            start: now.addingTimeInterval(-60), end: now.addingTimeInterval(600), eventURL: fallbackURL)
        opened = []
        ok = try await runSelectaJoin(for: fallbackEvent,
                                      canOpen: { _ in XCTFail("should not check app handler for fallback web link"); return false },
                                      open: { opened.append($0); return true })
        XCTAssertTrue(ok)
        XCTAssertEqual(opened, [fallbackURL])

        // 5. Stale snapshot refuses Selecta join without calling app handler or opener.
        // 6. Changing meetingHosts invalidates the Selecta glance cache.
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: [tcEvent]))
        let model = ScheduleModel(service: service)
        await model.refresh(at: now)
        let controller = ScheduleController(
            model: model, presentsWindow: false,
            canOpenAppURL: { _ in XCTFail("should not check app handler while stale"); return false },
            openURL: { _ in XCTFail("should not open while stale"); return false })
        var config = Config()
        config.schedule.showInSelecta = true
        controller.configure(config)
        let target = try XCTUnwrap(controller.glance(at: now)?.join)
        NotificationCenter.default.post(name: .EKEventStoreChanged, object: nil)
        XCTAssertFalse(controller.joinFromSelecta(target, at: now))

        await model.refresh(at: now)
        XCTAssertNotNil(controller.glance(at: now))
        config.schedule.meetingHosts = [try XCTUnwrap(ScheduleMeetingHost(host: "vc.company.com", platform: .trueConf))]
        controller.configure(config)
        XCTAssertNil(controller.glance(at: now))
    }

    func testAppModelAddsAndRemovesMeetingHosts() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ting-schedule-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConfigStore(url: dir.appendingPathComponent("config.json"))
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar]))
        let model = AppModel(presentsWindows: false, store: store, scheduleService: service)

        XCTAssertTrue(model.addScheduleMeetingHost("https://VC.Company.com:8443/c/123", platform: .trueConf))
        XCTAssertTrue(model.addScheduleMeetingHost("*.vc.company.com", platform: .trueConf))
        XCTAssertTrue(model.addScheduleMeetingHost("meet.company.com", platform: .jitsi))
        XCTAssertFalse(model.addScheduleMeetingHost("not a host", platform: .trueConf))
        let expectedVC = try XCTUnwrap(ScheduleMeetingHost(host: "vc.company.com", platform: .trueConf))
        let expectedVCWildcard = try XCTUnwrap(ScheduleMeetingHost(host: "*.vc.company.com", platform: .trueConf))
        let expectedJitsi = try XCTUnwrap(ScheduleMeetingHost(host: "meet.company.com", platform: .jitsi))
        XCTAssertEqual(model.config.schedule.meetingHosts, [expectedVCWildcard, expectedJitsi, expectedVC])
        XCTAssertEqual(model.schedule.model.meetingHosts, [expectedVCWildcard, expectedJitsi, expectedVC])

        // Re-adding an existing host updates its mapped platform instead of duplicating it.
        XCTAssertTrue(model.addScheduleMeetingHost("meet.company.com", platform: .webex))
        let updatedMeet = try XCTUnwrap(ScheduleMeetingHost(host: "meet.company.com", platform: .webex))
        XCTAssertEqual(model.config.schedule.meetingHosts, [expectedVCWildcard, updatedMeet, expectedVC])

        model.removeScheduleMeetingHost("vc.company.com")
        model.removeScheduleMeetingHost("*.vc.company.com")
        model.removeScheduleMeetingHost("meet.company.com")
        XCTAssertTrue(model.config.schedule.meetingHosts.isEmpty)
        XCTAssertTrue(model.schedule.model.meetingHosts.isEmpty)
    }

    func testSelectaGlanceUsesOptedInFreshSelectedDataAndRevalidatesJoin() async throws {
        let now = Date()
        let url = try XCTUnwrap(URL(string: "https://meet.google.com/abc-defg-hij"))
        let event = ScheduleEvent(id: "join", calendarID: "work", calendarTitle: "Work", title: "Daily",
                                  meeting: ScheduleMeetingLink(url: url, platform: .googleMeet),
                                  start: now.addingTimeInterval(-840), end: now.addingTimeInterval(960))
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: [event]))
        let model = ScheduleModel(service: service)
        var opened: [URL] = []
        let controller = ScheduleController(model: model, presentsWindow: false, openURL: { opened.append($0); return true })
        var config = Config()
        await model.refresh(at: now)
        XCTAssertNil(controller.glance(at: now))
        config.schedule.showInSelecta = true
        controller.configure(config)
        let target = try XCTUnwrap(controller.glance(at: now)?.join)
        XCTAssertTrue(controller.joinFromSelecta(target, at: now))
        XCTAssertEqual(controller.glance(at: now.addingTimeInterval(59))?.current?.id, event.id)
        XCTAssertFalse(controller.joinFromSelecta(target, at: now.addingTimeInterval(60)))
        config.schedule.selectaCurrentPercent = .threeQuarters
        controller.configure(config)
        XCTAssertEqual(controller.glance(at: now.addingTimeInterval(301))?.current?.id, event.id)
        XCTAssertFalse(controller.joinFromSelecta(target, at: now.addingTimeInterval(510)))
        XCTAssertNil(controller.glance(at: now.addingTimeInterval(7 * 86_400)))
        config.schedule.calendars = []
        controller.configure(config)
        XCTAssertNil(controller.glance(at: now))
        XCTAssertFalse(controller.joinFromSelecta(target, at: now))
        XCTAssertEqual(opened, [url])
        let requests = await service.requestCount()
        XCTAssertEqual(requests, 0)
    }

    func testCalendarChangeKeepsRowsButBlocksActionsUntilDebouncedReload() async throws {
        let now = Date()
        let oldURL = try XCTUnwrap(URL(string: "https://meet.google.com/old-room"))
        let newURL = try XCTUnwrap(URL(string: "https://meet.google.com/new-room"))
        let event = ScheduleEvent(id: "meeting", calendarID: "work", calendarTitle: "Work", title: "Planning",
                                  meeting: ScheduleMeetingLink(url: oldURL, platform: .googleMeet),
                                  start: now.addingTimeInterval(-60), end: now.addingTimeInterval(600), calendarItemID: "item-1")
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: [event]))
        let model = ScheduleModel(service: service)
        await model.refresh(at: now)
        var opened: [URL] = []
        let controller = ScheduleController(model: model, presentsWindow: false, openURL: { opened.append($0); return true })
        var config = Config()
        config.schedule.showInSelecta = true
        config.schedule.openTarget = .calendar
        controller.configure(config)
        let initialRefresh = expectation(description: "initial Selecta refresh")
        controller.onGlanceChanged = { initialRefresh.fulfill() }
        await fulfillment(of: [initialRefresh], timeout: 3)
        await service.clearLoads()

        let oldJoin = try XCTUnwrap(controller.glance(at: now)?.join)
        var updated = event
        updated.meeting = ScheduleMeetingLink(url: newURL, platform: .googleMeet)
        await service.replaceEvents([updated])
        let changeRefresh = expectation(description: "debounced Selecta refresh")
        controller.onGlanceChanged = { changeRefresh.fulfill() }
        for _ in 0..<3 { NotificationCenter.default.post(name: .EKEventStoreChanged, object: nil) }
        XCTAssertEqual(controller.glance(at: now)?.current, event)
        XCTAssertFalse(controller.joinFromSelecta(oldJoin, at: now))
        XCTAssertFalse(controller.openFromSelecta(eventID: event.id, at: now))
        controller.join()
        XCTAssertTrue(opened.isEmpty)

        await fulfillment(of: [changeRefresh], timeout: 3)
        let loadCount = await service.recordedLoads().count
        XCTAssertEqual(loadCount, 1)
        XCTAssertFalse(controller.joinFromSelecta(oldJoin, at: now))
        let freshJoin = try XCTUnwrap(controller.glance(at: now)?.join)
        XCTAssertTrue(controller.joinFromSelecta(freshJoin, at: now))
        XCTAssertTrue(controller.openFromSelecta(eventID: event.id, at: now))
        XCTAssertEqual(opened, [newURL, try XCTUnwrap(updated.calendarURL)])
    }

    func testEveryExplicitStatusOfTheCurrentParticipantIsMapped() {
        XCTAssertEqual(EventKitScheduleService.response(for: .accepted), .accepted)
        XCTAssertEqual(EventKitScheduleService.response(for: .tentative), .tentative)
        XCTAssertEqual(EventKitScheduleService.response(for: .pending), .pending)
        XCTAssertEqual(EventKitScheduleService.response(for: .declined), .declined)
        for other in [EKParticipantStatus.unknown, .delegated, .completed, .inProcess] {
            XCTAssertNil(EventKitScheduleService.response(for: other))
        }
        XCTAssertNil(EventKitScheduleService.response(for: nil))
    }

    // MARK: Browsing

    private var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2
        return calendar
    }

    /// Wednesday 10 June 2026, 10:00 UTC, plus hours.
    private func june(_ day: Int, _ hour: Double = 0) -> Date {
        gregorian.date(from: DateComponents(year: 2026, month: 6, day: day))!.addingTimeInterval(hour * 3_600)
    }

    private func meeting(_ id: String, _ start: Date, minutes: Double = 60) -> ScheduleEvent {
        ScheduleEvent(id: id, calendarID: "work", calendarTitle: "Work", title: id,
                      meeting: ScheduleMeetingLink(url: URL(string: "https://meet.google.com/\(id)")!, platform: .googleMeet),
                      start: start, end: start.addingTimeInterval(minutes * 60))
    }

    private func waitUntil(_ what: String, file: StaticString = #filePath, line: UInt = #line, _ done: () async -> Bool) async throws {
        for _ in 0..<300 {
            if await done() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("Timed out: \(what)", file: file, line: line)
    }

    /// An open panel in Day on 10 June, whose next reads wait for an answer.
    private func browsing(_ events: [ScheduleEvent]) async throws -> (ScheduleModel, HeldScheduleService) {
        let service = HeldScheduleService(calendars: [calendar], events: events)
        let model = ScheduleModel(service: service, calendar: gregorian)
        addTeardownBlock { @MainActor in ScheduleFormat.calendar = .current }
        await model.refresh(at: june(10, 10), calendar: gregorian)
        model.setOpen(true)
        _ = model.apply(.switchMode(.day))
        await model.loadBrowse()
        await service.hold()
        return (model, service)
    }

    /// Day reads a week on each side.
    private func around(_ day: Int) -> Range<Date> { june(day - 7)..<june(day + 8) }

    func testLateAnswersOfAnOlderRangeChangeNothing() async throws {
        for lateFailure in [false, true] {
            let (model, service) = try await browsing([meeting("august", june(70, 12)), meeting("september", june(100, 12))])
            _ = model.apply(.show(june(70)))
            let first = Task { await model.loadBrowse() }
            try await waitUntil("the first read") { await service.waiting == 1 }
            _ = model.apply(.show(june(100)))
            let second = Task { await model.loadBrowse() }
            try await waitUntil("the second read") { await service.waiting == 2 }
            await service.answer(around(100))
            await second.value
            XCTAssertEqual(model.browser.detailEvents.map(\.id), ["september"])
            await service.answer(around(70), failure: lateFailure ? CocoaError(.fileReadUnknown) : nil)
            await first.value
            XCTAssertEqual(model.browser.detailEvents.map(\.id), ["september"], "late failure: \(lateFailure)")
            XCTAssertEqual(model.browser.detailRange, around(100))
        }
    }

    func testACalendarChangeDropsTheReadThatBeganBeforeIt() async throws {
        let (model, service) = try await browsing([meeting("old", june(70, 12))])
        _ = model.apply(.show(june(70)))
        let load = Task { await model.loadBrowse() }
        try await waitUntil("the read") { await service.waiting == 1 }
        model.calendarStoreDidChange()
        await service.answer(around(70))
        await load.value
        XCTAssertNil(model.browser.detailRange)
        XCTAssertTrue(model.isStale)
        await service.replace([meeting("new", june(70, 13))])
        await service.release()
        await model.refresh(at: june(10, 10), calendar: gregorian)
        await model.loadBrowse()
        XCTAssertEqual(model.browser.detailEvents.map(\.id), ["new"])
        XCTAssertFalse(model.isStale)
    }

    func testBrowsingLeavesARefreshOfSelectasDaysAlone() async throws {
        let (model, service) = try await browsing([meeting("current", june(10, 9.75))])
        await service.replace([meeting("moved", june(10, 9.75))])
        let refresh = Task { await model.refresh(at: june(10, 10), calendar: gregorian) }
        try await waitUntil("the refresh") { await service.waiting == 1 }
        _ = model.apply(.show(june(100)))
        let browse = Task { await model.loadBrowse() }
        try await waitUntil("both reads") { await service.waiting == 2 }
        await service.answer(around(100))
        await browse.value
        await service.answer(june(10)..<june(17))
        await refresh.value
        XCTAssertEqual(model.glance(at: june(10, 10))?.current?.id, "moved")
        XCTAssertEqual(model.browser.cursor.date, june(100))
    }

    func testBrowsingPastAndFutureLeavesSelectaAndAvailabilityOnTheRealTime() async throws {
        let now = Date()
        let current = meeting("now", now.addingTimeInterval(-300))
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: [current]))
        let model = ScheduleModel(service: service)
        var opened: [URL] = []
        let controller = ScheduleController(model: model, presentsWindow: false, openURL: { opened.append($0); return true })
        model.setOpen(true)
        await model.refresh(at: now)
        var config = Config()
        config.schedule.showInSelecta = true
        controller.configure(config)
        let shown = try XCTUnwrap(controller.glance(at: now))
        for mode in ScheduleViewMode.allCases {
            controller.perform(.switchMode(mode))
            controller.perform(.move(.year(1)))
            XCTAssertEqual(controller.glance(at: now), shown, "\(mode)")
            XCTAssertEqual(model.availability, .busy(current), "\(mode)")
            XCTAssertTrue(controller.joinFromSelecta(try XCTUnwrap(shown.join), at: now))
        }
        XCTAssertEqual(opened.count, ScheduleViewMode.allCases.count)
        // Opening the event from selecta brings the panel back to it, also from Year.
        controller.open(eventID: "now")
        try await waitUntil("the event") { model.selectedEventID == "now" }
        XCTAssertEqual(model.mode, .schedule)
        controller.close()
    }

    func testDeniedAccessWhileBrowsing() async throws {
        let (model, service) = try await browsing([meeting("current", june(10, 9.75))])
        await service.release()
        await service.setAccess(.denied)
        await model.refresh(at: june(10, 10), calendar: gregorian)
        XCTAssertEqual(model.access, .denied)
        XCTAssertNil(model.glance(at: june(10, 10)))
        XCTAssertTrue(model.events.isEmpty)
        await service.setAccess(.fullAccess)
        await model.refresh(at: june(10, 10), calendar: gregorian)
        XCTAssertEqual(model.glance(at: june(10, 10))?.current?.id, "current")
    }

    // MARK: Keys, selection and joining

    private func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = [], repeats: Bool = false) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                       characters: characters, charactersIgnoringModifiers: characters, isARepeat: repeats, keyCode: code))
    }

    private func isolated(_ model: ScheduleModel, _ openURL: @escaping ScheduleController.OpenURL = { _ in false }) throws -> ScheduleController {
        let suite = "ting.schedule.test.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return ScheduleController(model: model, presentsWindow: false, canOpenAppURL: { _ in false }, openURL: openURL,
                                  defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
    }

    /// SwiftUI resizes the window of a hosting view that is its content view, which crashed Ting. Tests run
    /// without a SwiftUI `App`, where it does not, so only the structure can be checked here.
    func testSwiftUIDoesNotOwnThePanelWindow() throws {
        _ = NSApplication.shared
        let controller = try isolated(ScheduleModel(service: ScheduleUnavailableService()))
        let panel = controller.makePanel()
        let content = try XCTUnwrap(panel.contentView)
        XCTAssertFalse(content is NSHostingView<ScheduleView>)
        let hosting = try XCTUnwrap(content.subviews.first as? NSHostingView<ScheduleView>)
        for size in [NSSize(width: 762, height: 619), NSSize(width: 600, height: 520)] {
            panel.setFrame(NSRect(origin: .zero, size: size), display: false)
            XCTAssertEqual(hosting.frame, NSRect(origin: .zero, size: size))
        }
    }

    func testKeysWorkOnLatinRussianAndUkrainianLayouts() throws {
        _ = NSApplication.shared
        let model = ScheduleModel(service: ScheduleUnavailableService())
        let controller = try isolated(model)
        let panel = controller.makePanel()
        let code = try XCTUnwrap(KeyCodes.code(for: "h"))
        var hidden = false
        // The physical key types р with both Cyrillic layouts.
        for characters in ["h", "р", "Р"] {
            XCTAssertTrue(panel.handleKey(try key(code, characters)))
            hidden.toggle()
            XCTAssertEqual(model.browser.eventsHidden, hidden, characters)
        }
        XCTAssertTrue(panel.handleKey(try key(code, "h", repeats: true)), "a held key is taken and ignored")
        XCTAssertEqual(model.browser.eventsHidden, hidden)
        for flags in [NSEvent.ModifierFlags.command, .option, .control, .shift] {
            XCTAssertFalse(panel.handleKey(try key(code, "h", flags)))
        }
        XCTAssertFalse(panel.handleKey(try key(try XCTUnwrap(KeyCodes.code(for: "j")), "j")))
        for (letter, cyrillic, mode) in [("w", "ц", ScheduleViewMode.week), ("d", "в", .day), ("m", "ь", .month), ("y", "н", .year),
                                         ("s", "ы", .schedule)] {
            XCTAssertTrue(panel.handleKey(try key(try XCTUnwrap(KeyCodes.code(for: letter)), cyrillic)))
            XCTAssertEqual(model.mode, mode)
        }
    }

    func testReturnJoinsAndCommandOOpensTheSelectedEvent() async throws {
        _ = NSApplication.shared
        // The same hour twice.
        var events = [meeting("one", june(10, 12)), meeting("two", june(10, 12))]
        for index in events.indices { events[index].calendarItemID = events[index].id }
        let (model, service) = try await browsing(events)
        await service.release()
        var opened: [URL] = []
        let controller = try isolated(model) { opened.append($0); return true }
        let panel = controller.makePanel()
        for mode in [ScheduleViewMode.schedule, .day, .week] {
            for (steps, event) in events.enumerated() {
                model.setOpen(true)
                _ = model.apply(.switchMode(mode))
                await model.loadBrowse()
                for _ in 0..<steps { XCTAssertTrue(panel.handleKey(try key(VirtualKey.down, "\u{F701}", [.function, .numericPad]))) }
                XCTAssertTrue(panel.handleKey(try key(VirtualKey.returnKey, "\r")))
                XCTAssertEqual(opened.popLast(), event.meeting?.url, "\(mode) \(event.id)")
                XCTAssertFalse(controller.isOpen)
            }
        }
        model.setOpen(true)
        await model.loadBrowse()
        XCTAssertTrue(panel.handleKey(try key(try XCTUnwrap(KeyCodes.code(for: "o")), "o", .command)))
        XCTAssertEqual(opened, [try XCTUnwrap(events[0].calendarURL)])
        XCTAssertFalse(controller.isOpen)
    }

    /// In Calendar unless the settings say to join; with H Calendar would show the title, a meeting does not.
    func testADoubleClickOpensTheEventOrJoinsItsMeeting() async throws {
        var event = meeting("one", june(10, 12))
        event.calendarItemID = "one"
        let (model, service) = try await browsing([event])
        await service.release()
        var opened: [URL] = []
        let controller = try isolated(model) { opened.append($0); return true }
        let calendar = try XCTUnwrap(event.calendarURL), link = try XCTUnwrap(event.meeting?.url)
        for mode in [ScheduleViewMode.schedule, .day, .week] {
            for (doubleClick, hidden, url) in [(.calendar, false, calendar), (.join, false, link), (.calendar, true, nil),
                                               (.join, true, link)] as [(ScheduleDoubleClick, Bool, URL?)] {
                model.doubleClick = doubleClick
                model.setOpen(true)
                _ = model.apply(.switchMode(mode))
                if model.browser.eventsHidden != hidden { _ = model.apply(.toggleHidden) }
                await model.loadBrowse()
                controller.perform(.doubleClickEvent)
                XCTAssertEqual(opened.popLast(), url, "\(mode) \(doubleClick) \(hidden)")
                XCTAssertEqual(controller.isOpen, url == nil)
                model.setOpen(false)
            }
        }
        var config = Config()
        config.schedule.doubleClick = .join
        model.doubleClick = .calendar
        model.configure(config)
        XCTAssertEqual(model.doubleClick, .join)
    }

    #if DEBUG
    func testMockCalendarShowsOverlappingEventsWithoutCalendarAccess() async throws {
        XCTAssertNil(SchedulePreview.service(environment: [:]))
        XCTAssertNotNil(SchedulePreview.service(environment: ["TING_MOCK_CALENDAR": "1"]))
        let now = Date(timeIntervalSince1970: 43_200)
        let service = MockScheduleService(startedAt: now)
        let data = try await service.load(from: now.addingTimeInterval(-600), to: now.addingTimeInterval(3_600),
                                          calendarIDs: nil)
        XCTAssertEqual(data.access, .fullAccess)
        // Beside its ordinary weeks.
        func aroundNow(_ data: ScheduleData) -> [String] { data.events.filter { !$0.id.hasPrefix("week-") }.map(\.title) }
        XCTAssertEqual(aroundNow(data), ["Design review", "Workshop", "Team sync", "Writing block"])
        let glance = ScheduleGlance(events: data.events, now: now)
        XCTAssertEqual(glance.current?.title, "Design review")
        XCTAssertEqual(glance.next?.title, "Team sync")
        XCTAssertEqual(glance.current?.rsvp, .accepted)
        XCTAssertEqual(glance.next?.rsvp, .tentative)
        XCTAssertEqual(glance.current?.calendarColorHex, "579BFF")
        XCTAssertEqual(glance.next?.calendarColorHex, "B186F4")
        let link = try XCTUnwrap(glance.join?.url)
        XCTAssertEqual(link.host, "example.invalid")
        XCTAssertTrue(SchedulePreview.simulateOpen(link))
        XCTAssertNotNil(glance.next?.calendarURL)
        XCTAssertNil(glance.next?.meeting)
        XCTAssertEqual(glance.next?.selectaJoinURL?.host, "example.invalid")
        let noEvents = try await service.load(from: now, to: now.addingTimeInterval(3_600), calendarIDs: [])
        XCTAssertTrue(noEvents.events.isEmpty)
        let selected = try await service.load(from: now, to: now.addingTimeInterval(3_600),
                                              calendarIDs: ["preview-personal"])
        XCTAssertEqual(aroundNow(selected), ["Workshop", "Team sync"])
    }
    #endif

    func testStatusMenuIncludesSchedule() {
        let model = AppModel(presentsWindows: false)
        let controller = StatusItemController(model: model, makesStatusItem: false, openSettings: {}, openWelcome: {})
        let menu = NSMenu()
        controller.menuNeedsUpdate(menu)
        XCTAssertNotNil(menu.items.first { $0.title == "Open My Schedule" })
    }

    func testScheduleViewRendersOffscreen() async throws {
        _ = NSApplication.shared
        let now = Date()
        let meeting = ScheduleEvent(id: "meeting", calendarID: "work", calendarTitle: "Work",
                                    calendarColorHex: "FF8800", title: "Planning", location: "Room 1",
                                    start: now.addingTimeInterval(1_800), end: now.addingTimeInterval(5_400))
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: [meeting]))
        let model = ScheduleModel(service: service)
        await model.refresh(at: now)
        let hosting = scheduleHosting(model)
        let size = NSSize(width: SchedulePanel.width, height: 620)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertLessThanOrEqual(hosting.fittingSize.width, size.width)
        XCTAssertLessThanOrEqual(hosting.fittingSize.height, size.height)
        if let path = ProcessInfo.processInfo.environment["TING_SCHEDULE_PREVIEW_DIR"] {
            try save(hosting, at: URL(fileURLWithPath: path).appendingPathComponent("schedule.png"))
        }
    }

    func testJoinableScheduleViewRendersOffscreen() async throws {
        _ = NSApplication.shared
        // Noon: late in the evening the next event would be tomorrow's, which is not selected.
        let now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3_600)
        let meetURL = try XCTUnwrap(URL(string: "https://meet.google.com/abc-defg-hij"))
        let events = [
            ScheduleEvent(id: "standup", calendarID: "work", calendarTitle: "Work",
                          calendarColorHex: "4285F4", title: "Daily standup", location: "Remote",
                          meeting: ScheduleMeetingLink(url: meetURL, platform: .googleMeet),
                          start: now.addingTimeInterval(1_800), end: now.addingTimeInterval(3_600)),
            ScheduleEvent(id: "lunch", calendarID: "work", calendarTitle: "Work",
                          calendarColorHex: "FF8800", title: "Lunch", location: "Cafe",
                          start: now.addingTimeInterval(7_200), end: now.addingTimeInterval(10_800)),
        ]
        let service = FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: events))
        let model = ScheduleModel(service: service)
        await model.refresh(at: now)
        let hosting = scheduleHosting(model)
        hosting.frame = NSRect(x: 0, y: 0, width: SchedulePanel.width, height: 620)
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(model.selectedEventID, "standup")
        if let path = ProcessInfo.processInfo.environment["TING_SCHEDULE_NAV_PREVIEW_DIR"] {
            try save(hosting, at: URL(fileURLWithPath: path).appendingPathComponent("schedule-navigation.png"))
        }
    }

    /// Days without events are not drawn, so the rows on screen say nothing about how many days are loaded.
    func testAQuietListStopsLoadingDays() async throws {
        _ = NSApplication.shared
        let today = Calendar.current.startOfDay(for: Date())
        let now = today.addingTimeInterval(10.5 * 3_600)
        let events = (0..<4).flatMap { day in
            [9, 12, 15].map { hour in
                let start = ScheduleDates.day(day, after: today, calendar: .current).addingTimeInterval(Double(hour) * 3_600)
                return ScheduleEvent(id: "\(day)-\(hour)", calendarID: "work", calendarTitle: "Work", title: "Demo",
                                     start: start, end: start.addingTimeInterval(2_700))
            }
        }
        let model = ScheduleModel(service: FakeScheduleService(data: ScheduleData(access: .fullAccess, calendars: [calendar], events: events)))
        model.maxCardWidth = 620
        model.updateNow(now)
        model.setOpen(true)
        await model.refresh(at: now)
        await model.loadBrowse()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 700), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scheduleHosting(model)
        defer { window.close() }
        var (days, quiet) = (0, 0)
        while quiet < 15, days < 200 {
            window.contentView?.layoutSubtreeIfNeeded()
            window.contentView?.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
            let loaded = model.dayPlan.days.count
            quiet = loaded == days ? quiet + 1 : 0
            days = loaded
        }
        // About three months, and up to two more reads on their way when the limit is passed.
        XCTAssertLessThan(days, 150)
        XCTAssertGreaterThan(days, 21, "it does look a little further")
    }

    private func scheduleHosting(_ model: ScheduleModel) -> NSHostingView<ScheduleView> {
        NSHostingView(rootView: ScheduleView(model: model, onRefresh: {}, onRequestAccess: {},
                                             onOpenPrivacy: {}, onSelect: { model.select($0) }, onClose: {}, onShowActions: {}))
    }

    private func save(_ hosting: NSHostingView<ScheduleView>, at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bitmap = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: url)
    }
}
