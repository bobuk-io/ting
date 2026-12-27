import BobukUI
import SwiftUI
import TingCore

/// Twelve plain months in quarters, three across and four down, scrolled a quarter at a time with the cursor.
/// A January after the first row reads "January 2027".
struct ScheduleYearView: View {
    let browser: ScheduleBrowser
    let now: Date
    let onAction: (ScheduleKeyAction) -> Void
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        let calendar = browser.calendar
        let cursor = browser.cursor.date
        let months = ScheduleDates.yearWindow(from: browser.yearTop, calendar: calendar)
        let columns = 3
        GeometryReader { geometry in
            let metrics = ScheduleMiniMonthMetrics(size: geometry.size, columns: columns, scale: scale)
            VStack(spacing: metrics.rowGap) {
                ForEach(0..<(12 / columns), id: \.self) { row in
                    HStack(alignment: .top, spacing: metrics.columnGap) {
                        ForEach(months[(row * columns)..<(row * columns + columns)], id: \.self) { month in
                            ScheduleMiniMonth(month: month, showsYear: month != months.first
                                                  && calendar.component(.month, from: month) == 1,
                                              cursorDay: month == browser.yearMonth
                                                  ? (ScheduleDates.dayCount(from: month, to: cursor, calendar: calendar)) + 1 : nil,
                                              todayDay: dayNumber(now, in: month, calendar: calendar),
                                              calendar: calendar, metrics: metrics,
                                              gridFocused: !browser.paneFocused) { day in
                                onAction(.show(day))
                            }
                            .equatable()
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
        }
    }
}

/// The small month beside the Schedule list: the month scrolled to, with the day of the selected event. A click
/// moves to a day.
struct ScheduleMonthAside: View {
    let model: ScheduleModel
    /// The selected event's day, or the one at the top of a list scrolled by hand.
    let day: Date
    let now: Date
    let calendar: Calendar
    /// Details are on, and no event is selected.
    let asksForEvent: Bool
    let onSelect: (Date) -> Void
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        let width = model.paneWidth(standard: ScheduleSidePane.contentWidth, scale: scale) * scale
        VStack(alignment: .leading, spacing: 12) {
            let month = ScheduleDates.monthStart(of: day, calendar: calendar)
            ScheduleMiniMonth(month: month, showsYear: false,
                              cursorDay: calendar.component(.day, from: day),
                              // Also among the neighbours' days: Year has today once, in its own month.
                              todayDay: ScheduleDates.dayCount(from: month, to: now, calendar: calendar) + 1, calendar: calendar,
                              metrics: ScheduleMiniMonthMetrics(daySize: 11 * scale, rowHeight: 20 * scale, cellWidth: width / 7),
                              gridFocused: true, onSelect: onSelect)
            if asksForEvent { ScheduleSidePane.hint }
        }
        .modifier(ScheduleSidePaneFrame(model: model))
    }
}

/// `date`'s day of the month when it falls in `month`.
private func dayNumber(_ date: Date, in month: Date, calendar: Calendar) -> Int? {
    calendar.isDate(date, equalTo: month, toGranularity: .month) ? calendar.component(.day, from: date) : nil
}

/// Year's type follows the space a small month gets, from 8.5 points up to 15 (times the text scale),
/// so Year fills the same panel as the other views at any size. The month beside Schedule has a fixed size.
struct ScheduleMiniMonthMetrics: Equatable {
    let daySize: CGFloat
    let titleSize: CGFloat
    let rowHeight: CGFloat
    /// A day's width: a seventh of a month.
    let cellWidth: CGFloat
    /// The month name's indent: to the left edge of a two-digit number centered in the first column.
    var titleInset: CGFloat { max((cellWidth - 2 * 0.6 * daySize) / 2, 0) }

    /// Between the quarters and between the months of a quarter: one day's step within a month, which with
    /// the cells' own padding reads as about twice the space between two days, so months group (proximity).
    let rowGap: CGFloat
    let columnGap: CGFloat

    init(daySize: CGFloat, rowHeight: CGFloat, cellWidth: CGFloat) {
        self.daySize = daySize
        titleSize = daySize * 1.25
        self.rowHeight = rowHeight
        self.cellWidth = cellWidth
        rowGap = 0
        columnGap = 0
    }

    init(size: CGSize, columns: Int, scale: CGFloat) {
        let rows = CGFloat(12 / columns)
        let cols = CGFloat(columns)
        // Seven days per month, one day's width between months.
        let cellWidth = size.width / (7 * cols + (cols - 1))
        // Per month: title and its 3-point gap, then the weekday letters and six week rows 1 point apart; between months one row
        // step (rowHeight + 1). Solved for rowHeight. The title is 1.25 times the days, which depend on
        // rowHeight: a second pass settles both.
        func rowFor(title: CGFloat) -> CGFloat {
            max((size.height - rows * (title * 1.3 + 9) - (rows - 1)) / (7 * rows + (rows - 1)), 1)
        }
        // As large as a row and a column allow, up to 15 points; 8.5 at least, unless a small panel leaves
        // less: then the rows and two digits side by side still fit.
        func dayFor(row: CGFloat) -> CGFloat {
            min(max(min(row * 0.78, cellWidth * 0.55), 8.5 * scale), 15 * scale, row * 0.85, cellWidth * 0.66)
        }
        let firstTitle = dayFor(row: rowFor(title: 13 * scale)) * 1.25
        let rowHeight = rowFor(title: firstTitle)
        daySize = dayFor(row: rowHeight)
        titleSize = daySize * 1.25
        rowGap = rowHeight + 1
        columnGap = cellWidth
        self.rowHeight = rowHeight
        self.cellWidth = cellWidth
    }
}

/// One small month. Redrawn only when its own inputs change (the cursor or today entering or leaving it),
/// with day numbers from arithmetic and one click handler for the whole grid: Year draws 504 days.
private struct ScheduleMiniMonth: View, Equatable {
    let month: Date
    let showsYear: Bool
    /// Counted from the 1st: 0 and less, or past the month's end, for the neighbours' faded days.
    let cursorDay: Int?
    let todayDay: Int?
    let calendar: Calendar
    let metrics: ScheduleMiniMonthMetrics
    let gridFocused: Bool
    let onSelect: (Date) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.month == rhs.month && lhs.showsYear == rhs.showsYear && lhs.cursorDay == rhs.cursorDay
            && lhs.todayDay == rhs.todayDay && lhs.metrics == rhs.metrics && lhs.gridFocused == rhs.gridFocused
            && lhs.calendar == rhs.calendar
    }

    var body: some View {
        // Cells before the 1st, the month's length and the previous month's.
        let lead = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        let length = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let previous = calendar.date(byAdding: .month, value: -1, to: month)
            .flatMap { calendar.range(of: .day, in: .month, for: $0)?.count } ?? 30
        VStack(alignment: .leading, spacing: 1) {
            Text(showsYear ? ScheduleFormat.monthTitle(month) : ScheduleFormat.monthName(month)).font(.system(size: metrics.titleSize, weight: .semibold))
                .foregroundStyle(cursorDay != nil ? Color.tingAmber : Color.tingInk)
                .padding(.leading, metrics.titleInset)
                .padding(.bottom, 2)
            HStack(spacing: 1) {
                ForEach(0..<7, id: \.self) { column in
                    Text(calendar.veryShortWeekdaySymbols[(calendar.firstWeekday - 1 + column) % 7])
                        .font(.system(size: metrics.daySize * 0.8, weight: .medium)).foregroundStyle(Color.tingMuted)
                        .frame(maxWidth: .infinity).frame(height: metrics.rowHeight)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                ForEach(0..<6, id: \.self) { row in
                    HStack(spacing: 1) {
                        ForEach(0..<7, id: \.self) { column in
                            let day = row * 7 + column - lead + 1
                            if (1...length).contains(day) {
                                dayLabel("\(day)", isToday: day == todayDay, isCursor: day == cursorDay)
                            } else {
                                // The neighbouring months' days that fill the six weeks, faded.
                                dayLabel("\(day < 1 ? previous + day : day - length)", isToday: day == todayDay, isCursor: day == cursorDay)
                                    .opacity(day == cursorDay || day == todayDay ? 1 : 0.3)
                            }
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                let column = min(max(Int(tap.location.x / metrics.cellWidth), 0), 6)
                let row = min(max(Int(tap.location.y / (metrics.rowHeight + 1)), 0), 5)
                let day = row * 7 + column - lead + 1
                guard (1...length).contains(day) else { return }
                onSelect(date(of: day))
            })
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ScheduleFormat.monthTitle(month))
        // One element for its days: VoiceOver reads the selected one and steps through them.
        .accessibilityValue(cursorDay.map { ScheduleFormat.shortDay(date(of: $0)) } ?? "")
        .accessibilityAdjustableAction { direction in
            let day = cursorDay.map { direction == .increment ? $0 + 1 : $0 - 1 } ?? 1
            guard (1...length).contains(day) else { return }
            onSelect(date(of: day))
        }
    }

    private func date(of day: Int) -> Date { ScheduleDates.day(day - 1, after: month, calendar: calendar) }

    private func dayLabel(_ text: String, isToday: Bool, isCursor: Bool) -> some View {
        Text(text)
            .font(.system(size: metrics.daySize, weight: .regular).monospacedDigit())
            .foregroundStyle(ScheduleDayMark.ink(isToday: isToday, isCursor: isCursor, muted: false))
            .frame(maxWidth: .infinity)
            .frame(height: metrics.rowHeight)
            .modifier(ScheduleDayMark(isToday: isToday, isCursor: isCursor, gridFocused: gridFocused))
    }
}

/// Today and the cursor day in the Month and Year grids, in the theme's accent: the cursor day is its
/// number on a solid accent fill, today or not; today without the cursor is an accent number on an accent
/// tint. The cursor fill dims while Tab gave the keys to the day pane.
struct ScheduleDayMark: ViewModifier {
    let isToday: Bool
    let isCursor: Bool
    let gridFocused: Bool

    static func ink(isToday: Bool, isCursor: Bool, muted: Bool) -> Color {
        if isCursor { return Color(nsColor: BobukColors.onAmber) }
        if isToday { return Color.tingAmber }
        return muted ? Color.tingMuted : Color.tingInk
    }

    func body(content: Content) -> some View {
        content.background(RoundedRectangle(cornerRadius: 3).fill(fill))
    }

    private var fill: Color {
        if isCursor { return Color.tingAmber.opacity(gridFocused ? 1 : 0.45) }
        return isToday ? Color.tingAmber.opacity(0.18) : .clear
    }
}
