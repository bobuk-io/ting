import EventKit
import XCTest
@testable import Ting

/// An occurrence that was changed on its own; EventKit makes these only in a saved calendar.
/// Nothing is stored in it: an `EKEvent` gets this class after it is made, as subclasses have no `init(eventStore:)`.
private final class ChangedOccurrence: EKEvent {
    nonisolated(unsafe) static var firstDate: Date?
    override var isDetached: Bool { true }
    override var occurrenceDate: Date! { Self.firstDate }
}

/// Events that are never saved, so this needs no Calendar access.
final class ScheduleOccurrenceLinkTests: XCTestCase {
    private let store = EKEventStore()

    /// 8 July 2026 at 9:00 in New York, or all day.
    private func event(weekly: Bool, allDay: Bool = false) throws -> EKEvent {
        let event = EKEvent(eventStore: store)
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        var calendar = Calendar(identifier: .gregorian)
        if !allDay { calendar.timeZone = newYork }
        // All-day events have no time zone.
        event.timeZone = allDay ? nil : newYork
        event.startDate = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 8, hour: allDay ? 0 : 9)))
        event.endDate = event.startDate.addingTimeInterval(1_800)
        event.isAllDay = allDay
        if weekly { event.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)) }
        return event
    }

    private func changed(allDay: Bool, from series: EKEvent) throws -> EKEvent {
        let event = try event(weekly: false, allDay: allDay)
        object_setClass(event, ChangedOccurrence.self)
        ChangedOccurrence.firstDate = series.startDate
        XCTAssertTrue(event.isDetached)
        XCTAssertNotEqual(event.calendarItemIdentifier, series.calendarItemIdentifier)
        return event
    }

    private func link(_ event: EKEvent, series: EKEvent? = nil, dated: Bool = true) -> String? {
        EventKitScheduleService.event(event, series: series, linksNameTheDate: dated, meetingHosts: []).calendarURL?.absoluteString
    }

    func testSeriesOfAnOccurrenceChangedOnItsOwn() {
        XCTAssertEqual(EventKitScheduleService.seriesExternalID("040000008200E0/RID=804243600"), "040000008200E0")
        XCTAssertEqual(EventKitScheduleService.seriesExternalID("040000008200E0"), "040000008200E0")
    }

    func testOnlyARecurringEventNamesItsDate() throws {
        let single = try event(weekly: false), weekly = try event(weekly: true), allDay = try event(weekly: true, allDay: true)
        XCTAssertEqual(link(single), "ical://ekevent/\(single.calendarItemIdentifier)")
        XCTAssertEqual(link(weekly), "ical://ekevent/20260708T130000Z/\(weekly.calendarItemIdentifier)")
        XCTAssertEqual(link(allDay), "ical://ekevent/20260708T000000Z/\(allDay.calendarItemIdentifier)")
    }

    func testAChangedOccurrenceOpensInItsSeriesWithTheDateAsTheSeriesHasIt() throws {
        for seriesIsAllDay in [false, true] {
            let series = try event(weekly: true, allDay: seriesIsAllDay)
            let stamp = seriesIsAllDay ? "20260708T000000Z" : "20260708T130000Z"
            for allDay in [false, true] {
                XCTAssertEqual(link(try changed(allDay: allDay, from: series), series: series),
                               "ical://ekevent/\(stamp)/\(series.calendarItemIdentifier)", "\(seriesIsAllDay) \(allDay)")
            }
        }
    }

    func testAChangedOccurrenceWithoutItsSeriesOpensByItself() throws {
        let occurrence = try changed(allDay: false, from: try event(weekly: true))
        XCTAssertEqual(link(occurrence), "ical://ekevent/\(occurrence.calendarItemIdentifier)")
    }

    func testLinksBeforeMacOS27KeepTheEventsOwnIdentifier() throws {
        let series = try event(weekly: true), occurrence = try changed(allDay: false, from: series)
        XCTAssertEqual(link(series, dated: false), "ical://ekevent/\(series.calendarItemIdentifier)")
        XCTAssertEqual(link(occurrence, series: series, dated: false), "ical://ekevent/\(occurrence.calendarItemIdentifier)")
    }
}
