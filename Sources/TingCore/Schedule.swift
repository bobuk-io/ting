import Foundation

/// Ting's read access to macOS Calendar, mapped from EventKit without exposing EventKit to TingCore.
public enum ScheduleAccess: String, Equatable, Sendable {
    case notDetermined, restricted, denied, writeOnly, fullAccess

    public var canRead: Bool { self == .fullAccess }
}

/// One EventKit calendar available for schedule filtering.
public struct ScheduleCalendarInfo: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var source: String
    /// Six-digit sRGB hex, without `#`.
    public var colorHex: String

    public init(id: String, title: String, source: String = "", colorHex: String = "888888") {
        self.id = id
        self.title = title
        self.source = source
        self.colorHex = colorHex
    }
}

/// The current user's answer to an invitation. A missing, unknown or other status shows nothing.
public enum ScheduleRSVP: CaseIterable, Equatable, Sendable {
    case accepted, tentative, pending, declined

    public var title: String {
        switch self {
        case .accepted: "Accepted"
        case .tentative: "Tentative"
        case .pending: "Not answered"
        case .declined: "Declined"
        }
    }
}

/// A privacy-minimized value copy of an EventKit event, without people and notes (`ScheduleEventExtras`);
/// only recognized meeting links and an explicit web URL may be retained in memory.
public struct ScheduleEvent: Identifiable, Equatable, Sendable {
    public var id: String
    public var calendarID: String
    public var calendarTitle: String
    public var calendarColorHex: String
    public var title: String
    public var location: String?
    public var meeting: ScheduleMeetingLink?
    private let fallbackWebLink: URL?
    /// Prefer a recognized meeting. Otherwise use only the event's explicit HTTP(S) URL.
    public var selectaJoinURL: URL? { meeting?.url ?? fallbackWebLink }
    public var rsvp: ScheduleRSVP?
    public var isDeclined: Bool
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// The place among events of the same time, before the title: for copies without their titles.
    public var rank = 0
    /// False for events whose EventKit availability is `free`.
    public var isBusy: Bool
    /// EventKit `calendarItemIdentifier`, shared by every occurrence of a recurring event.
    public var calendarItemID: String?
    /// The date of one occurrence of a recurring event as Calendar.app's links write it, see `occurrenceStamp`.
    public var calendarOccurrence: String?

    public init(id: String, calendarID: String, calendarTitle: String, calendarColorHex: String = "888888",
                title: String, location: String? = nil, meeting: ScheduleMeetingLink? = nil,
                start: Date, end: Date, isAllDay: Bool = false, isBusy: Bool = true, rsvp: ScheduleRSVP? = nil,
                calendarItemID: String? = nil, calendarOccurrence: String? = nil, eventURL: URL? = nil, isDeclined: Bool = false) {
        self.id = id
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
        self.calendarColorHex = calendarColorHex
        self.title = title
        self.location = location
        self.meeting = meeting
        self.fallbackWebLink = eventURL.flatMap { url in
            meeting == nil && ScheduleMeetingDetector.isWebURL(url) ? url : nil
        }
        self.rsvp = rsvp
        self.isDeclined = isDeclined
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.isBusy = isBusy
        self.calendarItemID = calendarItemID
        self.calendarOccurrence = calendarOccurrence
    }

    /// Calendar.app's link to this event; nil without an EventKit identifier.
    /// Every occurrence of a recurring event shares the identifier, so without the date it opens the first one.
    public var calendarURL: URL? {
        // Not `ical://occurrence/`, which macOS writes itself: Calendar finds that one only among the events on screen.
        calendarItemID.flatMap { id in URL(string: "ical://ekevent/\(calendarOccurrence.map { "\($0)/" } ?? "")\(id)") }
    }

    /// `20260708T070000Z`, as EventKit writes it: in UTC, but the local date and time, also with a Z, for an event
    /// without a time zone, as all-day events are.
    public static func occurrenceStamp(_ date: Date, floating: Bool, local: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = floating ? local : .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d%02d%02dT%02d%02d%02dZ", parts.year!, parts.month!, parts.day!,
                      parts.hour!, parts.minute!, parts.second!)
    }
}

