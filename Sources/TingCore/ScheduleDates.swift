import Foundation

/// The views of My Schedule. The raw value is the key that switches to the view.
public enum ScheduleViewMode: String, CaseIterable, Sendable {
    case schedule = "s"
    case day = "d"
    case week = "w"
    case month = "m"
    case year = "y"

    public var title: String {
        switch self {
        case .schedule: "Schedule"
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }

    /// The key shown beside the title.
    public var keyLabel: String { rawValue.uppercased() }
}

/// One move of the cursor date.
public enum ScheduleStep: Equatable, Sendable {
    case day(Int)
    case week(Int)
    case year(Int)
}

/// The date every view shows, shared by all views so switching keeps the place.
public struct ScheduleCursor: Equatable, Sendable {
    /// Always the start of a day.
    public private(set) var date: Date
    public var mode: ScheduleViewMode

    public init(date: Date, mode: ScheduleViewMode = .day, calendar: Calendar = .autoupdatingCurrent) {
        self.date = calendar.startOfDay(for: date)
        self.mode = mode
    }

    /// Year moves keep the day of the month where it exists, else take the month's last day.
    public func moved(_ step: ScheduleStep, calendar: Calendar = .autoupdatingCurrent) -> ScheduleCursor {
        let (component, value): (Calendar.Component, Int) = switch step {
        case .day(let n): (.day, n)
        case .week(let n): (.day, n * 7)
        case .year(let n): (.year, n)
        }
        guard let moved = calendar.date(byAdding: component, value: value, to: date) else { return self }
        return ScheduleCursor(date: moved, mode: mode, calendar: calendar)
    }
}

/// A local calendar day without a time, so that it stays the same day when the time zone changes.
/// Always Gregorian: every calendar has the same day boundaries.
public struct ScheduleLocalDate: Hashable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(_ date: Date, calendar: Calendar) {
        let parts = Self.gregorian(calendar).dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 1970
        month = parts.month ?? 1
        day = parts.day ?? 1
    }

    /// The first moment of the day, which is not midnight when the clocks change at midnight.
    public func start(in calendar: Calendar) -> Date {
        let noon = Self.gregorian(calendar).date(from: DateComponents(year: year, month: month, day: day, hour: 12))
        return calendar.startOfDay(for: noon ?? Date(timeIntervalSince1970: 0))
    }

    private static func gregorian(_ calendar: Calendar) -> Calendar {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian
    }
}

/// Date arithmetic and grids of the views. Weeks start and days begin where the given calendar says.
public enum ScheduleDates {
    public static let defaultWorkHours = 9..<18

    /// The start of the day `count` days after the day of `date`, which is not midnight when the clocks change then.
    public static func day(_ count: Int, after date: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        let moved = calendar.date(byAdding: .day, value: count, to: start) ?? start.addingTimeInterval(Double(count) * 86_400)
        return calendar.startOfDay(for: moved)
    }

    /// Whole days from one day to another. Counted at noon: a day that starts at 1:00 is an hour short.
    public static func dayCount(from start: Date, to end: Date, calendar: Calendar) -> Int {
        let noon = { (date: Date) in calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date }
        return calendar.dateComponents([.day], from: noon(start), to: noon(end)).day ?? 0
    }

    /// The seven days of the week containing `date`, from the calendar's first weekday.
    public static func week(containing date: Date, calendar: Calendar = .autoupdatingCurrent) -> [Date] {
        let day = calendar.startOfDay(for: date)
        let back = (calendar.component(.weekday, from: day) - calendar.firstWeekday + 7) % 7
        return days(from: self.day(-back, after: day, calendar: calendar), count: 7, calendar: calendar)
    }

    /// Days the Day view can show side by side.
    public static let dayCounts = 1...5

    /// The Day view's columns: `count` days from `top`.
    public static func dayWindow(from top: Date, count: Int, calendar: Calendar = .autoupdatingCurrent) -> [Date] {
        days(from: top, count: count, calendar: calendar)
    }

    /// The Day view's first column after the cursor moved `step` days to `date`: a whole window or more takes
    /// the columns along; a shorter move slides them only as far as `date` needs.
    public static func dayWindowTop(_ top: Date, showing date: Date, step: Int, count: Int,
                                    calendar: Calendar = .autoupdatingCurrent) -> Date {
        if abs(step) >= count { return day(step, after: top, calendar: calendar) }
        if date < top { return date }
        return date > day(count - 1, after: top, calendar: calendar) ? day(1 - count, after: date, calendar: calendar) : top
    }

    /// Six full weeks covering the month containing `date`, padded with days of the months around it.
    public static func monthGrid(containing date: Date, calendar: Calendar = .autoupdatingCurrent) -> [Date] {
        let first = monthStart(of: date, calendar: calendar)
        guard let start = week(containing: first, calendar: calendar).first else { return [] }
        return days(from: start, count: 42, calendar: calendar)
    }

    /// Rows in the Month view's window.
    public static let monthWindowWeeks = 6

    /// The Month view's window after a jump: its top row is the week holding the 1st of `date`'s month.
    public static func monthWindowTop(aligning date: Date, calendar: Calendar = .autoupdatingCurrent) -> Date {
        week(containing: monthStart(of: date, calendar: calendar), calendar: calendar).first ?? calendar.startOfDay(for: date)
    }

