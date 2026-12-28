import Foundation
import Testing
@testable import TingCore

@Suite struct ScheduleCalendarViewsTests {
    private func calendar(firstWeekday: Int = 2, zone: String = "UTC") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0,
                     in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func parts(_ date: Date, _ calendar: Calendar) -> [Int] {
        let c = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        return [c.year!, c.month!, c.day!, c.hour!]
    }

    @Test func cursorStartsAtStartOfDay() {
        let cal = calendar()
        let cursor = ScheduleCursor(date: day(2026, 12, 12, 15, 30, in: cal), mode: .month, calendar: cal)
        #expect(parts(cursor.date, cal) == [2026, 12, 12, 0])
        #expect(cursor.mode == .month)
    }

    @Test func cursorMovesByDayWeekMonthYearAcrossEnds() {
        let cal = calendar()
        let cursor = ScheduleCursor(date: day(2026, 12, 31, in: cal), calendar: cal)
        #expect(parts(cursor.moved(.day(1), calendar: cal).date, cal) == [2027, 1, 1, 0])
        #expect(parts(cursor.moved(.week(-1), calendar: cal).date, cal) == [2026, 12, 24, 0])
        #expect(parts(cursor.moved(.year(-1), calendar: cal).date, cal) == [2025, 12, 31, 0])
    }

    @Test func yearMovesClampToLastDay() {
        let cal = calendar()
        let leap = ScheduleCursor(date: day(2028, 2, 29, in: cal), calendar: cal)
        #expect(parts(leap.moved(.year(1), calendar: cal).date, cal) == [2029, 2, 28, 0])
    }

    @Test func dayMovesStayAtMidnightAcrossDST() {
        let cal = calendar(zone: "Europe/Warsaw")
        let cursor = ScheduleCursor(date: day(2026, 3, 28, in: cal), calendar: cal)
        #expect(parts(cursor.moved(.day(1), calendar: cal).date, cal) == [2026, 3, 29, 0])
        #expect(parts(cursor.moved(.day(2), calendar: cal).date, cal) == [2026, 3, 30, 0])
        let autumn = ScheduleCursor(date: day(2026, 10, 24, in: cal), calendar: cal)
        #expect(parts(autumn.moved(.week(1), calendar: cal).date, cal) == [2026, 10, 31, 0])
    }

    @Test func weekStartsOnCalendarFirstWeekday() {
        let monday = calendar(firstWeekday: 2)
        let mondayWeek = ScheduleDates.week(containing: day(2026, 12, 13, 9, in: monday), calendar: monday)
        #expect(mondayWeek.map { parts($0, monday)[2] } == [7, 8, 9, 10, 11, 12, 13])
        let sunday = calendar(firstWeekday: 1)
        let sundayWeek = ScheduleDates.week(containing: day(2026, 12, 13, in: sunday), calendar: sunday)
        #expect(sundayWeek.map { parts($0, sunday)[2] } == [13, 14, 15, 16, 17, 18, 19])
    }

    @Test func monthWindowScrollsByWeeksAndAlignsOnJumps() {
        let cal = calendar()
        let top = ScheduleDates.monthWindowTop(aligning: day(2026, 12, 31, in: cal), calendar: cal)
        #expect(parts(top, cal) == [2026, 11, 30, 0])
        // Inside the window (last row is Jan 4-10): nothing moves.
        #expect(ScheduleDates.monthWindowTop(top, showing: day(2027, 1, 8, in: cal), calendar: cal) == top)
        // A week past the bottom: one week down, the day in the last row.
        let down = ScheduleDates.monthWindowTop(top, showing: day(2027, 1, 14, in: cal), calendar: cal)
        #expect(parts(down, cal) == [2026, 12, 7, 0])
        // Above the top: the day's week becomes the top row.
        let up = ScheduleDates.monthWindowTop(top, showing: day(2026, 11, 26, in: cal), calendar: cal)
        #expect(parts(up, cal) == [2026, 11, 23, 0])
        #expect(ScheduleDates.monthWindow(from: top, calendar: cal).count == 42)
    }