/// An event's people and notes: read for one event while its details show, never stored.
public struct ScheduleEventExtras: Equatable, Sendable {
    public struct Person: Equatable, Sendable {
        /// In the order the totals show them.
        public enum Reply: String, CaseIterable, Sendable {
            case accepted, tentative, declined, delegated
            case noAnswer = "no answer"
        }

        public var name: String
        public var reply: Reply
        public var isOrganiser: Bool

        /// An organiser without a reply, as some servers leave it, counts as accepted: it is their event.
        public init(name: String, reply: Reply, isOrganiser: Bool = false) {
            self.name = name
            self.reply = isOrganiser && reply == .noAnswer ? .accepted : reply
            self.isOrganiser = isOrganiser
        }
    }

    public var people: [Person]
    public var notes: String?

    public init(people: [Person] = [], notes: String? = nil) {
        self.people = people
        self.notes = notes
    }
}

/// One read from the calendar service.
public struct ScheduleData: Equatable, Sendable {
    public var access: ScheduleAccess
    public var calendars: [ScheduleCalendarInfo]
    public var events: [ScheduleEvent]

    public init(access: ScheduleAccess, calendars: [ScheduleCalendarInfo] = [], events: [ScheduleEvent] = []) {
        self.access = access
        self.calendars = calendars
        self.events = events
    }
}

public struct ScheduleFreeSlot: Identifiable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var id: String { "\(start.timeIntervalSinceReferenceDate)-\(end.timeIntervalSinceReferenceDate)" }

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }
}

public struct ScheduleDay: Identifiable, Equatable, Sendable {
    public var date: Date
    public var events: [ScheduleEvent]
    /// Useful gaps before the next busy event. The open-ended rest of a day is represented by current availability.
    public var freeSlots: [ScheduleFreeSlot]
    public var id: Date { date }

    public init(date: Date, events: [ScheduleEvent], freeSlots: [ScheduleFreeSlot]) {
        self.date = date
        self.events = events
        self.freeSlots = freeSlots
    }

    public enum Row: Identifiable, Equatable, Sendable {
        case event(ScheduleEvent)
        case free(ScheduleFreeSlot)

        public var id: String {
            switch self {
            case .event(let event): "event-\(event.id)"
            case .free(let slot): "free-\(slot.id)"
            }
        }
    }

    /// Display order, which keyboard navigation follows: `events` in planner order with free slots merged
    /// in by start (all-day events sort first).
    public var rows: [Row] {
        var rows: [Row] = []
        var slots = freeSlots.sorted { $0.start < $1.start }[...]
        for event in events {
            let start = event.isAllDay ? Date.distantPast : event.start
            while let slot = slots.first, slot.start < start {
                rows.append(.free(slot))
                slots.removeFirst()
            }
            rows.append(.event(event))
        }
        return rows + slots.map(Row.free)
    }

    /// Identifies one shown copy of an event: an event that spans midnight shows on each of its days.
    public func rowID(for event: ScheduleEvent) -> String {
        "\(event.id)@\(Int(date.timeIntervalSinceReferenceDate))"
    }
}

public enum ScheduleAvailability: Equatable, Sendable {
    case busy(ScheduleEvent)
    /// `until == nil` means free for the rest of today.
    case free(until: Date?)
    /// Free, but for less than the shortest time that counts: this event is about to start.
    case next(ScheduleEvent)
}

public struct SchedulePlan: Equatable, Sendable {
    public var availability: ScheduleAvailability
    public var days: [ScheduleDay]

    public init(availability: ScheduleAvailability, days: [ScheduleDay]) {
        self.availability = availability
        self.days = days
    }
}

public extension ScheduleEvent {
    /// Not free then: all-day events (birthdays, trips, holidays) say nothing about an hour, and a declined one is not attended.
    var takesTime: Bool { isBusy && !isAllDay && !isDeclined }
}

/// Pure schedule grouping and free/busy calculation.
public enum SchedulePlanner {
    public static let defaultDayCount = 7
    public static let defaultMinimumFreeTime = TimeInterval(ScheduleSettings.defaultMinFreeTime * 60)

