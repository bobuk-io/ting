import Foundation

/// What a month or year cell needs: how many events a day has and the colors of its first ones.
public struct ScheduleDaySummary: Equatable, Sendable {
    public static let maxColors = 5

    public var date: Date
    public var count: Int
    /// Calendar colors of the first events in planner order, at most `maxColors`.
    public var colorHexes: [String]
    /// The day's events in planner order (all-day first), for the Month view's chips.
    public var events: [ScheduleEvent]

    public init(date: Date, count: Int, colorHexes: [String], events: [ScheduleEvent] = []) {
        self.date = date
        self.count = count
        self.colorHexes = colorHexes
        self.events = events
    }
}

public enum ScheduleSummaries {
    /// One summary per day. An event counts on every day it covers; declined events do not count.
    public static func make(events: [ScheduleEvent], days: [Date],
                            calendar: Calendar = .autoupdatingCurrent) -> [ScheduleDaySummary] {
        let relevant = events.filter { !$0.isDeclined && $0.end > $0.start }.sorted(by: SchedulePlanner.eventOrder)
        return days.map { day in
            let start = calendar.startOfDay(for: day)
            let next = ScheduleDates.day(1, after: start, calendar: calendar)
            let dayEvents = relevant.filter { $0.end > start && $0.start < next }
            return ScheduleDaySummary(date: start, count: dayEvents.count,
                                      colorHexes: dayEvents.prefix(ScheduleDaySummary.maxColors).map(\.calendarColorHex),
                                      events: dayEvents)
        }
    }
}

/// Recently loaded months, least recently used first out.
public struct ScheduleMonthCache<Value: Sendable>: Sendable {
    public let capacity: Int
    private var entries: [(month: Date, value: Value)] = []

    public init(capacity: Int = 5) {
        self.capacity = max(1, capacity)
    }

    public var months: [Date] { entries.map(\.month) }

    /// Returns the value and marks the month as most recently used.
    public mutating func value(for month: Date) -> Value? {
        guard let index = entries.firstIndex(where: { $0.month == month }) else { return nil }
        let entry = entries.remove(at: index)
        entries.append(entry)
        return entry.value
    }

    public func contains(_ month: Date) -> Bool { entries.contains { $0.month == month } }

    public mutating func store(_ value: Value, for month: Date) {
        entries.removeAll { $0.month == month }
        entries.append((month, value))
        if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
    }

    public mutating func invalidate() { entries.removeAll() }
}

/// Side-by-side lanes for overlapping events in a week column.
public enum ScheduleLanes {
    public struct Placement: Equatable, Sendable {
        public var lane: Int
        public var laneCount: Int

        public init(lane: Int, laneCount: Int) {
            self.lane = lane
            self.laneCount = laneCount
        }
    }

    /// Events that overlap, directly or through others, share a group; each gets the first free lane,
    /// and every event of a group divides the width by the group's lane count.
    public static func assign(_ events: [ScheduleEvent]) -> [String: Placement] {
        // The ID last: the grid and the arrows give the same events in different orders.
        let sorted = events.sorted { ($0.start, $1.end, $0.id) < ($1.start, $0.end, $1.id) }
        var result: [String: Placement] = [:]
        var group: [(id: String, lane: Int)] = []
        var laneEnds: [Date] = []
        var groupEnd = Date.distantPast
        func close() {
            for member in group { result[member.id] = Placement(lane: member.lane, laneCount: laneEnds.count) }
            group = []
            laneEnds = []
        }
        for event in sorted {
            if event.start >= groupEnd { close() }
            let lane = laneEnds.firstIndex { $0 <= event.start } ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(event.end) } else { laneEnds[lane] = event.end }
            group.append((event.id, lane))
            groupEnd = max(event.start >= groupEnd ? event.end : groupEnd, event.end)
        }
        close()
        return result
    }
}

/// Week's all-day band: each all-day event is one bar across its days of the week.
public enum ScheduleAllDayBand {
    /// An all-day event over more than one day: a bar in Month, where a one-day event stays a chip.
    public static func isMultiDay(_ event: ScheduleEvent, calendar: Calendar) -> Bool {
        event.isAllDay && event.end > ScheduleDates.day(1, after: event.start, calendar: calendar)
    }

    /// A bar from day `first` to day `last` of the week (both included) in row `row`.
    public struct Bar: Equatable, Sendable {
        public var id: String
        public var row: Int
        public var first: Int
        public var last: Int

        public init(id: String, row: Int, first: Int, last: Int) {
            self.id = id
            self.row = row
            self.first = first
            self.last = last
        }
    }

    public struct Layout: Equatable, Sendable {
        public var bars: [Bar]
        /// Day index to the count of its events left out; shown as "+N more".
        public var more: [Int: Int]
        public var rowCount: Int

        public init(bars: [Bar], more: [Int: Int], rowCount: Int) {
            self.bars = bars
            self.more = more
            self.rowCount = rowCount
        }

        /// At most `count` rows, the first ones or those down to the one of `id`; `more` counts the rest of each day.
        public func rows(_ count: Int, showing id: String?) -> Layout {
            guard rowCount > count else { return self }
            let top = max(0, (bars.first { $0.id == id }?.row ?? 0) - count + 1)
            var shown = Layout(bars: [], more: more, rowCount: count)
            for var bar in bars {
                if (top..<top + count).contains(bar.row) {
                    bar.row -= top
                    shown.bars.append(bar)
                } else {
                    for day in bar.first...bar.last { shown.more[day, default: 0] += 1 }
                }
            }
            return shown
        }
    }

    /// `days` are the starts of the week's days. Events earlier in the week and longer ones take the upper rows.
    /// With more than `maxRows` rows needed, the last row is left for "+N more" per day instead of bars.
    public static func layout(_ events: [ScheduleEvent], days: [Date], calendar: Calendar, maxRows: Int = 2) -> Layout {
        guard let firstDay = days.first, let lastDay = days.last, maxRows > 0 else {
            return Layout(bars: [], more: [:], rowCount: 0)
        }
        let weekEnd = ScheduleDates.day(1, after: lastDay, calendar: calendar)
        let spans: [Bar] = events.compactMap { event in
            guard event.isAllDay, event.end > firstDay, event.start < weekEnd else { return nil }
            let lastMoment = max(event.start, event.end.addingTimeInterval(-1))
            let first = days.lastIndex { $0 <= event.start } ?? 0
            let last = days.lastIndex { $0 <= lastMoment } ?? 0
            return Bar(id: event.id, row: 0, first: first, last: last)
        }
        .sorted { ($0.first, $1.last, $0.id) < ($1.first, $0.last, $1.id) }
        var rowEnds: [Int] = []
        let placed = spans.map { bar -> Bar in
            var bar = bar
            bar.row = rowEnds.firstIndex { $0 < bar.first } ?? rowEnds.count
            if bar.row == rowEnds.count { rowEnds.append(bar.last) } else { rowEnds[bar.row] = bar.last }
            return bar
        }
        guard rowEnds.count > maxRows else { return Layout(bars: placed, more: [:], rowCount: rowEnds.count) }
        var more: [Int: Int] = [:]
        for bar in placed where bar.row >= maxRows - 1 {
            for day in bar.first...bar.last { more[day, default: 0] += 1 }
        }
        return Layout(bars: placed.filter { $0.row < maxRows - 1 }, more: more, rowCount: maxRows)
    }
}
