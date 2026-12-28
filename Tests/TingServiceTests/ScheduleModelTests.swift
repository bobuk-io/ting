import AppKit
import BobukSystem
import BobukTestSupport
import BobukUI
import SwiftUI
import Testing
import TingCore
@testable import Ting

/// Events from memory; `grants` turns access on when it is asked for. The longer reads of an arrow (`loadSummary`) can
/// fail or wait on their own, and the reads of people and notes are counted.
private actor FakeService: ScheduleServing {
    private var events: [ScheduleEvent]
    private var access: ScheduleAccess
    /// The answers of the next longer reads; nil and none left succeed.
    private var summaryFailures: [(any Error)?] = []
    private(set) var summaryReads: [Range<Date>] = []
    private(set) var extrasReads: [String] = []
    private var holds = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ events: [ScheduleEvent], access: ScheduleAccess = .fullAccess) {
        self.events = events
        self.access = access
    }

    func set(_ events: [ScheduleEvent]) { self.events = events }

    func load(from start: Date, to end: Date, calendarIDs: [String]?, meetingHosts: [ScheduleMeetingHost]) async throws -> ScheduleData {
        ScheduleData(access: access, events: access.canRead ? events.filter { $0.end > start && $0.start < end } : [])
    }

    func loadSummary(from start: Date, to end: Date, calendarIDs: [String]?) async throws -> ScheduleData {
        summaryReads.append(start..<end)
        let failure = summaryFailures.isEmpty ? nil : summaryFailures.removeFirst()
        // The calendar as it is when the read begins.
        let data = try await load(from: start, to: end, calendarIDs: calendarIDs, meetingHosts: [])
        await wait()
        if let failure { throw failure }
        return data
    }

    func failSummaries(_ failures: [(any Error)?]) { summaryFailures = failures }

    /// Longer reads, and those of people and notes, wait from here on until `release`.
    func hold() { holds = true }
    func release() {
        holds = false
        waiting.forEach { $0.resume() }
        waiting = []
    }
    private func wait() async { if holds { await withCheckedContinuation { waiting.append($0) } } }
    /// Until a read waits.
    func reached() async { while waiting.isEmpty { await Task.yield() } }

    func change(to events: [ScheduleEvent], access: ScheduleAccess = .fullAccess) {
        self.events = events
        self.access = access
    }

    func requestAccess() async throws -> ScheduleAccess {
        access = .fullAccess
        return access
    }

    func extras(for event: ScheduleEvent) async -> ScheduleEventExtras? {
        extrasReads.append(event.id)
        await wait()
        return ScheduleEventExtras(people: [.init(name: "Guest of \(event.title)", reply: .accepted)], notes: "Notes of \(event.title)")
    }
}

/// Fake calendars, caught URLs, and a temporary config and defaults: nothing of the person's is read or changed.
/// One at a time, for the config's place is one for the whole process.
@MainActor @Suite(.serialized) final class ScheduleModelTests {
    private let calendar = Calendar.current
    private let folder: TemporaryDirectory
    private let savedConfig = ProcessInfo.processInfo.environment["TING_CONFIG"]
    private let suite: String
    private let defaults: UserDefaults

    init() throws {
        folder = try TemporaryDirectory(prefix: "ting-schedule-model")
        (defaults, suite) = IsolatedDefaults.make()
        setenv("TING_CONFIG", folder.url.appendingPathComponent("config.json").path, 1)
    }

    deinit {
        if let savedConfig { setenv("TING_CONFIG", savedConfig, 1) } else { unsetenv("TING_CONFIG") }
        IsolatedDefaults.remove(suite)
        folder.remove()
    }

    private func controller(_ model: ScheduleModel, openURL: @escaping ScheduleController.OpenURL = { _ in false }) -> ScheduleController {
        ScheduleController(model: model, presentsWindow: false, canOpenAppURL: { _ in false }, openURL: openURL, defaults: defaults)
    }

