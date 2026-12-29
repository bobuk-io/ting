import Foundation
import Testing
@testable import TingCore

@Suite struct SchedulePlannerTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(_ hour: Int, _ minute: Int = 0, day: Int = 1) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour, minute: minute))!
    }

    private func event(_ id: String, _ start: Date, _ end: Date, allDay: Bool = false, busy: Bool = true) -> ScheduleEvent {
        ScheduleEvent(id: id, calendarID: "work", calendarTitle: "Work", title: id,
                      start: start, end: end, isAllDay: allDay, isBusy: busy)
    }

    @Test func calendarURLOpensEventKitItemInCalendar() {
        var review = event("review", date(9), date(10))
        #expect(review.calendarURL == nil)
        review.calendarItemID = "3199FFD1-CAFE-4E1A-9E0B-DC5EF3D9C1AB"
        #expect(review.calendarURL?.absoluteString == "ical://ekevent/3199FFD1-CAFE-4E1A-9E0B-DC5EF3D9C1AB")
    }

    @Test func calendarURLOfARecurringEventNamesTheOccurrence() {
        var review = event("review", date(9), date(10))
        review.calendarOccurrence = "20260601T090000Z"
        #expect(review.calendarURL == nil)
        review.calendarItemID = "item"
        #expect(review.calendarURL?.absoluteString == "ical://ekevent/20260601T090000Z/item")
    }

    @Test func occurrenceStampIsUTCOrTheLocalDateWhenFloating() {
        let warsaw = TimeZone(identifier: "Europe/Warsaw")!
        // Midnight in Warsaw is still the day before in UTC.
        let midnight = date(22, day: 7)
        #expect(ScheduleEvent.occurrenceStamp(midnight, floating: false, local: warsaw) == "20260607T220000Z")
        #expect(ScheduleEvent.occurrenceStamp(midnight, floating: true, local: warsaw) == "20260608T000000Z")
    }

    @Test func groupsEventsAndMergesBusyTimeIntoFreeSlots() {
        let now = date(8)
        let events = [
            event("All day", date(0), date(0, day: 2), allDay: true, busy: false),
            event("Standup", date(9), date(10)),
            event("Overlap", date(9, 30), date(11)),
            event("Optional", date(11, 30), date(12), busy: false),
            event("Review", date(13), date(14)),
        ]
        let plan = SchedulePlanner.plan(events: events, now: now, calendar: calendar, dayCount: 2)
        #expect(plan.days.count == 2)
        #expect(plan.days[0].events.map(\.id) == ["All day", "Standup", "Overlap", "Optional", "Review"])
        #expect(plan.days[0].freeSlots == [
            ScheduleFreeSlot(start: date(8), end: date(9)),
            ScheduleFreeSlot(start: date(11), end: date(13)),
        ])
        #expect(plan.availability == .free(until: date(9)))
    }

    @Test func rowsFollowPlannerOrderWithFreeSlotsMergedIn() {
        let now = date(8)
        // Same start times and several all-day events: rows must match `events` order, not row IDs.
        let events = [
            event("z-holiday", date(0), date(0, day: 2), allDay: true, busy: false),
            event("a-birthday", date(0), date(0, day: 2), allDay: true, busy: false),
            event("b-long", date(10), date(12)),
            event("c-short", date(10), date(11)),
        ]
        let day = SchedulePlanner.plan(events: events, now: now, calendar: calendar, dayCount: 1).days[0]
        let order = day.rows.map { row -> String in
            switch row {
            case .event(let event): event.id
            case .free(let slot): "free \(calendar.component(.hour, from: slot.start))"
            }
        }
        #expect(order == ["a-birthday", "z-holiday", "free 8", "c-short", "b-long"])
    }

    @Test func allDayEventsNeverCountAsBusyOrFree() {
        let allDay = event("Conference", date(0), date(0, day: 2), allDay: true)
        let meeting = event("Meeting", date(10), date(11))
        let plan = SchedulePlanner.plan(events: [allDay, meeting], now: date(10, 30), calendar: calendar)
        #expect(plan.availability == .busy(meeting))
        let morning = SchedulePlanner.plan(events: [allDay, meeting], now: date(8), calendar: calendar)
        #expect(morning.availability == .free(until: date(10)))
        #expect(morning.days[0].freeSlots == [ScheduleFreeSlot(start: date(8), end: date(10))])
        #expect(SchedulePlanner.plan(events: [allDay], now: date(8), calendar: calendar).availability == .free(until: nil))
    }

    @Test func futureDaysShowOnlyGapsBetweenBusyEvents() {
        let events = [event("Morning", date(9, day: 2), date(10, day: 2)),
                      event("Afternoon", date(14, day: 2), date(15, day: 2))]
        let plan = SchedulePlanner.plan(events: events, now: date(8), calendar: calendar, dayCount: 2)
        #expect(plan.days[0].freeSlots.isEmpty)
        #expect(plan.days[1].freeSlots == [ScheduleFreeSlot(start: date(10, day: 2), end: date(14, day: 2))])
        #expect(plan.availability == .free(until: nil))
    }

    @Test func futureStartListsDaysFromStartAndKeepsAvailabilityAboutNow() {
        let now = date(8)
        let events = [event("now", date(7), date(9)), event("later", date(10, day: 3), date(11, day: 3))]
        let plan = SchedulePlanner.plan(events: events, now: now, calendar: calendar, dayCount: 2, start: date(15, day: 3))
        #expect(plan.days.map { calendar.component(.day, from: $0.date) } == [3, 4])
        #expect(plan.days[0].events.map(\.id) == ["later"])
        #expect(plan.availability == .busy(events[0]))
    }

    @Test func shortGapsAreNotFreeTime() {
        let events = [event("a", date(9), date(10)), event("b", date(10, 4), date(11)), event("c", date(11, 10), date(12))]
        func plan(_ now: Date, _ minutes: Double = 5) -> SchedulePlan {
            SchedulePlanner.plan(events: events, now: now, calendar: calendar, dayCount: 1, minimumFreeTime: minutes * 60)
        }
        #expect(plan(date(9, 30)).days[0].freeSlots == [ScheduleFreeSlot(start: date(11), end: date(11, 10))])
        #expect(plan(date(9, 30), 15).days[0].freeSlots.isEmpty)
        // Between a and b: about to start rather than free.
        #expect(plan(date(10, 1)).availability == .next(events[1]))
        #expect(plan(date(11)).availability == .free(until: date(11, 10)))
        #expect(plan(date(11), 15).availability == .next(events[2]))
    }

    @Test func pastDaysHaveNoFreeTimeAndTodayOnlyFromNow() {
        let now = date(12, day: 2)
        let events = [event("a", date(9), date(10)), event("b", date(11), date(12)),
                      event("c", date(9, day: 2), date(10, day: 2)), event("d", date(14, day: 2), date(15, day: 2))]
        let plan = SchedulePlanner.plan(events: events, now: now, calendar: calendar, dayCount: 2, start: date(0))
        #expect(plan.days[0].freeSlots.isEmpty)
        #expect(plan.days[1].freeSlots == [ScheduleFreeSlot(start: now, end: date(14, day: 2))])
    }

    @Test func nilStartMatchesTodayStart() {
        let now = date(8)
        let events = [event("a", date(9), date(10)), event("b", date(9, day: 2), date(10, day: 2))]
        #expect(SchedulePlanner.plan(events: events, now: now, calendar: calendar)
            == SchedulePlanner.plan(events: events, now: now, calendar: calendar, start: date(23)))
    }
}