    @Test func yearWindowScrollsByQuartersAndAlignsOnJumps() {
        let cal = calendar()
        let top = ScheduleDates.yearWindowTop(aligning: day(2026, 12, 31, in: cal), calendar: cal)
        #expect(parts(top, cal) == [2026, 1, 1, 0])
        #expect(ScheduleDates.yearWindowTop(top, showing: day(2026, 12, 31, in: cal), calendar: cal) == top)
        // Past December: one quarter down, January to March 2027 in the last row.
        let down = ScheduleDates.yearWindowTop(top, showing: day(2027, 1, 1, in: cal), calendar: cal)
        #expect(parts(down, cal) == [2026, 4, 1, 0])
        // Back above the top: that quarter becomes the top row.
        #expect(parts(ScheduleDates.yearWindowTop(down, showing: day(2026, 2, 10, in: cal), calendar: cal), cal)
                == [2026, 1, 1, 0])
        #expect(ScheduleDates.yearWindow(from: down, calendar: cal).map { parts($0, cal)[1] }
                == [4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3])
    }

    @Test func monthWindowTitleNamesAWholeMonthAlone() {
        let cal = calendar()
        // Nov 23 - Jan 3: all of December shows, beside 8 days of November.
        let window = ScheduleDates.monthWindow(from: day(2026, 11, 23, in: cal), calendar: cal)
        #expect(ScheduleDates.monthWindowTitle(window, calendar: cal).map { parts($0, cal) } == [[2026, 12, 1, 0]])
        // Dec 14 - Jan 24: no whole month, both have a week in rows 1-5.
        let both = ScheduleDates.monthWindow(from: day(2026, 12, 14, in: cal), calendar: cal)
        #expect(ScheduleDates.monthWindowTitle(both, calendar: cal).count == 2)
    }

    @Test func titleMonthsAreThoseWithAWeekInView() {
        let cal = calendar()
        // Rows 1-5 as the view counts them: Nov 30 + Dec 1-31 + Jan 1-3, only December has a week.
        let december = ScheduleDates.monthWindow(from: day(2026, 11, 30, in: cal), calendar: cal).dropLast(7).map { $0 }
        #expect(ScheduleDates.titleMonths(december, calendar: cal).map { parts($0, cal) } == [[2026, 12, 1, 0]])
        // Dec 14-31 + Jan 1-17: both.
        let both = ScheduleDates.monthWindow(from: day(2026, 12, 14, in: cal), calendar: cal).dropLast(7).map { $0 }
        #expect(ScheduleDates.titleMonths(both, calendar: cal).map { parts($0, cal) }
                == [[2026, 12, 1, 0], [2027, 1, 1, 0]])
    }

    @Test func monthGridHasSixWeeksFromFirstWeekday() {
        let cal = calendar()
        let grid = ScheduleDates.monthGrid(containing: day(2026, 12, 12, in: cal), calendar: cal)
        #expect(grid.count == 42)
        #expect(parts(grid[0], cal) == [2026, 11, 30, 0])
        #expect(parts(grid[1], cal) == [2026, 12, 1, 0])
        #expect(parts(grid[41], cal) == [2027, 1, 10, 0])
        // A month starting on the first weekday still begins the grid with its first day.
        let june = ScheduleDates.monthGrid(containing: day(2026, 6, 20, in: cal), calendar: cal)
        #expect(parts(june[0], cal) == [2026, 6, 1, 0])
    }

    private func event(_ start: Date, _ end: Date, allDay: Bool = false) -> ScheduleEvent {
        ScheduleEvent(id: UUID().uuidString, calendarID: "work", calendarTitle: "Work", title: "Event",
                      start: start, end: end, isAllDay: allDay, isBusy: true)
    }

    @Test func twoRowsOfAllDayEventsCountTheRest() {
        let cal = calendar()
        let days = ScheduleDates.week(containing: day(2026, 12, 15, in: cal), calendar: cal)
        let events = [allDay("a", 14, 16, in: cal), allDay("b", 15, 15, in: cal), allDay("c", 15, 16, in: cal), allDay("d", 15, 15, in: cal)]
        let all = ScheduleAllDayBand.layout(events, days: days, calendar: cal, maxRows: .max)
        #expect(all.rowCount == 4 && all.rows(4, from: 1) == all)
        let two = all.rows(2, from: 0)
        #expect(two.bars.map(\.id) == ["a", "c"] && two.bars.map(\.row) == [0, 1])
        #expect(two.more == [1: 2] && two.rowCount == 2)
        // Down to a selected one.
        let last = all.rows(2, from: 2)
        #expect(last.bars.map(\.id) == ["b", "d"] && last.bars.map(\.row) == [0, 1])
        #expect(last.more == [0: 1, 1: 2, 2: 2])
    }

    private func allDay(_ id: String, _ from: Int, _ to: Int, in cal: Calendar) -> ScheduleEvent {
        // Dec 14 2026 is a Monday; EventKit ends an all-day event at midnight after its last day.
        ScheduleEvent(id: id, calendarID: "c", calendarTitle: "C", title: id,
                      start: day(2026, 12, from, in: cal), end: day(2026, 12, to + 1, in: cal), isAllDay: true)
    }

    @Test func allDayBandSpansDaysAndStacksRows() {
        let cal = calendar()
        let days = ScheduleDates.week(containing: day(2026, 12, 15, in: cal), calendar: cal)
        let timed = ScheduleEvent(id: "t", calendarID: "c", calendarTitle: "C", title: "t",
                                  start: day(2026, 12, 15, 9, in: cal), end: day(2026, 12, 15, 10, in: cal))
        let layout = ScheduleAllDayBand.layout(
            [allDay("pay", 14, 14, in: cal), allDay("offsite", 16, 17, in: cal), allDay("ooo", 18, 18, in: cal),
             allDay("bday", 18, 18, in: cal), allDay("before", 10, 14, in: cal), timed], days: days, calendar: cal)
        #expect(layout.rowCount == 2)
        #expect(layout.more.isEmpty)
        #expect(Set(layout.bars.map { "\($0.id) \($0.row) \($0.first)-\($0.last)" }) ==
                ["before 0 0-0", "pay 1 0-0", "offsite 0 2-3", "bday 0 4-4", "ooo 1 4-4"])
    }

    @Test func allDayBandFoldsExtraRowsIntoCounts() {
        let cal = calendar()
        let days = ScheduleDates.week(containing: day(2026, 12, 15, in: cal), calendar: cal)
        let layout = ScheduleAllDayBand.layout(
            [allDay("a", 14, 20, in: cal), allDay("b", 15, 15, in: cal), allDay("c", 15, 16, in: cal),
             allDay("d", 25, 26, in: cal)], days: days, calendar: cal)
        #expect(layout.rowCount == 2)
        #expect(layout.bars.map(\.id) == ["a"])
        #expect(layout.more == [1: 2, 2: 1])
        #expect(ScheduleAllDayBand.layout([], days: days, calendar: cal).rowCount == 0)
    }

    @Test func onlyAllDayEventsOverSeveralDaysAreMultiDay() {
        let cal = calendar()
        let overnight = ScheduleEvent(id: "t", calendarID: "c", calendarTitle: "C", title: "t",
                                      start: day(2026, 12, 15, 22, in: cal), end: day(2026, 12, 16, 9, in: cal))
        #expect(ScheduleAllDayBand.isMultiDay(allDay("trip", 16, 17, in: cal), calendar: cal))
        #expect(!ScheduleAllDayBand.isMultiDay(allDay("rent", 16, 16, in: cal), calendar: cal))
        #expect(!ScheduleAllDayBand.isMultiDay(overnight, calendar: cal))
    }
}