    private func date(_ day: Int, _ hour: Int = 0, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func event(_ id: String, _ start: Date, hours: Double = 1, until end: Date? = nil) -> ScheduleEvent {
        ScheduleEvent(id: id, calendarID: "c", calendarTitle: "C", title: id, start: start,
                      end: end ?? start.addingTimeInterval(hours * 3_600), isAllDay: end != nil)
    }

    /// Open on Monday 21 December 2026, 9:00.
    private func open(_ service: FakeService) async -> ScheduleModel {
        let model = ScheduleModel(service: service)
        model.browser.switchMode(.schedule)
        await model.refresh(at: date(21, 9))
        model.setOpen(true)
        await model.loadBrowse()
        return model
    }

    private func go(_ model: ScheduleModel, _ action: ScheduleKeyAction) async {
        if model.apply(action) == .load { await model.loadBrowse() }
    }

    @Test func dayOpensOnThePickedEventsDay() async {
        let model = await open(FakeService([event("mon", date(21, 10)), event("fri", date(25, 10))]))
        await go(model, .moveEvent(1))
        #expect(model.selectedEvent?.id == "fri")
        await go(model, .switchMode(.day))
        #expect(model.browser.gridDays == [date(25)])
    }

    @Test func arrowsMoveFromThePickedDayButNotFromADefaultSelection() async {
        let model = await open(FakeService([event("mon", date(21, 10)), event("wed", date(23, 10)), event("sun", date(27, 10))]))
        await go(model, .moveEvent(1))
        await go(model, .move(.day(1)))
        #expect(model.browser.cursor.date == date(24))
        // Thursday is empty: nothing is selected, not Sunday's event.
        #expect(model.selectedRowID == nil)
        #expect(model.listDay == date(24))
        await go(model, .move(.day(1)))
        #expect(model.browser.cursor.date == date(25))
        // ↑ ↓ go from the empty day.
        await go(model, .moveEvent(-1))
        #expect(model.selectedEvent?.id == "wed")
        await go(model, .show(date(25)))
        await go(model, .moveEvent(1))
        #expect(model.selectedEvent?.id == "sun")
    }

    /// An all-day event does not count as today's next one either.
    @Test func withNoMoreEventsTodayNothingIsSelected() async {
        let model = await open(FakeService([event("trip", date(21), until: date(22)), event("early", date(21, 7)), event("fri", date(25, 10)),
                                            event("sat", date(26, 10))]))
        #expect(model.selectedRowID == nil && model.joinTarget == nil)
        for (action, expected) in [(ScheduleKeyAction.moveEvent(1), "fri"), (.moveEvent(-1), "early"), (.focusEvent(1), "fri"),
                                   (.focusEvent(-1), "early"), (.moveEvent(8), "sat")] {
            await go(model, .today)
            #expect(model.selectedRowID == nil)
            await go(model, action)
            #expect(model.selectedEvent?.id == expected, "\(action)")
        }
    }

    @Test func arrowsFromNothingLookPastTheLoadedDays() async {
        let model = await open(FakeService([event("before", date(1, 10, month: 9)), event("after", date(21, 10, month: 15))]))
        #expect(model.selectedRowID == nil)
        await go(model, .moveEvent(1))
        #expect(model.selectedEvent?.id == "after" && model.rowsToGo == 0)
        await go(model, .today)
        await go(model, .moveEvent(-1))
        #expect(model.selectedEvent?.id == "before" && model.rowsToGo == 0)
        // Nothing that way at all: nothing is selected, and today is still in the list.
        let empty = await open(FakeService([]))
        await go(empty, .moveEvent(1))
        #expect(empty.selectedRowID == nil && empty.rowsToGo == 0 && empty.dayPlan.days.contains { $0.date == date(21) })
    }

    @Test func theClockMovesOnTheMinute() {
        for second in [0.0, 0.5, 30, 59.99] {
            let now = date(21, 9).addingTimeInterval(second)
            let next = now.addingTimeInterval(ScheduleController.untilNextMinute(from: now))
            #expect(calendar.component(.minute, from: next) == 1 && calendar.component(.second, from: next) == 0, "\(second)")
        }
    }

    @Test func aTripStartedEarlierIsSelectedOnTheCursorDay() async {
        let model = await open(FakeService([event("trip", date(18), until: date(24))]))
        await go(model, .moveEvent(-1))
        let monday = model.dayPlan.days.first { $0.date == date(21) }!
        #expect(model.selectedRowID == monday.rowID(for: monday.events[0]))
    }

    @Test(arguments: [ScheduleViewMode.month, .year]) func escClosesThePaneAtOnce(mode: ScheduleViewMode) async {
        let model = await open(FakeService([event("mon", date(21, 10))]))
        await go(model, .switchMode(mode))
        await go(model, .enterPane)
        #expect(model.browser.paneShown && model.browser.focusedEventID == "mon")
        await go(model, .stepBack)
        #expect(!model.browser.paneShown && !model.browser.paneFocused && model.browser.focusedEventID == nil)
    }

    @Test func peopleAndNotesGoWhenThePanelCloses() async {
        let model = await open(FakeService([event("mon", date(21, 10))]))
        await go(model, .toggleDetails)
        await model.readExtras(for: model.selectedEvent!)
        #expect(model.openExtras?.notes == AttributedString("Notes of mon"))
        model.setOpen(false)
        #expect(model.openExtras == nil)
        await model.readExtras(for: event("mon", date(21, 10)))
        #expect(model.openExtras == nil)
    }

    @Test func arrowsLookPastTheLoadedDays() async {
        let model = await open(FakeService([event("before", date(1, 10, month: 2)), event("mon", date(21, 10))]))
        await go(model, .switchMode(.day))
        await go(model, .moveEvent(1))
        #expect(model.browser.focusedEventID == "mon")
        await go(model, .moveEvent(1))
        #expect(model.browser.focusedEventID == "mon" && !model.browser.isSearching)
        model.browser.focus("mon")
        await go(model, .moveEventDay(-1))
        #expect(model.browser.focusedEventID == "before")
        #expect(model.browser.cursor.date == date(1, month: 2))
    }

    @Test func aMoveEndsTheSearch() async {
        let model = await open(FakeService([event("mon", date(21, 10)), event("far", date(1, 10, month: 2).addingTimeInterval(365 * 86_400))]))
        await go(model, .switchMode(.day))
        model.browser.focus("mon")
        #expect(model.apply(.moveEventDay(1)) == .load && model.browser.isSearching)
        await go(model, .move(.day(1)))
        #expect(model.browser.cursor.date == date(22) && model.browser.focusedEventID == nil)
    }

    @Test func pickingAnotherEventEndsTheSearch() async {
        let model = await open(FakeService([event("a", date(21, 10)), event("b", date(21, 12)), event("far", date(30, 10, month: 13))]))
        await go(model, .switchMode(.day))
        for pick in [{ model.browser.focus("b") }, { model.browser.focusEvent(-1, now: model.now) }] {
            model.browser.focus("a")
            #expect(model.apply(.moveEventDay(1)) == .load && model.browser.isSearching)
            pick()
            await model.loadBrowse()
            #expect(model.browser.focusedEventID == "b" && model.browser.cursor.date == date(21))
        }
    }

    @Test func aCalendarChangeEndsAStepThatIsStillLooking() async {
        let model = await open(FakeService([event("a", date(21, 7)), event("b", date(21, 10)), event("c", date(30, 10, month: 13))]))
        #expect(model.selectedEvent?.id == "b" && model.apply(.moveEvent(1)) == .load && model.rowsToGo == 1)
        model.calendarStoreDidChange()
        #expect(model.rowsToGo == 0)
    }

    @Test func aStepThatFindsNothingLeavesTheListAsItWas() async {
        for events in [[], [event("mon", date(21, 10))]] {
            let model = await open(FakeService(events))
            let range = model.browser.listRange
            for _ in 0..<3 { await go(model, .moveEvent(1)) }
            #expect(model.browser.listRange == range && model.browser.isListLoaded && model.selectedEvent?.id == events.first?.id)
        }
    }

    @Test func deniedAccessLeavesNothingToJoin() async {
        let service = FakeService([event("mon", date(21, 10))])
        for mode in [ScheduleViewMode.day, .schedule] {
            await service.change(to: [event("mon", date(21, 10))])
            let model = await open(service)
            await go(model, .switchMode(mode))
            #expect(model.joinTarget?.id == "mon")
            await service.change(to: [], access: .denied)
            await model.refresh(at: date(21, 9))
            #expect(model.joinTarget == nil && model.browser.detailEvents.isEmpty && model.navigableRows.isEmpty, "\(mode)")
        }
    }

    @Test func aRefreshReplacesOlderCopiesWithoutAReportedChange() async {
        let service = FakeService([event("mon", date(21, 10))])
        let model = await open(service)
        var moved = event("mon", date(21, 10))
        moved.title = "Moved"
        await service.change(to: [moved])
        await model.refresh(at: date(21, 9))
        #expect(model.isStale)
        await model.loadBrowse()
        #expect(model.selectedEvent?.title == "Moved" && !model.isStale)
    }

    @Test func anotherTimeZoneKeepsThePickedEvent() async {
        defer { ScheduleFormat.calendar = .current }
        let model = await open(FakeService([event("mon", date(21, 11)), event("tue", date(22, 11))]))
        await go(model, .moveEvent(1))
        #expect(model.selectedEvent?.id == "tue")
        var other = calendar
        other.timeZone = TimeZone(secondsFromGMT: calendar.timeZone.secondsFromGMT(for: date(21)) + 3_600)!
        model.updateNow(model.now.addingTimeInterval(1), calendar: other)
        await model.loadBrowse()
        #expect(model.selectedEvent?.id == "tue" && model.listDay == other.startOfDay(for: date(22, 11)))
    }

    /// The day marked while the list is scrolled by hand is one it shows, and other views open on what is on screen.
    @Test func theScrolledDayEndsWhenTheListMoves() async {
        defer { ScheduleFormat.calendar = .current }
        let service = FakeService([event("mon", date(21, 11)), event("mon2", date(21, 13)), event("thu", date(24, 11))])
        let model = await open(service)
        model.listScrolled(to: date(24))
        await go(model, .switchMode(.day))
        #expect(model.browser.cursor.date == date(24))

        // Details beside the list are of another day than the one on top.
        await go(model, .switchMode(.schedule))
        await go(model, .today)
        await go(model, .toggleDetails)
        model.listScrolled(to: date(24))
        await go(model, .switchMode(.day))
        #expect(model.browser.cursor.date == date(21))
        await go(model, .toggleDetails)

        // The selected event is gone: the list goes to another one.
        await go(model, .switchMode(.schedule))
        await go(model, .today)
        #expect(model.selectedEvent?.id == "mon")
        model.listScrolled(to: date(24))
        await service.set([event("mon2", date(21, 13)), event("thu", date(24, 11))])
        model.calendarStoreDidChange()
        await model.refresh(at: model.now)
        await model.loadBrowse()
        #expect(model.selectedEvent?.id == "mon2" && model.scrolledDay == nil)

        // S in Schedule keeps the event picked before the scroll.
        model.listScrolled(to: date(24))
        await go(model, .switchMode(.schedule))
        #expect(model.selectedEvent?.id == "mon2" && model.browser.cursor.date == date(21))

        model.listScrolled(to: date(24))
        var other = calendar
        other.timeZone = TimeZone(secondsFromGMT: calendar.timeZone.secondsFromGMT(for: date(21)) - 6 * 3_600)!
        model.updateNow(model.now.addingTimeInterval(1), calendar: other)
        #expect(model.scrolledDay == nil && model.markedDay == model.browser.cursor.date)
    }

    @Test func viewsFillOnceAccessIsAllowed() async {
        let model = await open(FakeService([event("mon", date(21, 10))], access: .notDetermined))
        await go(model, .switchMode(.day))
        #expect(model.browser.detailEvents.isEmpty)
        await model.requestAccess()
        #expect(model.browser.detailRange != nil)
    }

    @Test func oldRowsAreStaleUntilTheListReloads() async {
        let model = await open(FakeService([event("mon", date(21, 10))]))
        #expect(!model.isStale)
        model.calendarStoreDidChange()
        await model.refresh(at: date(21, 9))
        #expect(model.selectedEvent != nil && model.isStale)
        await model.loadBrowse()
        #expect(!model.isStale)
    }

    @Test func dayKeepsItsEventsWhileACalendarChangeReloads() async {
        let model = await open(FakeService([event("mon", date(21, 10))]))
        await go(model, .switchMode(.day))
        await go(model, .moveEvent(1))
        model.calendarStoreDidChange()
        #expect(model.browser.cursorDayEvents(now: model.now).map(\.id) == ["mon"])
        // On screen, but not to be joined or opened.
        #expect(model.joinTarget == nil)
    }

    @Test func reopeningDropsThePickedRow() async {
        let model = await open(FakeService([event("mon", date(21, 10)), event("fri", date(25, 10))]))
        await go(model, .moveEvent(1))
        #expect(model.selectedEvent?.id == "fri")
        model.setOpen(false)
        model.setOpen(true)
        #expect(model.selectedEvent?.id == "mon")
    }

    @Test func openingAfterMidnightShowsToday() async {
        let model = ScheduleModel(service: FakeService([]))
        await model.refresh(at: Date().addingTimeInterval(-2 * 86_400))
        let controller = ScheduleController(model: model, presentsWindow: false)
        controller.open()
        #expect(model.browser.isToday(Date()))
        controller.close()
    }

    /// Space, the arrows and ↩ work on "Busy" blocks; ⌘O does nothing.
    @Test func hiddenEventsKeepTheirKeys() async {
        for mode in ScheduleViewMode.allCases {
            let model = await open(twoDays)
            await go(model, .switchMode(mode))
            await go(model, .toggleHidden)
            await go(model, .toggleDetails)
            #expect(model.browser.paneShown, "\(mode)")
            await go(model, .toggleDetails)
            #expect(!model.browser.paneShown, "\(mode)")
            if mode == .month || mode == .year { await go(model, .enterPane) }
            await go(model, .moveEvent(1))
            let event = model.joinTarget
            #expect(event?.title == "Busy" && event?.calendarTitle == "", "\(mode)")
            #expect(event?.meeting == nil && event?.calendarURL == nil && event?.selectaJoinURL == nil, "\(mode)")
            #expect(model.apply(.join) == .join && model.apply(.openEvent) == .handled)
            // The event stays selected when the titles come back.
            await go(model, .toggleHidden)
            #expect(model.joinTarget?.id == event?.id && model.joinTarget?.title == event?.id, "\(mode)")
        }
    }

    @Test func aShortTitleNamesOneMonthOnce() async {
        let model = await open(FakeService([]))
        await go(model, .switchMode(.month))
        #expect(!ScheduleFormat.title(model, short: true).contains("–"))
    }

    @Test func anEventOverMidnightShowsItsEndOnTheLaterDay() {
        let night = event("deploy", date(21, 22), hours: 4)
        #expect(ScheduleFormat.dayTime(night, on: date(21)) == ScheduleFormat.time(date(21, 22)))
        #expect(ScheduleFormat.dayTime(night, on: date(22)) == "until \(ScheduleFormat.time(date(22, 2)))")
        #expect(ScheduleFormat.dayRange(night, on: date(21)) == ScheduleFormat.range(date(21, 22), date(22, 2)))
        #expect(ScheduleFormat.dayRange(night, on: date(22)) == ScheduleFormat.dayTime(night, on: date(22)))
        #expect(ScheduleFormat.blockRange(night, on: date(22)) == ScheduleFormat.range(date(21, 22), date(22, 2)))
        let trip = event("trip", date(21, 22), until: date(24, 9))
        #expect([21, 22].map { ScheduleFormat.blockRange(trip, on: date($0)) } == [21, 22].map { ScheduleFormat.dayRange(trip, on: date($0)) })
        #expect(ScheduleFormat.dayRange(trip, on: date(21)) == "\(ScheduleFormat.time(date(21, 22))) – \(ScheduleFormat.shortDate(date(24)))")
    }

    @Test func theScheduleListHasNoEnd() async {
        let far = (1...9).map { event("m\($0)", date(5, 10, month: 12 + 2 * $0)) }
        let past = event("past", date(1, 10, month: 3))
        let model = await open(FakeService([past, event("mon", date(21, 10))] + far))
        for next in far.map(\.id) {
            await go(model, .moveEvent(1))
            #expect(model.selectedEvent?.id == next)
        }
        // Nothing after the last one: it stays.
        await go(model, .moveEvent(1))
        #expect(model.selectedEvent?.id == "m9" && model.rowsToGo == 0)
        for _ in 0..<10 { await go(model, .moveEvent(-1)) }
        #expect(model.selectedEvent?.id == "past")
        await go(model, .switchMode(.day))
        #expect(model.browser.gridDays == [date(1, month: 3)])
    }

    @Test func theListOpensWithAWeekAndLoadsOnlyYesterdayByItself() async {
        let model = await open(FakeService([event("mon", date(21, 10))]))
        #expect(model.browser.listRange == date(21)..<date(28))
        for _ in 0..<3 { await model.extendList(-1, showing: date(21), byHand: false) }
        #expect(model.browser.listRange == date(20)..<date(28) && model.browser.isListLoaded)
        await model.extendList(-1, showing: date(20))
        #expect(model.browser.listRange == date(13)..<date(28))
        await model.extendList(1, showing: date(21), byHand: false)
        #expect(model.browser.listRange == date(13)..<date(28, month: 13).addingTimeInterval(-24 * 86_400) && model.selectedEvent?.id == "mon")
    }

    @Test func aBusyListLetsTheFarDaysGo() async {
        let busy = (-120..<120).flatMap { day in
            (0..<8).map { event("\(day)-\($0)", date(21, 9 + $0).addingTimeInterval(Double(day) * 86_400)) }
        }
        let model = await open(FakeService(busy))
        for _ in 0..<6 { await model.extendList(1, showing: model.dayPlan.days.last!.date) }
        #expect(model.dayPlan.days.count <= 56)
        #expect(model.selectedEvent != nil)
        // Every day is there once, whole.
        #expect(model.dayPlan.days.dropFirst().dropLast().allSatisfy { $0.events.count == 8 })
        await go(model, .today)
        #expect(model.listDay == date(21) && model.dayPlan.days.contains { $0.date == date(21) })
    }

    @Test func commandArrowsMoveMonthByFourWeeks() async {
        let model = await open(FakeService([]))
        await go(model, .switchMode(.month))
        let top = model.browser.monthTop
        await go(model, .move(ScheduleKeys.period(mode: .month, sign: 1)))
        #expect(model.browser.monthTop == calendar.date(byAdding: .day, value: 28, to: top))
        await go(model, .move(ScheduleKeys.period(mode: .month, sign: -1)))
        #expect(model.browser.monthTop == top && model.browser.cursor.date == date(21))
    }

    @Test func aDoubleClickOpensDetailsAndKeepsThemOpen() async {
        let model = await open(FakeService([event("mon", date(21, 10))]))
        for _ in 0..<2 {
            await go(model, .showDetails)
            #expect(model.browser.paneShown)
        }
    }

    @Test func theFooterHasFiveActionsInEveryView() async {
        let model = await open(FakeService([]))
        for mode in ScheduleViewMode.allCases {
            await go(model, .switchMode(mode))
            let actions = ScheduleView.actions(model: model, onRefresh: {}, onClose: {}).map(\.action)
            #expect(PanelActions.footer(actions).count == 5)
        }
    }

    /// ⌘↑ and ⌘↓ go where the menu says.
    @Test func theMenuNamesTheJumpsInADay() async {
        let model = await open(twoDays)
        func jumps() -> [String] {
            ScheduleView.actions(model: model, onRefresh: {}, onClose: {}).map(\.action)
                .filter { [.jumpUp, .jumpDown].contains($0.id) }.map { $0.isEnabled ? $0.title : "-" }
        }
        #expect(jumps() == [])
        for mode in [ScheduleViewMode.day, .week] {
            await go(model, .switchMode(mode))
            await go(model, .today)
            #expect(model.browser.focusedEventID == "mon" && jumps() == ["First Event", "Last Event"])
            await go(model, .jumpInDay(1))
            #expect(model.browser.focusedEventID == "late")
            await go(model, .jumpInDay(-1))
            #expect(model.browser.focusedEventID == "early" && jumps() == ["Whole Day", "Last Event"])
            await go(model, .jumpInDay(-1))
            #expect(model.browser.focusedEventID == nil && jumps() == ["-", "First Event"])
            await go(model, .show(date(24)))
            #expect(jumps() == ["-", "-"])
        }
    }

    /// In the day pane of Month and Year ⌘↑ and ⌘↓ go to the day's events, as in Day, and never out of the pane.
    @Test func commandArrowsJumpInTheDayPane() async {
        let model = await open(FakeService([event("holiday", date(21), until: date(22)), event("trip", date(21), until: date(22)),
                                            event("mon", date(21, 10)), event("noon", date(21, 12)), event("late", date(21, 15))]))
        func jumps() -> [String] {
            ScheduleView.actions(model: model, onRefresh: {}, onClose: {}).map(\.action)
                .filter { [.jumpUp, .jumpDown].contains($0.id) }.map { $0.isEnabled ? $0.title : "-" }
        }
        for mode in [ScheduleViewMode.month, .year] {
            await go(model, .switchMode(mode))
            #expect(jumps() == [], "\(mode)")
            await go(model, .enterPane)
            #expect(model.browser.focusedEventID == "holiday" && jumps() == ["-", "First Event"], "\(mode)")
            for (sign, id, titles) in [(1, "mon", ["First Event", "Last Event"]), (1, "late", ["First Event", "Last Event"]),
                                       (-1, "mon", ["First Event", "Last Event"]), (-1, "holiday", ["-", "First Event"]),
                                       (-1, "holiday", ["-", "First Event"])] {
                await go(model, .jumpInDay(sign))
                #expect(model.browser.focusedEventID == id && jumps() == titles, "\(mode) \(id)")
                #expect(model.browser.paneFocused && model.browser.cursor.date == date(21), "\(mode)")
            }
            await go(model, .stepBack)
            // The pane of a day without events keeps the keys.
            await go(model, .show(date(24)))
            await go(model, .togglePane)
            for sign in [-1, 1] { await go(model, .jumpInDay(sign)) }
            #expect(model.browser.paneFocused && jumps() == [], "\(mode)")
            await go(model, .togglePane)
            await go(model, .show(date(21)))
        }
    }

    /// Day and Week: the pane lists a day without a selected event; one picked there leaves the list, one of the grid does not.
    @Test func thePaneListsTheSelectedDay() async {
        let model = await open(twoDays)
        for mode in [ScheduleViewMode.day, .week] {
            await go(model, .switchMode(mode))
            model.browser.focus("late")
            // "+2 more" on a day, also on the one with the selected event.
            await go(model, .show(date(21)))
            await go(model, .showDetails)
            let browser = model.browser
            #expect(browser.mode == mode && browser.paneShown && browser.focusedEventID == nil && browser.paneListsDay, "\(mode)")
            browser.focusInPane("late")
            #expect(browser.focusedEventID == "late" && browser.paneListsDay && !browser.paneFocused, "\(mode)")
            await go(model, .moveEvent(-1))
            #expect(browser.focusedEventID != "late" && browser.paneListsDay, "\(mode): the keys keep it")
            await go(model, .jumpInDay(1))
            #expect(browser.focusedEventID == "late" && browser.paneListsDay, "\(mode): ⌘↓ too")
            browser.focus("late")
            #expect(!browser.paneListsDay, "\(mode)")
            await go(model, .showDetails)
            await go(model, .toggleDetails)
        }
    }

    /// Every view lists a day's all-day events, Year too: a holiday is not "No events".
    @Test func yearListsAllDayEvents() async {
        let model = await open(FakeService([event("holiday", date(21), until: date(22)), event("mon", date(21, 10))]))
        for mode in ScheduleViewMode.allCases {
            await go(model, .switchMode(mode))
            #expect(model.browser.cursorDayEvents(now: date(21, 9)).map(\.id) == ["holiday", "mon"], "\(mode)")
        }
    }

    @Test func theGridScrollsOnlyAsFarAsAnEventNeeds() {
        func top(_ event: ClosedRange<Double>) -> Double { ScheduleGridScroller.top(showing: event, from: 9, visible: 10) }
        #expect(top(10...11) == 9 && top(18...19) == 9)
        #expect(top(7.5...8) == 7.5 && top(8...12) == 8)
        #expect(top(20...21.5) == 11.5)
        // Longer than the view: from its start.
        #expect(top(10...23) == 10)
        // An hour of the view is under the all-day events.
        func below(_ event: ClosedRange<Double>) -> Double { ScheduleGridScroller.top(showing: event, from: 9, visible: 10, covered: 1) }
        #expect(below(10...11) == 9 && below(9.5...10) == 8.5 && below(0...1) == -1 && below(18.5...19.5) == 9.5)
    }

    /// ⌘↓ from any all-day event goes to the first timed one, not past it to the last.
    @Test func commandDownFromAnAllDayEventGoesToTheFirstTimedOne() async {
        func allDay(_ id: String) -> ScheduleEvent {
            var event = event(id, date(21), until: date(22))
            event.isAllDay = true
            return event
        }
        for mode in [ScheduleViewMode.day, .week] {
            let model = await open(FakeService([allDay("trip"), allDay("visit"), event("mon", date(21, 10)), event("noon", date(21, 12)), event("late", date(21, 15))]))
            await go(model, .switchMode(mode))
            func jumps() -> [String] {
                ScheduleView.actions(model: model, onRefresh: {}, onClose: {}).map(\.action)
                    .filter { [.jumpUp, .jumpDown].contains($0.id) && $0.isEnabled }.map(\.title)
            }
            for id in ["trip", "visit"] {
                model.browser.focus(id)
                #expect(jumps() == ["Whole Day", "First Event"])
                await go(model, .jumpInDay(1))
                #expect(model.browser.focusedEventID == "mon", "\(mode) \(id)")
                await go(model, .jumpInDay(1))
                #expect(model.browser.focusedEventID == "late", "\(mode) \(id)")
            }
            model.browser.focus("visit")
            await go(model, .jumpInDay(-1))
            #expect(model.browser.focusedEventID == nil)

            // Nothing but all-day events: the last of them.
            let days = await open(FakeService([allDay("trip"), allDay("visit")]))
            await go(days, .switchMode(mode))
            days.browser.focus("trip")
            await go(days, .jumpInDay(1))
            #expect(days.browser.focusedEventID == "visit", "\(mode)")
        }
    }

    /// Events of one time stand by title; with H they stay where they were, in the list and in the grid.
    @Test func hiddenEventsKeepTheirOrder() async {
        func named(_ id: String, _ title: String, _ start: Date, until end: Date? = nil) -> ScheduleEvent {
            var event = event(id, start, until: end)
            event.title = title
            event.isAllDay = end != nil
            return event
        }
        let model = await open(FakeService([named("a", "Zebra", date(21), until: date(22)), named("b", "Apple", date(21), until: date(22)),
                                            named("c", "Zoo", date(21, 10)), named("d", "Art", date(21, 10))]))
        func order() -> [String] { model.dayPlan.days.first { $0.date == date(21) }?.events.map(\.id) ?? [] }
        #expect(order() == ["b", "a", "d", "c"])
        await go(model, .toggleHidden)
        #expect(order() == ["b", "a", "d", "c"])
        let grid = model.browser.display(model.browser.detailEvents) { _ in "Busy" }.sorted(by: SchedulePlanner.eventOrder)
        #expect(grid.map(\.id) == ["b", "a", "d", "c"] && grid.allSatisfy { $0.title == "Busy" })
    }

    /// With H an all-day event does not tell whether it is free.
    @Test func hiddenAllDayEventsDoNotSayFree() {
        var trip = event("trip", date(21), until: date(22))
        trip.isBusy = false
        #expect(trip.masked("Busy").isBusy)
        var lunch = event("lunch", date(21, 13))
        lunch.isBusy = false
        #expect(!lunch.masked("Busy").isBusy)
    }

    /// Esc, ⌘W and Close forget the place, as in the other panels.
    @Test func escForgetsThePlace() async {
        let model = await open(twoDays)
        keepPlace(model, 60)
        await go(model, .move(.day(1)))
        let closed = ContinuousClock.now
        model.setOpen(false, at: closed)
        model.setOpen(true, at: closed)
        #expect(model.browser.cursor.date == date(21))
    }

    @Test func midnightMovesOnlyAPanelThatIsOnToday() async {
        for mode in ScheduleViewMode.allCases {
            let model = await open(twoDays)
            await go(model, .switchMode(mode))
            #expect(!model.updateNow(date(21, 23)))
            #expect(model.updateNow(date(22, 0).addingTimeInterval(1)), "\(mode)")
            #expect(model.browser.cursor.date == date(22), "\(mode)")
            await go(model, .move(.day(1)))
            #expect(!model.updateNow(date(24, 1)))
            #expect(model.browser.cursor.date == date(23), "\(mode)")
        }
        // Another day's event picked in the list: it is not on today either.
        let model = await open(twoDays)
        for _ in 0..<2 { await go(model, .moveEvent(1)) }
        #expect(model.selectedEvent?.id == "tue")
        model.updateNow(date(22, 1))
        #expect(model.selectedEvent?.id == "tue" && model.browser.cursor.date == date(21))
    }

    @Test func anotherTimeZoneKeepsTheLocalDay() async {
        let model = await open(FakeService([]))
        defer { ScheduleFormat.calendar = .current }
        for zone in ["Pacific/Kiritimati", "Pacific/Pago_Pago", "Asia/Beirut"] {
            await go(model, .switchMode(.day))
            await go(model, .show(ScheduleDates.day(3, after: model.now, calendar: model.browser.calendar)))
            let day = ScheduleLocalDate(model.browser.cursor.date, calendar: model.browser.calendar)
            var other = calendar
            other.timeZone = TimeZone(identifier: zone)!
            #expect(model.updateNow(model.now.addingTimeInterval(1), calendar: other))
            #expect(model.browser.cursor.date == day.start(in: other) && model.browser.gridDays == [day.start(in: other)], "\(zone)")
            #expect(ScheduleFormat.calendar == other)
            await model.loadBrowse()
            #expect(model.browser.detailRange?.contains(day.start(in: other)) == true)
        }
    }

    @Test func anEventFromSelectaIsSelectedInTheView() async {
        for (mode, shown) in [(ScheduleViewMode.schedule, ScheduleViewMode.schedule), (.day, .day), (.week, .week), (.month, .schedule),
                              (.year, .schedule)] {
            let model = await open(twoDays)
            await go(model, .switchMode(mode))
            model.selectEvent("tue")
            await model.loadBrowse()
            #expect(model.joinTarget?.id == "tue" && model.mode == shown, "\(mode)")
            #expect(model.browser.cursor.date == date(22) && model.browser.paneShown)
            // Month and Year come back with the next open, and the details close.
            model.setOpen(false)
            model.setOpen(true)
            #expect(model.mode == mode && !model.browser.paneShown)
            await go(model, .switchMode(shown))
            #expect(!model.browser.paneShown)
            // A pane the person opened stays.
            await go(model, .toggleDetails)
            model.selectEvent("tue")
            model.setOpen(false)
            model.setOpen(true)
            await go(model, .switchMode(shown))
            #expect(model.browser.paneShown)
        }
    }

    @Test func viewsAndHiddenTitlesOutliveTheApp() throws {
        let suite = "ting.schedule.modes.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = ScheduleModel(service: FakeService([]), modeDefaults: defaults)
        #expect(first.mode == .schedule && !first.browser.eventsHidden)
        _ = [ScheduleKeyAction.switchMode(.day), .changeDayCount(2), .toggleHidden].map(first.apply)
        let second = ScheduleModel(service: FakeService([]), modeDefaults: defaults)
        #expect(second.mode == .day && second.browser.dayCount == 3 && second.browser.eventsHidden)
        _ = second.apply(.toggleHidden)
        #expect(!second.browser.eventsHidden)
        #expect(!ScheduleModel(service: FakeService([]), modeDefaults: defaults).browser.eventsHidden, "the second H is kept too")
    }

    @Test func calendarsTurnedOffLeaveAtOnce() async {
        let model = await open(twoDays)
        await go(model, .switchMode(.week))
        var config = Config()
        config.schedule.calendars = ["other"]
        model.configure(config)
        #expect(model.events.isEmpty && model.browser.detailEvents.isEmpty)
    }

    private func keepPlace(_ model: ScheduleModel, _ seconds: Int) {
        var config = Config()
        config.keepSearchFor = seconds
        model.configure(config)
    }

    /// Closes the panel as a focus loss does and opens it `seconds` later.
    private func reopen(_ model: ScheduleModel, after seconds: Int) async {
        let closed = ContinuousClock.now
        model.setOpen(false, keepsPlace: true, at: closed)
        model.setOpen(true, at: closed + .seconds(seconds))
        await model.loadBrowse()
    }

    private var twoDays: FakeService {
        FakeService([event("leave", date(21), until: date(22)), event("early", date(21, 7)),
                     event("mon", date(21, 10)), event("late", date(21, 15)), event("tue", date(22, 10))])
    }

    @Test func thePanelOpensOnTheNextEvent() async {
        let model = await open(twoDays)
        #expect(model.selectedEvent?.id == "mon")
        for mode in [ScheduleViewMode.day, .week] {
            await go(model, .switchMode(mode))
            #expect(model.browser.focusedEventID == "mon" && !model.browser.hasPickedEvent)
            await go(model, .moveEvent(1))
            #expect(model.browser.focusedEventID == "late" && model.browser.hasPickedEvent)
            await go(model, .today)
            #expect(model.browser.focusedEventID == "mon" && !model.browser.hasPickedEvent)
        }
    }

    @Test func aClosedPanelKeepsItsPlaceForAWhile() async {
        for mode in ScheduleViewMode.allCases {
            let model = await open(twoDays)
            keepPlace(model, 60)
            await go(model, .switchMode(mode))
            await go(model, .move(.day(1)))
            await reopen(model, after: 59)
            #expect(model.browser.cursor.date == date(22) && model.mode == mode)
            await reopen(model, after: 60)
            #expect(model.browser.cursor.date == date(21) && model.mode == mode)
            keepPlace(model, 0)
            await go(model, .move(.day(1)))
            await reopen(model, after: 0)
            #expect(model.browser.cursor.date == date(21))
        }
    }

    @Test func aClosedPanelKeepsThePickedEvent() async {
        let model = await open(twoDays)
        keepPlace(model, 60)
        await go(model, .moveEvent(1))
        await reopen(model, after: 5)
        #expect(model.selectedEvent?.id == "late")
        await reopen(model, after: 61)
        #expect(model.selectedEvent?.id == "mon")
        await go(model, .switchMode(.week))
        await go(model, .moveEvent(1))
        await reopen(model, after: 5)
        #expect(model.browser.focusedEventID == "late")
        await reopen(model, after: 61)
        #expect(model.browser.focusedEventID == "mon")
    }

    /// Nothing was changed: the next event is looked for again, also within the time.
    @Test func anUntouchedPanelOpensOnTheNextEventOfThen() async {
        for mode in [ScheduleViewMode.schedule, .day] {
            let model = await open(twoDays)
            keepPlace(model, 180)
            await go(model, .switchMode(mode))
            model.setOpen(false, keepsPlace: true)
            model.updateNow(date(21, 12))
            model.setOpen(true)
            await model.loadBrowse()
            #expect((mode == .schedule ? model.selectedEvent?.id : model.browser.focusedEventID) == "late")
        }
    }

    @Test func hiddenTitlesStayHidden() async {
        let model = await open(twoDays)
        await go(model, .switchMode(.day))
        await go(model, .toggleHidden)
        await reopen(model, after: 500)
        #expect(model.browser.eventsHidden && model.browser.focusedEventID == "mon")
        await go(model, .toggleHidden)
        #expect(model.browser.focusedEventID == "mon")
    }

    @Test func aStepToADayNearByLeavesTheListWhereItIs() async {
        let model = await open(twoDays)
        let (range, alignment, reveal) = (model.browser.listRange, model.browser.listAlignment, model.browser.listReveal)
        await go(model, .move(.day(1)))
        #expect(model.selectedEvent?.id == "tue" && model.listDay == date(22))
        #expect(model.browser.listRange == range && model.browser.listAlignment == alignment && model.browser.listReveal == reveal + 1)
        // Past the loaded days the list grows, and still does not start over.
        for _ in 0..<40 { await go(model, .move(.day(1))) }
        #expect(model.browser.listRange.contains(model.browser.cursor.date) && model.browser.isListLoaded)
        #expect(model.browser.listRange.lowerBound == range.lowerBound && model.browser.listAlignment == alignment)
        await go(model, .show(date(23)))
        #expect(model.browser.listAlignment == alignment + 1)
    }

    @Test func aDaysAllDayEventsAreOneRowInTheList() async {
        let model = await open(FakeService([
            event("mon", date(21, 10)),
            event("a", date(22), until: date(23)), event("b", date(22), until: date(23)), event("c", date(22), until: date(23)),
            event("tue", date(22, 10)),
            event("d", date(23), until: date(24)), event("e", date(23), until: date(24)),
            event("f", date(24), until: date(25)), event("thu", date(24, 9)),
        ]))
        func walk(_ action: ScheduleKeyAction, _ expected: [String]) async {
            for id in expected {
                await go(model, action)
                #expect(model.selectedEvent?.id == id)
            }
        }
        let (up, down, left, right) = (ScheduleKeyAction.moveEvent(-1), ScheduleKeyAction.moveEvent(1),
                                       ScheduleKeyAction.focusEvent(-1), ScheduleKeyAction.focusEvent(1))
        await walk(down, ["a", "tue", "d", "f", "thu", "thu"])
        await walk(up, ["f", "d", "tue", "a", "mon", "mon"])
        await walk(right, ["a", "b", "c", "tue", "d", "e", "f", "thu"])
        await walk(left, ["f", "e", "d", "tue", "c", "b"])
        // From the middle of the row ↑ ↓ leave it.
        await walk(down, ["tue"])
        await walk(left, ["c", "b"])
        await walk(up, ["mon"])
        // ⌘ goes by days.
        await walk(.move(.day(1)), ["a", "d", "f"])
    }

    /// Nothing further: ↑ ↓ leave the selection on the all-day event it is on.
    @Test func upFromTheListsFirstRowKeepsTheAllDayEvent() async {
        let model = await open(FakeService([event("a", date(21), until: date(22)), event("b", date(21), until: date(22))]))
        await go(model, .focusEvent(-1))
        #expect(model.selectedEvent?.id == "b")
        for delta in [-1, 1] {
            await go(model, .moveEvent(delta))
            #expect(model.selectedEvent?.id == "b" && model.rowsToGo == 0)
        }
    }

    @Test func anOrganiserWithoutAReplyIsComing() {
        typealias Person = ScheduleEventExtras.Person
        #expect(Person(name: "A", reply: .noAnswer, isOrganiser: true).reply == .accepted)
        #expect(Person(name: "A", reply: .declined, isOrganiser: true).reply == .declined)
        #expect(Person(name: "A", reply: .noAnswer).reply == .noAnswer)
    }

    @Test func showingPeopleIsKeptInTheSettings() throws {
        let saved = try JSONEncoder().encode(ScheduleSettings(showsPeople: false))
        #expect(try !JSONDecoder().decode(ScheduleSettings.self, from: saved).showsPeople)
        #expect(try JSONDecoder().decode(ScheduleSettings.self, from: Data("{}".utf8)).showsPeople)
    }

    /// Fair and 1:1 on the left, Drawing over both on the right, and a day with one event on each side.
    @Test func sidewaysArrowsTakeTheEventBesideFirst() async {
        let model = await open(FakeService([
            event("concert", date(20, 18), hours: 2),
            event("fair", date(21, 15), hours: 4), event("drawing", date(21, 18), hours: 2.5), event("1:1", date(21, 19), hours: 0.5),
            event("class", date(22, 18)),
        ]))
        await go(model, .switchMode(.week))
        func walk(_ action: ScheduleKeyAction, _ expected: [String]) async {
            for id in expected {
                await go(model, action)
                #expect(model.browser.focusedEventID == id)
            }
        }
        // The week opens on the next event, Fair: Drawing is beside it.
        #expect(model.browser.focusedEventID == "fair" && !model.browser.hasPickedEvent)
        await walk(.moveEventDay(1), ["drawing", "class"])
        await walk(.moveEventDay(-1), ["drawing", "fair", "concert"])
        await walk(.moveEventDay(1), ["fair", "drawing"])
        // By start time, as before.
        await walk(.moveEvent(1), ["1:1"])
        await walk(.moveEventDay(1), ["drawing"])
        // Nothing beside the event the panel opened on: the day before.
        await go(model, .today)
        await go(model, .moveEventDay(-1))
        #expect(model.browser.focusedEventID == nil && model.browser.cursor.date == date(20))
    }

    /// ⌘O and ↩ are dimmed in the footer when they would do nothing.
    @Test func theFooterDimsWhatDoesNothing() async {
        var linked = event("mon", date(21, 10))
        linked.calendarItemID = "mon"
        linked.meeting = ScheduleMeetingLink(url: URL(string: "https://meet.google.com/abc-defg-hij")!, platform: .googleMeet)
        let model = await open(FakeService([linked, event("late", date(21, 15))]))
        var opened: [URL] = []
        let controller = controller(model) { opened.append($0); return true }
        func dimmed() -> [String] {
            ScheduleView.actions(model: model, onRefresh: {}, onClose: {}).footerCommands.filter { !$0.isEnabled }.map(\.action)
        }
        #expect(model.selectedEvent?.id == "mon" && dimmed() == [])
        await go(model, .moveEvent(1))
        #expect(dimmed() == ["calendar", "join"], "neither a Calendar link nor a meeting")
        await go(model, .show(date(23)))
        #expect(dimmed() == ["calendar", "join"], "no event")
        var toasts: [String] = []
        controller.onToast = { message, _ in toasts.append(message) }
        controller.perform(.openEvent)
        #expect(opened.isEmpty && model.isOpen && toasts == [])
        await go(model, .today)
        await go(model, .toggleHidden)
        #expect(dimmed() == ["calendar"], "↩ joins with hidden titles too")
        // No key tells which hidden event has a meeting.
        await go(model, .moveEvent(1))
        #expect(model.selectedEvent?.id == "late" && dimmed() == ["calendar"])
        await go(model, .show(date(23)))
        #expect(dimmed() == ["calendar", "join"], "no event")
        await go(model, .today)
        await go(model, .toggleHidden)
        // In Month ↩ goes to the day's events, if it has any.
        await go(model, .switchMode(.month))
        await go(model, .toggleDetails)
        #expect(dimmed() == ["calendar"])
        await go(model, .show(date(23)))
        #expect(dimmed() == ["calendar", "events"])
        await go(model, .today)
        await go(model, .enterPane)
        #expect(dimmed() == [])
        controller.perform(.openEvent)
        #expect(opened == [linked.calendarURL!])
    }

    @Test func upAndDownStayInTheDay() async {
        let model = await open(twoDays)
        for mode in [ScheduleViewMode.day, .week] {
            await go(model, .switchMode(mode))
            await go(model, .today)
            for _ in 0..<6 { await go(model, .moveEvent(1)) }
            #expect(model.browser.focusedEventID == "late" && model.browser.cursor.date == date(21))
            for _ in 0..<3 { await go(model, .moveEvent(-1)) }
            #expect(model.browser.focusedEventID == "leave")
            // Above the first event is the day itself, also after a reload.
            for _ in 0..<2 {
                await go(model, .moveEvent(-1))
                await model.loadBrowse()
                #expect(model.browser.focusedEventID == nil && model.browser.cursor.date == date(21))
            }
            await go(model, .moveEvent(1))
            #expect(model.browser.focusedEventID == "leave")
            model.browser.focus("late")
            await go(model, .moveEventDay(1))
            #expect(model.browser.focusedEventID == "tue" && model.browser.cursor.date == date(22))
        }
    }

    /// Three rows on the 24th and 25th, two on the 26th; the titles give an order other than the rows'.
    @Test func sidewaysArrowsKeepTheAllDayRow() async {
        func allDay(_ id: String, _ title: String, _ day: Int) -> ScheduleEvent {
            ScheduleEvent(id: id, calendarID: "c", calendarTitle: "C", title: title, start: date(day), end: date(day + 1), isAllDay: true)
        }
        let model = await open(FakeService([
            allDay("a24", "Z", 24), allDay("b24", "Y", 24), allDay("c24", "X", 24),
            allDay("a25", "Y", 25), allDay("b25", "Z", 25), allDay("c25", "X", 25),
            allDay("a26", "Z", 26), allDay("b26", "Y", 26),
        ]))
        for mode in [ScheduleViewMode.week, .day] {
            await go(model, .switchMode(mode))
            if mode == .day { while model.browser.dayCount < 4 { await go(model, .changeDayCount(1)) } }
            await go(model, .show(date(26)))
            model.browser.focus("b26")
            for (action, id) in [(ScheduleKeyAction.moveEventDay(-1), "b25"), (.moveEventDay(-1), "b24"), (.moveEvent(1), "c24"),
                                 (.moveEvent(1), "c24"), (.moveEventDay(1), "c25"), (.moveEventDay(1), "b26"),
                                 (.moveEvent(-1), "a26"), (.moveEventDay(-1), "a25")] {
                await go(model, action)
                #expect(model.browser.focusedEventID == id, "\(mode)")
            }
        }
    }

    @Test func anEventOverSeveralDaysIsPastDayByDay() {
        let (trip, now) = (event("trip", date(20), until: date(23)), date(21, 12))
        #expect([20, 21, 22].map { trip.isPast(on: date($0), at: now, calendar: calendar) } == [true, false, false])
        let night = event("night", date(20, 22), hours: 16)
        #expect([20, 21].map { night.isPast(on: date($0), at: now, calendar: calendar) } == [true, false])
        #expect(event("early", date(21, 9)).isPast(on: date(21), at: now, calendar: calendar))
    }

    @Test func lengthsReadTheSameEverywhere() {
        #expect([30, 60, 90, 120].map { ScheduleFormat.length(from: date(21), to: date(21).addingTimeInterval($0 * 60)) }
            == ["30 min", "1 hr", "1h 30m", "2 hr"])
        #expect(ScheduleFormat.left(until: date(21, 10), at: date(21, 9).addingTimeInterval(8 * 60 + 40)) == "52 min")
    }