/// Day, Week, Month and Year: what each shows, how Back and Forward move it, and where events land.
@Suite struct ScheduleLocalDayTests {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.firstWeekday = 2
        return calendar
    }

    private func day(_ month: Int, _ day: Int, _ calendar: Calendar) -> Date {
        calendar.startOfDay(for: calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!)
    }

    /// 29 March 2026 starts at 1:00 in Beirut, and is an hour short.
    @Test func daysAreWholeWhenTheClocksChangeAtMidnight() {
        let beirut = calendar("Asia/Beirut")
        let short = day(3, 29, beirut)
        #expect(beirut.component(.hour, from: short) == 1)
        #expect(ScheduleDates.day(1, after: day(3, 28, beirut), calendar: beirut) == short)
        #expect(ScheduleDates.day(1, after: short, calendar: beirut) == day(3, 30, beirut))
        #expect(ScheduleDates.day(-1, after: day(3, 30, beirut), calendar: beirut) == short)
        #expect(ScheduleDates.dayCount(from: short, to: day(3, 30, beirut), calendar: beirut) == 1)
        #expect(ScheduleDates.dayCount(from: day(3, 30, beirut), to: day(3, 28, beirut), calendar: beirut) == -2)
        #expect(ScheduleDates.week(containing: short, calendar: beirut) == (23...29).map { day(3, $0, beirut) })
        #expect(ScheduleDates.monthGrid(containing: short, calendar: beirut).contains(day(3, 31, beirut)))
        #expect(ScheduleLocalDate(short, calendar: beirut).start(in: beirut) == short)
    }

    @Test func aDateStaysTheSameDayInAnotherTimeZone() {
        let (kyiv, tokyo) = (calendar("Europe/Kyiv"), calendar("Asia/Tokyo"))
        #expect(ScheduleLocalDate(day(6, 10, kyiv), calendar: kyiv).start(in: tokyo) == day(6, 10, tokyo))
    }
}
