import Foundation

/// Where ← → go from an event in the Day and Week grids. `events` gives a day's shown events in planner
/// order; days outside `range` are not loaded and end the search.
public enum ScheduleEventSteps {
    public struct Target: Equatable, Sendable {
        public var day: Date
        public var eventID: String

        public init(day: Date, eventID: String) {
            self.day = day
            self.eventID = eventID
        }
    }

    /// ← →: an overlapping event drawn beside this one, else on the nearest day that has one, the event closest in
    /// time of day, or what is drawn before it on the side one comes from. Timed events lead to timed ones; an
    /// all-day event to the all-day one in the same row, or the closest, where the day has any. `rows` gives the rows a
    /// day's all-day events are drawn in.
    public static func across(_ sign: Int, from event: ScheduleEvent, on day: Date, in range: Range<Date>,
                              calendar: Calendar, rows: (Date) -> [String: Int] = { _ in [:] },
                              events: (Date) -> [ScheduleEvent]) -> Target? {
        if let beside = beside(sign, event, among: events(day)) { return Target(day: day, eventID: beside.id) }
        let row = event.isAllDay ? rows(day)[event.id] ?? 0 : 0
        return nearest(sign, from: day, in: range, calendar: calendar) { other in
            let starting = events(other).filter { $0.start >= other }
            if event.isAllDay {
                let otherRows = rows(other)
                let place = { (event: ScheduleEvent) in otherRows[event.id] ?? 0 }
                return starting.filter(\.isAllDay).min { (abs(place($0) - row), place($0)) < (abs(place($1) - row), place($1)) }
                    ?? starting.first
            }
            let hour = { (event: ScheduleEvent) in ScheduleDates.clockHour(of: event.start, on: calendar.startOfDay(for: event.start), calendar: calendar) }
            let time = hour(event)
            var target = starting.filter { !$0.isAllDay }.min { abs(hour($0) - time) < abs(hour($1) - time) }
            while let before = target.flatMap({ Self.beside(-sign, $0, among: starting) }) { target = before }
            return target
        }
    }

    /// The timed event in the closest lane to the left (-1) or right (1) that overlaps `event`: the one going on when
    /// it starts, else the first.
    public static func beside(_ sign: Int, _ event: ScheduleEvent, among events: [ScheduleEvent]) -> ScheduleEvent? {
        guard !event.isAllDay else { return nil }
        let timed = events.filter { !$0.isAllDay }
        let lanes = ScheduleLanes.assign(timed)
        guard let lane = lanes[event.id]?.lane else { return nil }
        let overlapping = timed.filter { other in
            guard let otherLane = lanes[other.id]?.lane, (otherLane - lane) * sign > 0 else { return false }
            return other.start < event.end && other.end > event.start
        }
        let distance = { (other: ScheduleEvent) in abs((lanes[other.id]?.lane ?? lane) - lane) }
        guard let closest = overlapping.map(distance).min() else { return nil }
        let inLane = overlapping.filter { distance($0) == closest }
        return inLane.first { $0.start <= event.start } ?? inLane.min { $0.start < $1.start }
    }

    private static func nearest(_ sign: Int, from day: Date, in range: Range<Date>, calendar: Calendar,
                                pick: (Date) -> ScheduleEvent?) -> Target? {
        var other = day
        while true {
            other = ScheduleDates.day(sign, after: other, calendar: calendar)
            guard range.contains(other) else { return nil }
            if let event = pick(other) { return Target(day: other, eventID: event.id) }
        }
    }
}