    @Test func aRunningEventSaysHowLongAgoItStartedThenWhatIsLeft() {
        func progress(_ event: ScheduleEvent, _ minutes: [Double]) -> [String] {
            minutes.map { ScheduleFormat.progress(event, at: date(21, 9).addingTimeInterval($0 * 60)) }
        }
        #expect(progress(event("long", date(21, 9)), [0, 0.9, 1, 5.9, 6, 59]) == ["now", "now", "1 min ago", "5 min ago", "54 min left", "1 min left"])
        #expect(progress(event("short", date(21, 9), hours: 0.1), [3, 4]) == ["3 min ago", "2 min left"])
    }

    @Test func theShortestFreeTimeIsSavedAndKeptInRange() throws {
        let saved = try JSONEncoder().encode(ScheduleSettings(minFreeTime: 20))
        #expect(try JSONDecoder().decode(ScheduleSettings.self, from: saved).minFreeTime == 20)
        #expect(try JSONDecoder().decode(ScheduleSettings.self, from: Data(#"{"minFreeTime": -3}"#.utf8)).minFreeTime == 1)
        #expect(try JSONDecoder().decode(ScheduleSettings.self, from: Data("{}".utf8)).minFreeTime == 5)
    }

    @Test func commandArrowsJumpBetweenTheDayAndItsEnds() async {
        let model = await open(twoDays)
        for mode in [ScheduleViewMode.day, .week] {
            await go(model, .switchMode(mode))
            await go(model, .today)
            #expect(model.browser.focusedEventID == "mon")
            for (sign, id) in [(1, "late"), (1, "late"), (-1, "early"), (-1, nil), (-1, nil), (1, "early"), (1, "late")] as [(Int, String?)] {
                await go(model, .jumpInDay(sign))
                await model.loadBrowse()
                #expect(model.browser.focusedEventID == id && model.browser.cursor.date == date(21))
            }
            model.browser.focus("leave")
            await go(model, .jumpInDay(1))
            #expect(model.browser.focusedEventID == "early")
            model.browser.focus("leave")
            await go(model, .jumpInDay(-1))
            #expect(model.browser.focusedEventID == nil)
        }
        let allDayOnly = await open(FakeService([event("leave", date(21), until: date(22))]))
        await go(allDayOnly, .switchMode(.day))
        await go(allDayOnly, .jumpInDay(1))
        #expect(allDayOnly.browser.focusedEventID == "leave")
    }