    /// The window's top after the cursor stepped by days or weeks to `date`: unchanged while `date` shows,
    /// else scrolled by whole weeks so `date` sits in the top or bottom row.
    public static func monthWindowTop(_ top: Date, showing date: Date,
                                      calendar: Calendar = .autoupdatingCurrent) -> Date {
        guard let weekStart = week(containing: date, calendar: calendar).first else { return top }
        if weekStart < top { return weekStart }
        if weekStart < day(monthWindowWeeks * 7, after: top, calendar: calendar) { return top }
        return day(-(monthWindowWeeks - 1) * 7, after: weekStart, calendar: calendar)
    }

    /// The window's days from `top`.
    public static func monthWindow(from top: Date, calendar: Calendar = .autoupdatingCurrent) -> [Date] {
        days(from: top, count: monthWindowWeeks * 7, calendar: calendar)
    }

    /// The Month window's title months: the month whose every day shows, if one does; else those with a
    /// week in the first five rows, so a window aligned to a month names that month alone.
    public static func monthWindowTitle(_ window: [Date], calendar: Calendar = .autoupdatingCurrent) -> [Date] {
        var counts: [Date: Int] = [:]
        for day in window { counts[monthStart(of: day, calendar: calendar), default: 0] += 1 }
        if let whole = counts.keys.sorted().first(where: { month in
            calendar.range(of: .day, in: .month, for: month)?.count == counts[month]
        }) {
            return [whole]
        }
        return titleMonths(Array(window.dropLast(7)), calendar: calendar)
    }

    /// The first days of the months that have at least `minDays` (a week) among `days`, in order; the month
    /// with the most days when none has that many.
    public static func titleMonths(_ days: [Date], minDays: Int = 7,
                                   calendar: Calendar = .autoupdatingCurrent) -> [Date] {
        var counts: [Date: Int] = [:]
        for day in days { counts[monthStart(of: day, calendar: calendar), default: 0] += 1 }
        let shown = counts.filter { $0.value >= minDays }.keys.sorted()
        if !shown.isEmpty { return shown }
        return counts.max { $0.value < $1.value }.map { [$0.key] } ?? []
    }

    /// The Year view's window after a jump: January to December of `date`'s year.
    public static func yearWindowTop(aligning date: Date, calendar: Calendar = .autoupdatingCurrent) -> Date {
        let year = calendar.component(.year, from: date)
        return calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? monthStart(of: date, calendar: calendar)
    }

    /// The window's top after the cursor stepped by days, weeks or months to `date`: unchanged while its
    /// month shows, else scrolled by whole quarters so its quarter is the top or bottom row.
    public static func yearWindowTop(_ top: Date, showing date: Date,
                                     calendar: Calendar = .autoupdatingCurrent) -> Date {
        let month = calendar.component(.month, from: date)
        guard let quarter = calendar.date(from: DateComponents(year: calendar.component(.year, from: date),
                                                               month: (month - 1) / 3 * 3 + 1, day: 1)),
              let end = calendar.date(byAdding: .month, value: 12, to: top) else { return top }
        if quarter < top { return quarter }
        if quarter < end { return top }
        return calendar.date(byAdding: .month, value: -9, to: quarter) ?? top
    }

    /// The first days of the twelve months from `top`.
    public static func yearWindow(from top: Date, calendar: Calendar = .autoupdatingCurrent) -> [Date] {
        (0..<12).compactMap { calendar.date(byAdding: .month, value: $0, to: top) }
    }

    public static func monthStart(of date: Date, calendar: Calendar = .autoupdatingCurrent) -> Date {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: parts) ?? calendar.startOfDay(for: date)
    }

    /// `date` as the clock shows it on `day`: 9.5 for 09:30, also on days the clocks change; 0 before the day, 24 after.
    public static func clockHour(of date: Date, on day: Date, calendar: Calendar = .autoupdatingCurrent) -> Double {
        guard date > day else { return 0 }
        guard calendar.isDate(date, inSameDayAs: day) else { return 24 }
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60 + Double(parts.second ?? 0) / 3_600
    }

    /// The part of `day` from `start` to `end` in clock hours; nil when it has none. Where the clocks go back in
    /// between, so that the end reads no later than the start, it keeps its real length.
    public static func clockHours(from start: Date, to end: Date, on day: Date,
                                  calendar: Calendar = .autoupdatingCurrent) -> ClosedRange<Double>? {
        let next = self.day(1, after: day, calendar: calendar)
        guard end > start, end > day, start < next else { return nil }
        let first = clockHour(of: start, on: day, calendar: calendar)
        let last = clockHour(of: end, on: day, calendar: calendar)
        return first...(last > first ? last : min(first + end.timeIntervalSince(start) / 3_600, 24))
    }

    /// Whole hours shown in the week grid: the work hours, widened to fit every timed event of `days`.
    public static func weekHours(events: [ScheduleEvent], days: [Date],
                                 calendar: Calendar = .autoupdatingCurrent) -> Range<Int> {
        var lower = defaultWorkHours.lowerBound
        var upper = defaultWorkHours.upperBound
        for day in days {
            let next = self.day(1, after: day, calendar: calendar)
            for event in events where !event.isAllDay && event.end > day && event.start < next && event.end > event.start {
                let start = max(event.start, day)
                let end = min(event.end, next)
                lower = min(lower, calendar.component(.hour, from: start))
                upper = max(upper, end >= next ? 24 : ceilHour(end, calendar: calendar))
            }
        }
        return lower..<upper
    }

    private static func ceilHour(_ date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        let hour = parts.hour ?? 0
        return (parts.minute ?? 0) > 0 || (parts.second ?? 0) > 0 ? hour + 1 : hour
    }

    private static func days(from start: Date, count: Int, calendar: Calendar) -> [Date] {
        (0..<count).map { day($0, after: start, calendar: calendar) }
    }
}