    /// `start` is the first listed day (today when nil). Availability is always about `now`, and free time is
    /// only what is still to come.
    public static func plan(events: [ScheduleEvent], now: Date = Date(), calendar: Calendar = .autoupdatingCurrent,
                            dayCount: Int = defaultDayCount, start: Date? = nil,
                            minimumFreeTime: TimeInterval = defaultMinimumFreeTime) -> SchedulePlan {
        let first = start ?? now
        return SchedulePlan(availability: availability(events: events, now: now, calendar: calendar, minimumFreeTime: minimumFreeTime),
                            days: days(events: events,
                                       dates: (0..<max(1, dayCount)).map { ScheduleDates.day($0, after: first, calendar: calendar) },
                                       now: now, calendar: calendar, minimumFreeTime: minimumFreeTime))
    }

    /// The given local days with their events and free gaps, whatever the clock says. `now` only
    /// decides the gaps: today shows what is left of them, and a past day shows none.
    public static func days(events: [ScheduleEvent], dates: [Date], now: Date, calendar: Calendar,
                            minimumFreeTime: TimeInterval = defaultMinimumFreeTime) -> [ScheduleDay] {
        guard let first = dates.first, let last = dates.last else { return [] }
        let end = ScheduleDates.day(1, after: last, calendar: calendar)
        let relevant = events.filter { $0.end > $0.start && $0.end > first && $0.start < end }.sorted(by: eventOrder)
        let today = calendar.startOfDay(for: now)
        return dates.map { day in
            let next = ScheduleDates.day(1, after: day, calendar: calendar)
            let dayEvents = relevant.filter { $0.end > day && $0.start < next }
            let slots = day < today ? [] : freeSlots(events: dayEvents, day: day, nextDay: next,
                                                     cursor: day == today ? max(now, day) : nil, minimum: minimumFreeTime)
            return ScheduleDay(date: day, events: dayEvents, freeSlots: slots)
        }
    }

    /// Whether the person is free at `now`, from the events of that day.
    public static func availability(events: [ScheduleEvent], now: Date, calendar: Calendar,
                                    minimumFreeTime: TimeInterval = defaultMinimumFreeTime) -> ScheduleAvailability {
        let tomorrow = ScheduleDates.day(1, after: now, calendar: calendar)
        let busy = events.filter { $0.takesTime && $0.end > $0.start && $0.end > now && $0.start < tomorrow }
        if let current = busy.filter({ $0.start <= now })
            .min(by: { $0.end != $1.end ? $0.end < $1.end : eventOrder($0, $1) }) {
            return .busy(current)
        }
        let next = busy.min(by: eventOrder)
        if let next, next.start.timeIntervalSince(now) < minimumFreeTime { return .next(next) }
        return .free(until: next?.start)
    }

    private struct Interval {
        var start: Date
        var end: Date
    }

    private static func freeSlots(events: [ScheduleEvent], day: Date, nextDay: Date, cursor: Date?,
                                  minimum: TimeInterval) -> [ScheduleFreeSlot] {
        let intervals = merge(events.filter(\.takesTime).map {
            Interval(start: max($0.start, day), end: min($0.end, nextDay))
        }.filter { $0.end > $0.start })
        guard !intervals.isEmpty else { return [] }
        var result: [ScheduleFreeSlot] = []
        if var point = cursor {
            for interval in intervals where interval.end > point {
                if interval.start.timeIntervalSince(point) >= minimum {
                    result.append(ScheduleFreeSlot(start: point, end: interval.start))
                }
                point = max(point, interval.end)
            }
            return result
        }
        for pair in zip(intervals, intervals.dropFirst()) where pair.1.start.timeIntervalSince(pair.0.end) >= minimum {
            result.append(ScheduleFreeSlot(start: pair.0.end, end: pair.1.start))
        }
        return result
    }

    private static func merge(_ intervals: [Interval]) -> [Interval] {
        let sorted = intervals.sorted { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }
        var result: [Interval] = []
        for interval in sorted {
            guard var last = result.last else {
                result.append(interval)
                continue
            }
            if interval.start <= last.end {
                last.end = max(last.end, interval.end)
                result[result.count - 1] = last
            } else {
                result.append(interval)
            }
        }
        return result
    }

    public static func eventOrder(_ lhs: ScheduleEvent, _ rhs: ScheduleEvent) -> Bool {
        if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
        if lhs.start != rhs.start { return lhs.start < rhs.start }
        if lhs.end != rhs.end { return lhs.end < rhs.end }
        if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
        if lhs.title != rhs.title { return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending }
        return lhs.id < rhs.id
    }
}