    @Test func yearStaysInAMonthForItsSixWeeks() async {
        let model = await open(twoDays)
        await go(model, .switchMode(.year))
        let april = date(1, month: 4)
        await go(model, .show(april))
        let grid = ScheduleDates.monthGrid(containing: april, calendar: calendar)
        // Over the faded days before the 1st, then into March.
        for day in grid.prefix(while: { $0 < april }).reversed() {
            await go(model, .move(.day(-1)))
            #expect(model.browser.cursor.date == day && model.browser.yearMonth == april)
        }
        await go(model, .move(.day(-1)))
        #expect(model.browser.yearMonth == date(1, month: 3))
        // Down through April's six weeks, then on.
        await go(model, .show(date(30, month: 4)))
        while model.browser.cursor.date < grid.last! {
            await go(model, .move(.day(1)))
            #expect(model.browser.yearMonth == april)
        }
        await go(model, .move(.day(1)))
        #expect(model.browser.yearMonth == date(1, month: 5))
        // A click takes the month clicked in; a jump of a year keeps the month.
        await go(model, .show(date(1, month: 4)))
        await go(model, .move(.year(-1)))
        #expect(calendar.dateComponents([.year, .month], from: model.browser.yearMonth) == DateComponents(year: 2025, month: 4))
    }