@Suite struct ScheduleSummariesTests {
    private var cal: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func event(_ id: String, _ start: Date, _ end: Date, color: String = "aaaaaa", allDay: Bool = false,
                       declined: Bool = false) -> ScheduleEvent {
        ScheduleEvent(id: id, calendarID: "work", calendarTitle: "Work", calendarColorHex: color, title: id,
                      start: start, end: end, isAllDay: allDay, isDeclined: declined)
    }

    @Test func emptyDayHasNoEvents() {
        let summaries = ScheduleSummaries.make(events: [], days: [date(12)], calendar: cal)
        #expect(summaries == [ScheduleDaySummary(date: date(12), count: 0, colorHexes: [])])
    }

    @Test func colorsFollowPlannerOrderAndStopAtFive() {
        let events = (0..<7).map { event("e\($0)", date(15, 16 - $0), date(15, 17 - $0), color: "c\($0)") }
            + [event("allday", date(15), date(16), color: "ad", allDay: true)]
        let summary = ScheduleSummaries.make(events: events, days: [date(15)], calendar: cal)[0]
        #expect(summary.count == 8)
        #expect(summary.colorHexes == ["ad", "c6", "c5", "c4", "c3"])
        #expect(summary.events.map(\.calendarColorHex).prefix(2) == ["ad", "c6"])
        #expect(summary.events.count == 8)
    }

