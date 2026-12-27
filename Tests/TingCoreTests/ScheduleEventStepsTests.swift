import Foundation
import Testing
@testable import TingCore

@Suite struct ScheduleEventStepsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func event(_ id: String, _ day: Int, _ hour: Int, allDayUntil end: Int? = nil) -> ScheduleEvent {
        ScheduleEvent(id: id, calendarID: "c", calendarTitle: "C", title: id, start: date(day, hour),
                      end: end.map { date($0) } ?? date(day, hour + 1), isAllDay: end != nil)
    }

    /// Tuesday 22 to Saturday 26: nothing timed on Friday 25.
    private var all: [ScheduleEvent] {
        [event("standup", 22, 10), event("review", 22, 14), event("lunch", 23, 12), event("interview", 23, 15),
         event("visit", 24, 0, allDayUntil: 27), event("one", 24, 16), event("climbing", 26, 10)]
    }

    private func on(_ day: Date) -> [ScheduleEvent] {
        SchedulePlanner.plan(events: all, now: day, calendar: calendar, dayCount: 1, start: day).days[0].events
    }

    private func across(_ sign: Int, _ id: String, _ day: Int) -> ScheduleEventSteps.Target? {
        ScheduleEventSteps.across(sign, from: all.first { $0.id == id }!, on: date(day), in: date(21)..<date(28),
                                  calendar: calendar, events: on)
    }

    @Test func horizontalStepsTakeTheClosestTimeAndSkipDaysWithoutTimedEvents() {
        #expect(across(1, "review", 22) == .init(day: date(23), eventID: "interview"))
        #expect(across(1, "standup", 22) == .init(day: date(23), eventID: "lunch"))
        #expect(across(1, "one", 24) == .init(day: date(26), eventID: "climbing"))
        #expect(across(-1, "one", 24) == .init(day: date(23), eventID: "interview"))
        #expect(across(1, "visit", 24) == .init(day: date(26), eventID: "climbing"))
        #expect(across(-1, "standup", 22) == nil)
    }

    /// Warsaw: 02:00–03:00 is skipped on 29 March 2026 and runs twice on 25 October.
    private var warsaw: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        return calendar
    }

    @Test func clockHoursFollowTheClockOnDaysItChanges() {
        func at(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
            warsaw.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
        }
        for (month, day) in [(3, 29), (10, 25), (12, 22)] {
            #expect(ScheduleDates.clockHours(from: at(month, day, 9), to: at(month, day, 10), on: at(month, day), calendar: warsaw) == 9...10)
        }
        let sunday = at(10, 25)
        #expect(ScheduleDates.clockHours(from: at(10, 24, 22), to: at(10, 26, 8), on: sunday, calendar: warsaw) == 0...24)
        #expect(ScheduleDates.clockHours(from: at(10, 24, 22), to: sunday, on: sunday, calendar: warsaw) == nil)
        // 02:30 to the second 02:15 is 45 minutes.
        let first = at(10, 25, 1).addingTimeInterval(90 * 60)
        #expect(ScheduleDates.clockHours(from: first, to: first.addingTimeInterval(45 * 60), on: sunday, calendar: warsaw) == 2.5...3.25)
    }

    @Test func horizontalStepsCompareClockTimesAcrossAClockChange() {
        func meeting(_ id: String, _ day: Int, _ hour: Int) -> ScheduleEvent {
            let start = warsaw.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
            return ScheduleEvent(id: id, calendarID: "c", calendarTitle: "C", title: id, start: start, end: start.addingTimeInterval(1_800))
        }
        let saturday = warsaw.date(from: DateComponents(year: 2026, month: 3, day: 28))!
        let events = [meeting("ten", 28, 10), meeting("nine", 29, 9), meeting("ten-sunday", 29, 10), meeting("eleven", 29, 11)]
        let target = ScheduleEventSteps.across(1, from: events[0], on: saturday, in: saturday..<saturday.addingTimeInterval(3 * 86_400), calendar: warsaw) { day in
            events.filter { warsaw.isDate($0.start, inSameDayAs: day) }
        }
        #expect(target?.eventID == "ten-sunday")
    }

    @Test func theDayWindowSlidesOnlyAsFarAsNeeded() {
        func top(_ from: Int, _ day: Int, _ step: Int, _ count: Int = 5) -> Date {
            ScheduleDates.dayWindowTop(date(from), showing: date(day), step: step, count: count, calendar: calendar)
        }
        #expect(top(22, 26, 1) == date(22))
        #expect(top(22, 27, 1) == date(23))
        #expect(top(22, 21, -1) == date(21))
        #expect(top(22, 28, 5) == date(27))
        #expect(top(22, 23, 1, 1) == date(23))
    }
}