    @Test func onlyTimedFreeEventsAreDimmed() {
        func free(allDay: Bool) -> ScheduleEvent {
            ScheduleEvent(id: "e", calendarID: "c", calendarTitle: "c", title: "e", start: date(21), end: date(22),
                          isAllDay: allDay, isBusy: false)
        }
        #expect(!free(allDay: true).isDimmed)
        #expect(free(allDay: false).isDimmed)
    }

    @Test func swiftUIDoesNotOwnThePanelWindow() throws {
        _ = NSApplication.shared
        let controller = controller(ScheduleModel(service: ScheduleUnavailableService()))
        let panel = controller.makePanel()
        let content = try #require(panel.contentView)
        #expect(!(content is NSHostingView<ScheduleView>))
        let hosting = try #require(content.subviews.first as? NSHostingView<ScheduleView>)
        for size in [NSSize(width: 762, height: 619), NSSize(width: 600, height: 520)] {
            panel.setFrame(NSRect(origin: .zero, size: size), display: false)
            #expect(hosting.frame == NSRect(origin: .zero, size: size))
        }
    }

    @Test func commandKeysReachCalendar() throws {
        _ = NSApplication.shared
        let model = ScheduleModel(service: ScheduleUnavailableService())
        let controller = controller(model)
        let panel = controller.makePanel()
        func press(_ characters: String, _ keyCode: UInt16) throws -> Bool {
            panel.performKeyEquivalent(with: try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)))
        }
        for (key, code, mode) in [("1", 18, ScheduleViewMode.day), ("2", 19, .week), ("3", 20, .month), ("4", 21, .year), ("5", 23, .schedule)] {
            #expect(try press(key, UInt16(code)))
            #expect(model.mode == mode)
        }
        let today = model.browser.cursor.date
        #expect(try press("\u{F703}", 124))
        #expect(model.browser.cursor.date > today)
        #expect(try press("t", 17))
        #expect(model.browser.cursor.date == today)
    }

    // MARK: ↩ with titles shown and hidden


    private func meeting(_ id: String, _ start: Date, linked: Bool = true) -> ScheduleEvent {
        ScheduleEvent(id: id, calendarID: "c", calendarTitle: "VELVETROOM calendar", title: "ORCHID \(id)", location: "VELVETROOM",
                      meeting: linked ? ScheduleMeetingLink(url: url(id), platform: .googleMeet) : nil,
                      start: start, end: start.addingTimeInterval(3_600), calendarItemID: id)
    }

    private func url(_ id: String) -> URL { URL(string: "https://meet.google.com/\(id)")! }

    private func press(_ panel: SchedulePanel, _ keyCode: UInt16, _ characters: String) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                                  characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
                                                  keyCode: keyCode))
        #expect(panel.handleKey(event), "\(characters) is not taken")
    }

    private func press(_ panel: SchedulePanel, _ letter: String) throws { try press(panel, try #require(KeyCodes.code(for: letter)), letter) }
    private func pressReturn(_ panel: SchedulePanel) throws { try press(panel, VirtualKey.returnKey, "\r") }

    /// A key's own load runs in a task of the controller: until it brought what the test waits for.
    private func wait(_ what: String, until done: () -> Bool) async throws {
        for _ in 0..<400 where !done() { try await Task.sleep(for: .milliseconds(5)) }
        try #require(done(), "timed out: \(what)")
    }

    /// The panel in `mode`, reached by its keys, on the second of the day's two events at one hour. In Month and Year ↩ on
    /// the date opens the day's list first.
    private func panelOnSecondEvent(_ mode: ScheduleViewMode, hidden: Bool, _ service: FakeService,
                                    openURL: @escaping ScheduleController.OpenURL) async throws -> (SchedulePanel, ScheduleController) {
        _ = NSApplication.shared
        let model = await open(service)
        let controller = controller(model, openURL: openURL)
        let panel = controller.makePanel()
        try press(panel, mode.rawValue)
        if hidden { try press(panel, "h") }
        #expect(model.mode == mode && model.browser.eventsHidden == hidden)
        if mode == .month || mode == .year {
            #expect(model.joinTarget == nil && !model.browser.paneShown)
            try pressReturn(panel)
            #expect(model.browser.paneShown && model.browser.paneFocused && model.isOpen, "↩ on a date opens its list")
        }
        try await wait("the first event") { model.joinTarget?.id == "first" }
        try press(panel, VirtualKey.down, "\u{F701}")
        #expect(model.joinTarget?.id == "second")
        #expect(model.joinTarget?.title == (hidden ? "Busy" : "ORCHID second"), "what the views get")
        if hidden { #expect(model.joinTarget?.meeting == nil && model.joinTarget?.location == nil) }
        return (panel, controller)
    }

    /// The box's second line on a day without more events: the next timed event, never its title with H.
    @Test func theNextDaysEventIsTheFirstTimedOne() async throws {
        var allDay = event("trip", date(22, 0))
        allDay.isAllDay = true
        let model = await open(FakeService([event("today", date(21, 10)), allDay, event("later", date(23, 9)), event("next", date(22, 11))]))
        let next = try #require(model.nextDayEvent)
        #expect(next.id == "next")
        let line = ScheduleFormat.next(next, hidden: false, now: model.now)
        #expect(line.hasPrefix("Next: tomorrow ") && line.hasSuffix(", \(next.title)"))
        await go(model, .toggleHidden)
        let hidden = ScheduleFormat.next(model.nextDayEvent, hidden: true, now: model.now)
        #expect(hidden.hasPrefix("Next: tomorrow ") && !hidden.contains(next.title) && !hidden.contains("Busy"))
        #expect(ScheduleFormat.next(nil, hidden: false, now: model.now) == "No busy events in the next 6 days")
    }

    /// One width for every view, kept over a restart; without a drag each view has its own.
    @Test func theDraggedPaneWidthIsRemembered() throws {
        let suite = "ting-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func model() -> ScheduleModel {
            let model = ScheduleModel(service: FakeService([]), calendar: calendar, modeDefaults: defaults)
            model.maxCardWidth = 900
            return model
        }
        let first = model()
        #expect(first.paneWidth(standard: 186, scale: 1) == 186)
        first.setPaneWidth(320)
        #expect(model().storedPaneWidth == nil, "only the end of a drag is stored")
        first.savePaneWidth()
        #expect(model().paneWidth(standard: 186, scale: 1) == 320 && model().paneWidth(standard: 150, scale: 1) == 320)
        first.setPaneWidth(nil)
        first.savePaneWidth()
        #expect(model().paneWidth(standard: 150, scale: 1) == 150)
    }

    /// README names this test.
    @Test(arguments: ScheduleViewMode.allCases, [false, true])
    func returnJoinsTheSelectedEventWithTitlesHidden(mode: ScheduleViewMode, hidden: Bool) async throws {
        var opened: [URL] = []
        let service = FakeService([meeting("first", date(21, 10)), meeting("second", date(21, 10)), meeting("next", date(22, 10))])
        let (panel, controller) = try await panelOnSecondEvent(mode, hidden: hidden, service) { opened.append($0); return true }
        #expect(opened.isEmpty)
        try pressReturn(panel)
        #expect(opened == [url("second")])
        #expect(!controller.isOpen && controller.model.browser.eventsHidden == hidden)
    }

    @Test(arguments: ScheduleViewMode.allCases, [false, true])
    func aFailedReturnSaysWhyWithoutNamingTheEvent(mode: ScheduleViewMode, hidden: Bool) async throws {
        for (linked, expected) in [(true, "error: Could not open the meeting."), (false, "warning: No meeting link found in this event.")] {
            var opened: [URL] = []
            let service = FakeService([meeting("first", date(21, 10)), meeting("second", date(21, 10), linked: linked)])
            let (panel, controller) = try await panelOnSecondEvent(mode, hidden: hidden, service) { opened.append($0); return false }
            var toasts: [String] = []
            controller.onToast = { message, kind in toasts.append("\(kind): \(message)") }
            try pressReturn(panel)
            #expect(opened == (linked ? [url("second")] : []))
            #expect(controller.isOpen && controller.model.joinTarget?.id == "second", "the panel and the selection stay")
            #expect(toasts == [expected])
        }
    }

    /// A changed calendar: the link read before is not opened, the one read after is.
    @Test(arguments: ScheduleViewMode.allCases, [false, true])
    func returnWaitsForAChangedCalendar(mode: ScheduleViewMode, hidden: Bool) async throws {
        var opened: [URL] = []
        let service = FakeService([meeting("first", date(21, 10)), meeting("second", date(21, 10))])
        let (panel, controller) = try await panelOnSecondEvent(mode, hidden: hidden, service) { opened.append($0); return true }
        let model = controller.model
        var moved = meeting("second", date(21, 10))
        moved.meeting = ScheduleMeetingLink(url: url("moved"), platform: .googleMeet)
        await service.change(to: [meeting("first", date(21, 10)), moved])
        model.calendarStoreDidChange()
        var toasts: [String] = []
        controller.onToast = { message, _ in toasts.append(message) }
        try pressReturn(panel)
        #expect(opened.isEmpty && model.isOpen)
        #expect(toasts == ["Calendar changed. Try again after it refreshes."])
        // Selecta's days are new, the view's are not yet.
        await model.refresh(at: date(21, 9))
        try pressReturn(panel)
        #expect(opened.isEmpty && model.isOpen)
        await model.loadBrowse()
        #expect(model.joinTarget?.id == "second", "the selection stays")
        try pressReturn(panel)
        #expect(opened == [url("moved")])
    }

    // MARK: An arrow past the loaded days whose read fails

    private struct ReadFailure: LocalizedError { var errorDescription: String? { "Could not read ORCHID" } }

    /// Day or Week on the one event of the loaded days, with another far away on each side.
    private func alone(_ mode: ScheduleViewMode) async -> (ScheduleModel, FakeService) {
        let service = FakeService([event("before", date(1, 10, month: 10)), event("mon", date(21, 10)), event("after", date(1, 10, month: 15))])
        let model = await open(service)
        await go(model, .switchMode(mode))
        model.browser.focus("mon")
        return (model, service)
    }

    private func isOnMonday(_ model: ScheduleModel) -> Bool {
        model.browser.focusedEventID == "mon" && model.browser.cursor.date == date(21)
    }

    @Test(arguments: [ScheduleViewMode.day, .week], [-1, 1])
    func aFailedReadPastTheLoadedDaysIsShown(mode: ScheduleViewMode, sign: Int) async {
        // The first longer read fails, or only the second, a year long.
        for failures: [(any Error)?] in [[ReadFailure()], [nil, ReadFailure()]] {
            let (model, service) = await alone(mode)
            if failures.count == 2 { await service.change(to: [event("mon", date(21, 10))]) }
            await service.failSummaries(failures)
            await go(model, .moveEventDay(sign))
            #expect(await service.summaryReads.count == failures.count, "only the longer reads fail")
            #expect(model.error == "Could not read ORCHID" && isOnMonday(model) && !model.browser.isSearching)
            // H does not take the error away.
            await go(model, .toggleHidden)
            #expect(model.error != nil)
            await go(model, .toggleHidden)
            // The next try succeeds.
            await service.change(to: [event("before", date(1, 10, month: 10)), event("mon", date(21, 10)), event("after", date(1, 10, month: 15))])
            await go(model, .moveEventDay(sign))
            #expect(model.error == nil && model.browser.focusedEventID == (sign > 0 ? "after" : "before"))
        }
    }

    @Test func aRefreshOrAMoveTakesTheFailedReadAway() async {
        for again: @MainActor (ScheduleModel) async -> Void in [
            { await $0.refresh(at: $0.now) }, { await self.go($0, .move(.day(1))) }, { await self.go($0, .today) },
            { $0.setOpen(false) }, { $0.browser.focus("mon") },
        ] {
            let (model, service) = await alone(.day)
            await service.failSummaries([ReadFailure()])
            await go(model, .moveEventDay(1))
            #expect(model.error != nil)
            await again(model)
            #expect(model.error == nil)
        }
    }

    enum Interruption: CaseIterable { case cancelled, move, otherSearch, calendarChange, close }

    /// A read that ends late, with an error or with an event, says and moves nothing.
    @Test(arguments: Interruption.allCases, [false, true])
    func aLateReadPastTheLoadedDaysChangesNothing(interruption: Interruption, fails: Bool) async {
        for sign in [-1, 1] {
            let (model, service) = await alone(.day)
            if fails { await service.failSummaries([ReadFailure()]) }
            await service.hold()
            #expect(model.apply(.moveEventDay(sign)) == .load)
            let read = Task { await model.loadBrowse() }
            await service.reached()
            switch interruption {
            case .cancelled: read.cancel()
            case .move: #expect(model.apply(.move(.day(1))) == .load)
            case .otherSearch:
                // As the controller does: the key ends the read and brings its own.
                read.cancel()
                #expect(model.apply(.moveEventDay(-sign)) == .load)
            case .calendarChange: model.calendarStoreDidChange()
            case .close: model.setOpen(false)
            }
            await service.release()
            await read.value
            #expect(model.error == nil, "\(interruption) \(sign)")
            if interruption == .move {
                #expect(model.browser.focusedEventID == nil && model.browser.cursor.date == date(22))
                continue
            }
            #expect(isOnMonday(model), "\(interruption) \(sign)")
            // What comes after works.
            if interruption == .close { model.setOpen(true) }
            if interruption == .calendarChange || interruption == .close { await model.refresh(at: date(21, 9)) }
            await model.loadBrowse()
            #expect(model.error == nil)
            if interruption == .otherSearch { #expect(model.browser.focusedEventID == (sign > 0 ? "before" : "after")) }
            if interruption == .calendarChange {
                #expect(isOnMonday(model), "the step ended with the change")
                await go(model, .moveEventDay(sign))
                #expect(model.browser.focusedEventID == (sign > 0 ? "after" : "before"))
            }
        }
    }

    @Test func aReadThatIsCancelledByTheCalendarIsNoError() async {
        let (model, service) = await alone(.day)
        await service.failSummaries([CancellationError()])
        await go(model, .moveEventDay(1))
        #expect(model.error == nil && isOnMonday(model) && !model.browser.isSearching)
    }

    // MARK: People and notes

    @Test(arguments: ScheduleViewMode.allCases) func peopleAndNotesAreReadOnlyForOpenDetails(mode: ScheduleViewMode) async throws {
        let service = FakeService([event("mon", date(21, 10)), event("late", date(21, 15))])
        let model = await open(service)
        await go(model, .switchMode(mode))
        // Closed details read nothing.
        await model.readExtras(for: event("mon", date(21, 10)))
        #expect(await service.extrasReads.isEmpty)
        await go(model, mode == .month || mode == .year ? .enterPane : .toggleDetails)
        let shown = try #require(model.joinTarget)
        await model.readExtras(for: shown)
        #expect(await service.extrasReads == ["mon"])
        #expect(model.openExtras?.eventID == "mon" && model.openExtras?.people.count == 1)
        // H drops them at once and reads nothing.
        _ = model.apply(.toggleHidden)
        #expect(model.openExtras == nil)
        await model.readExtras(for: try #require(model.joinTarget))
        #expect(await service.extrasReads == ["mon"])
        _ = model.apply(.toggleHidden)
        await model.readExtras(for: shown)
        #expect(model.openExtras != nil)
        // So does closing the details, also for a read still on its way.
        _ = model.apply(.toggleDetails)
        #expect(!model.browser.paneShown && model.openExtras == nil)
        _ = model.apply(.toggleDetails)
        await service.hold()
        let read = Task { await model.readExtras(for: shown) }
        await service.reached()
        _ = model.apply(.toggleDetails)
        await service.release()
        await read.value
        #expect(model.openExtras == nil)
    }

    // MARK: Double-click and Space

    /// As it is after an install: a double-click opens the event in Calendar, and never its meeting or the details.
    @Test(arguments: [ScheduleViewMode.schedule, .day, .week])
    func aDoubleClickOpensCalendarByDefault(mode: ScheduleViewMode) async throws {
        #expect(Config().schedule.doubleClick == .calendar)
        var opened: [URL] = []
        let service = FakeService([meeting("first", date(21, 10)), meeting("second", date(21, 10))])
        let (_, controller) = try await panelOnSecondEvent(mode, hidden: false, service) { opened.append($0); return true }
        controller.configure(Config())
        let event = try #require(controller.model.actionTarget)
        controller.perform(.doubleClickEvent)
        #expect(opened == [try #require(event.calendarURL)])
        #expect(opened.first?.host != "meet.google.com")
        #expect(!controller.model.browser.paneShown && !controller.isOpen)
    }

    /// Settings › My Schedule › Double-click on an event: the binding of its picker, through the config to the panel.
    @Test(arguments: [false, true]) func theSettingMakesADoubleClickJoin(hidden: Bool) async throws {
        _ = NSApplication.shared
        let store = ConfigStore(url: folder.url.appendingPathComponent("settings-\(hidden).json"))
        try store.write(Config())
        let app = AppModel(presentsWindows: false, store: store, hotkeys: HotkeyService(register: { _, _ in .active }),
                           scheduleService: FakeService([]))
        app.reload()
        let picker = app.binding(\.schedule.doubleClick)
        #expect(picker.wrappedValue == .calendar)
        #expect(app.schedule.model.doubleClick == .calendar)
        picker.wrappedValue = .join
        #expect(app.schedule.model.doubleClick == .join, "the panel follows the setting")
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/Ting/Settings/ScheduleSettings.swift"), encoding: .utf8)
        #expect(source.contains(#"Picker("Double-click on an event", selection: model.binding(\.schedule.doubleClick))"#))

        var opened: [URL] = []
        let service = FakeService([meeting("first", date(21, 10)), meeting("second", date(21, 10))])
        let (_, controller) = try await panelOnSecondEvent(.week, hidden: hidden, service) { opened.append($0); return true }
        controller.configure(app.config)
        controller.perform(.doubleClickEvent)
        #expect(opened == [url("second")])
        #expect(!controller.isOpen)
    }

    /// Calendar would show the title: with H a double-click opens nothing, exactly as ⌘O.
    @Test(arguments: [ScheduleViewMode.schedule, .day, .week])
    func withHiddenTitlesADoubleClickOpensNoCalendar(mode: ScheduleViewMode) async throws {
        var opened: [URL] = []
        let service = FakeService([meeting("first", date(21, 10)), meeting("second", date(21, 10))])
        let (panel, controller) = try await panelOnSecondEvent(mode, hidden: true, service) { opened.append($0); return true }
        var toasts: [String] = []
        controller.onToast = { message, _ in toasts.append(message) }
        for action in [ScheduleKeyAction.doubleClickEvent, .openEvent] {
            controller.perform(action)
            #expect(opened.isEmpty && toasts.isEmpty, "\(action)")
            #expect(controller.isOpen && controller.model.joinTarget?.id == "second", "\(action)")
            #expect(!controller.model.browser.paneShown, "\(action)")
        }
        // With titles shown again the same double-click opens it.
        try press(panel, "h")
        controller.perform(.doubleClickEvent)
        #expect(opened.count == 1)
    }

    /// `Space` keeps the details that a double-click used to open, with titles shown and hidden.
    @Test(arguments: [ScheduleViewMode.schedule, .day, .week], [false, true])
    func spaceStillOpensTheDetails(mode: ScheduleViewMode, hidden: Bool) async throws {
        var opened: [URL] = []
        let service = FakeService([meeting("first", date(21, 10)), meeting("second", date(21, 10))])
        let (panel, controller) = try await panelOnSecondEvent(mode, hidden: hidden, service) { opened.append($0); return true }
        #expect(!controller.model.browser.paneShown)
        try press(panel, VirtualKey.space, " ")
        #expect(controller.model.browser.paneShown && controller.model.joinTarget?.id == "second")
        try press(panel, VirtualKey.space, " ")
        #expect(!controller.model.browser.paneShown)
        #expect(opened.isEmpty)
    }
}