    @Test func eventAcrossMidnightCountsOnBothDays() {
        let overnight = event("late", date(15, 22), date(16, 2))
        let summaries = ScheduleSummaries.make(events: [overnight], days: [date(14), date(15), date(16), date(17)],
                                               calendar: cal)
        #expect(summaries.map(\.count) == [0, 1, 1, 0])
    }

    @Test func declinedAndEmptyEventsDoNotCount() {
        let events = [event("no", date(15, 9), date(15, 10), declined: true), event("zero", date(15, 11), date(15, 11)),
                      event("yes", date(15, 12), date(15, 13))]
        #expect(ScheduleSummaries.make(events: events, days: [date(15)], calendar: cal)[0].count == 1)
    }

    @Test func cacheEvictsLeastRecentlyUsed() {
        var cache = ScheduleMonthCache<Int>(capacity: 3)
        for month in 1...3 { cache.store(month, for: date(month)) }
        #expect(cache.value(for: date(1)) == 1)
        cache.store(4, for: date(4))
        #expect(cache.months == [date(3), date(1), date(4)])
        #expect(!cache.contains(date(2)))
        cache.store(30, for: date(3))
        #expect(cache.months == [date(1), date(4), date(3)])
        #expect(cache.value(for: date(3)) == 30)
    }

    @Test func cacheInvalidateDropsEverything() {
        var cache = ScheduleMonthCache<Int>()
        cache.store(1, for: date(1))
        cache.invalidate()
        #expect(cache.value(for: date(1)) == nil)
        #expect(cache.months.isEmpty)
    }
}

@Suite struct ScheduleLanesTests {
    private func event(_ id: String, _ start: Int, _ end: Int) -> ScheduleEvent {
        let base = Date(timeIntervalSince1970: 0)
        return ScheduleEvent(id: id, calendarID: "w", calendarTitle: "Work", title: id,
                             start: base.addingTimeInterval(Double(start * 60)), end: base.addingTimeInterval(Double(end * 60)))
    }

    @Test func separateEventsTakeTheFullWidth() {
        let lanes = ScheduleLanes.assign([event("a", 0, 30), event("b", 30, 60)])
        #expect(lanes["a"] == .init(lane: 0, laneCount: 1))
        #expect(lanes["b"] == .init(lane: 0, laneCount: 1))
    }

    @Test func overlapsSplitAndReuseFreedLanes() {
        // a 0-60, b 10-30, c 40-90 (reuses b's lane), d 100-110 alone.
        let lanes = ScheduleLanes.assign([event("c", 40, 90), event("a", 0, 60), event("b", 10, 30), event("d", 100, 110)])
        #expect(lanes["a"] == .init(lane: 0, laneCount: 2))
        #expect(lanes["b"] == .init(lane: 1, laneCount: 2))
        #expect(lanes["c"] == .init(lane: 1, laneCount: 2))
        #expect(lanes["d"] == .init(lane: 0, laneCount: 1))
    }

    @Test func threeAtOnceMakeThreeLanes() {
        let lanes = ScheduleLanes.assign([event("a", 0, 60), event("b", 0, 30), event("c", 15, 45)])
        #expect(Set(lanes.values.map(\.laneCount)) == [3])
        #expect(Set(lanes.values.map(\.lane)) == [0, 1, 2])
    }


    @Test func eventsAtTheSameTimeKeepTheirLanesInAnyOrder() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let pair = ["z", "a"].map { ScheduleEvent(id: $0, calendarID: "c", calendarTitle: "C", title: $0, start: start, end: start.addingTimeInterval(3_600)) }
        #expect(ScheduleLanes.assign(pair) == ScheduleLanes.assign(pair.reversed()))
        #expect(ScheduleLanes.assign(pair)["a"]?.lane == 0)
    }
}

@Suite struct ScheduleHiddenEventsTests {
    private let visible = 9.0...18.0

    @Test func onlyEventsWhollyOutOfViewCount() {
        let blocks = [6.0...7.0, 7.5...8.0, 8.5...9.5, 10.0...11.0, 17.5...19.0, 19.0...20.0, 7.0...22.0]
        #expect(ScheduleHiddenEvents.counts(blocks, visible: visible) == .init(above: 2, below: 1))
        #expect(ScheduleHiddenEvents.counts([], visible: visible) == .init())
        #expect(ScheduleHiddenEvents.counts([10.0...11.0], visible: visible) == .init(above: 0, below: 0))
    }

    /// One that ends where the view begins, or starts where it ends, has no part in it.
    @Test func anEventAtTheEdgeIsOutOfView() {
        #expect(ScheduleHiddenEvents.counts([8.0...9.0, 18.0...19.0], visible: visible) == .init(above: 1, below: 1))
        #expect(ScheduleHiddenEvents.counts([8.0...9.1, 17.9...19.0], visible: visible) == .init())
        #expect(ScheduleHiddenEvents.counts([8.0...9.01, 17.99...19.0], visible: visible, tolerance: 0.02) == .init(above: 1, below: 1))
    }

    /// Four hours of the view under all-day events hide what lies there.
    @Test func allDayEventsCoverTheUpperHours() throws {
        let open = try #require(ScheduleHiddenEvents.visibleHours(top: 8, height: 10, covered: 0))
        let covered = try #require(ScheduleHiddenEvents.visibleHours(top: 8, height: 10, covered: 2))
        #expect(open == 8.0...18.0)
        #expect(covered == 10.0...18.0)
        let blocks = [8.5...9.5, 9.5...10.5]
        #expect(ScheduleHiddenEvents.counts(blocks, visible: open) == .init())
        #expect(ScheduleHiddenEvents.counts(blocks, visible: covered) == .init(above: 1, below: 0))
        #expect(ScheduleHiddenEvents.visibleHours(top: 8, height: 1, covered: 1) == nil)
    }

    @Test func theNearestEventIsTheOneBesideTheEdge() {
        let blocks = [1.0...2.0, 3.0...4.0, 5.0...8.0, 6.0...7.0, 19.0...20.0, 21.0...22.0, 19.0...19.5]
        #expect(ScheduleHiddenEvents.nearest(blocks, past: .above, of: visible) == 5.0...8.0)
        #expect(ScheduleHiddenEvents.nearest(blocks, past: .below, of: visible) == 19.0...19.5)
        #expect(ScheduleHiddenEvents.nearest([10.0...11.0], past: .above, of: visible) == nil)
        #expect(ScheduleHiddenEvents.nearest([10.0...11.0, 8.0...9.5], past: .below, of: visible) == nil)
    }

    /// A five-minute event is drawn higher than its time, and that part shows.
    @Test func aShortEventCountsAsItIsDrawn() {
        let block = ScheduleHiddenEvents.block(8.8...8.9, minimum: 0.3)
        #expect(ScheduleHiddenEvents.counts([block], visible: visible) == .init())
        #expect(ScheduleHiddenEvents.block(8.0...9.0, minimum: 0.3) == 8.0...9.0)
    }

    @Test func aLabelHasOnlyTheDirectionAndTheCount() {
        #expect(ScheduleHiddenEvents.label(1, .above) == "1 event above")
        #expect(ScheduleHiddenEvents.label(3, .above) == "3 events above")
        #expect(ScheduleHiddenEvents.label(1, .below) == "1 event below")
        #expect(ScheduleHiddenEvents.label(12, .below) == "12 events below")
    }

    /// An event over midnight is hidden in the column of each of its days on its own.
    @Test func anEventOverMidnightHasABlockInEachColumn() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func hour(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour))! }
        func counts(_ day: Int) throws -> ScheduleHiddenEvents.Counts {
            let hours = try #require(ScheduleDates.clockHours(from: hour(9, 22), to: hour(10, 3), on: hour(day, 0), calendar: calendar))
            return ScheduleHiddenEvents.counts([hours], visible: visible)
        }
        #expect(try counts(9) == .init(above: 0, below: 1))
        #expect(try counts(10) == .init(above: 1, below: 0))
    }
}
