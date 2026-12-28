import BobukUI
import SwiftUI
import TingCore

/// Six weeks that scroll a week at a time with the cursor, the day's events as chips (as many as fit, then
/// "+N"). A dot marks a timed event, a bar an all-day one; over several days it is one bar across them. A
/// month's first day reads "1 Jan", or "1 Jan 2027", and a line marks where it starts. Cells too narrow for
/// titles (the right pane open) show dots, and the selected event over several days as a bar under them.
struct ScheduleMonthView: View {
    let browser: ScheduleBrowser
    let now: Date
    let onAction: (ScheduleKeyAction) -> Void
    @Environment(\.panelTextScale) private var scale
    @State private var size: CGSize = .zero

    var body: some View {
        let calendar = browser.calendar
        let cursor = browser.cursor.date
        let grid = ScheduleDates.monthWindow(from: browser.monthTop, calendar: calendar)
        // Days the loaded window does not cover show no chips until theirs load.
        let loaded = browser.gridTop.map { Set(ScheduleDates.monthWindow(from: $0, calendar: calendar)) } ?? []
        // With H: one-colour chips showing only their start times, for sharing the screen.
        let events = browser.display(browser.gridEvents) { $0.isAllDay ? "All day" : ScheduleFormat.time($0.start) }
        let room = ScheduleMonthRoom(size: size, scale: scale)
        let compact = room.compact
        let dotLines = { (events: [ScheduleEvent]) -> Int in
            room.dotLines(withBar: room.fitsBar && events.contains { ScheduleAllDayBand.isMultiDay($0, calendar: calendar) })
        }
        let multiDay = events.filter {
            !$0.isDeclined && ScheduleAllDayBand.isMultiDay($0, calendar: calendar) && (!compact || (room.fitsBar && $0.id == browser.focusedEventID))
        }
        let multiDayIDs = compact ? [] : Set(multiDay.map(\.id))
        let chips = events.filter { !multiDayIDs.contains($0.id) }
        let summaries = ScheduleSummaries.make(events: chips, days: grid, calendar: calendar).map {
            loaded.contains($0.date) ? $0 : ScheduleDaySummary(date: $0.date, count: 0, colorHexes: [])
        }
        // With one month in the title the others' days are paler; a window across two has no such month.
        let titled = ScheduleDates.monthWindowTitle(grid, calendar: calendar)
        let month = titled.count == 1 ? titled.first : nil
        VStack(spacing: 3) {
            ScheduleWeekdayHeader(calendar: calendar)
            VStack(spacing: 3) {
                ForEach(0..<6, id: \.self) { row in
                    let days = Array(grid[(row * 7)..<(row * 7 + 7)])
                    let bars = ScheduleAllDayBand.layout(days.allSatisfy(loaded.contains) ? multiDay : [], days: days,
                                                         calendar: calendar, maxRows: room.maxBars)
                    HStack(spacing: 3) {
                        ForEach(Array(summaries[(row * 7)..<(row * 7 + 7)].enumerated()), id: \.element.date) { index, summary in
                            ScheduleMonthCell(summary: summary, label: ScheduleFormat.monthCellDay(summary.date, calendar: calendar),
                                              shortLabel: ScheduleFormat.monthCellDay(summary.date, calendar: calendar, full: false),
                                              isFirst: calendar.component(.day, from: summary.date) == 1,
                                              isToday: calendar.isDate(summary.date, inSameDayAs: now),
                                              isCursor: summary.date == cursor, gridFocused: !browser.paneFocused,
                                              isOutside: month.map { !calendar.isDate(summary.date, equalTo: $0, toGranularity: .month) } ?? false,
                                              isWeekend: calendar.isDateInWeekend(summary.date), compact: compact, dotLines: compact ? dotLines(summary.events) : 0, dotsInLine: room.dotsInLine, roomy: room.roomy,
                                              barRows: rows(of: bars.bars, on: index), capacity: room.capacity,
                                              bars: bars.bars.count { $0.first <= index && index <= $0.last }, hiddenBars: bars.more[index] ?? 0,
                                              onMore: {
                                                  onAction(.show(summary.date))
                                                  onAction(.showDetails)
                                              })
                                .onTapGesture { onAction(.show(summary.date)) }
                                .simultaneousGesture(TapGesture(count: 2).onEnded { onAction(.showDetails) })
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        ScheduleMonthBars(bars: bars.bars, events: multiDay, compact: compact)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .overlay {
                ScheduleMonthEdges(firsts: grid.indices.filter { calendar.component(.day, from: grid[$0]) == 1 })
                    .stroke(Color.tingAmber.opacity(0.75), lineWidth: 1.25)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Rows down to the lowest bar over a day: its other events go under it.
    private func rows(of bars: [ScheduleAllDayBand.Bar], on day: Int) -> Int {
        (bars.filter { $0.first <= day && day <= $0.last }.map(\.row).max() ?? -1) + 1
    }
}

/// What a cell of the six weeks has room for.
@MainActor
private struct ScheduleMonthRoom {
    let compact: Bool
    let roomy: Bool
    /// In narrow cells a dot for each event, on as many lines as fit. A day with a multi-day event keeps room at the
    /// bottom for the bar it gets when selected.
    let fitsBar: Bool
    let dotsInLine: Int
    /// Bars that a cell holds under its number.
    let capacity: Int
    /// As many of them as fit, up to three.
    var maxBars: Int { min(max(capacity, 1), 3) }
    private let underNumber: CGFloat
    private let chipHeight: CGFloat
    private let dotStep: CGFloat

    init(size: CGSize, scale: CGFloat) {
        let cellWidth: CGFloat = (size.width - 18) / 7
        let cellHeight: CGFloat = (size.height - 15) / 6
        let dot: CGFloat = ScheduleEventDot.size * scale
        compact = size.width > 0 && cellWidth < 52 * scale
        roomy = cellWidth >= 96 * scale
        chipHeight = ScheduleMonthCell.chipHeight * scale
        dotStep = dot + ScheduleMonthCell.dotGap
        underNumber = cellHeight - ScheduleMonthBars.top(scale: scale)
        fitsBar = underNumber >= dot + 6 + chipHeight
        dotsInLine = max(Int((cellWidth - 11 + ScheduleMonthCell.dotGap) / dotStep), 1)
        capacity = Int((cellHeight - 8 - ScheduleMonthCell.numberHeight * scale) / (chipHeight + 2))
    }

    func dotLines(withBar hasBar: Bool) -> Int {
        let bar: CGFloat = hasBar ? chipHeight + 2 : 0
        return max(Int((underNumber - 4 - bar + ScheduleMonthCell.dotGap) / dotStep), 1)
    }
}

/// The stepped line above each month's first day: `firsts` are their places in the six weeks.
private struct ScheduleMonthEdges: Shape {
    let firsts: [Int]

    func path(in rect: CGRect) -> Path {
        let column = (rect.width + 3) / 7
        let row = (rect.height + 3) / 6
        var path = Path()
        for first in firsts where first > 0 {
            let x = rect.minX + CGFloat(first % 7) * column - 1.5
            let y = rect.minY + CGFloat(first / 7) * row - 1.5
            if first % 7 > 0 {
                path.move(to: CGPoint(x: rect.minX, y: y + row))
                path.addLine(to: CGPoint(x: x, y: y + row))
                path.addLine(to: CGPoint(x: x, y: y))
            } else {
                path.move(to: CGPoint(x: rect.minX, y: y))
            }
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return path
    }
}

/// A week's multi-day bars, laid over its cells below the day numbers; in narrow cells the selected event's
/// alone, outlined, at the bottom, clear of the dots.
private struct ScheduleMonthBars: View {
    let bars: [ScheduleAllDayBand.Bar]
    let events: [ScheduleEvent]
    let compact: Bool
    @Environment(\.panelTextScale) private var scale

    /// From a cell's top to its first bar.
    static func top(scale: CGFloat) -> CGFloat { 4 + ScheduleMonthCell.numberHeight * scale + 2 }

    var body: some View {
        GeometryReader { geometry in
            let gap: CGFloat = 3
            let cell = (geometry.size.width - gap * 6) / 7
            let chipHeight = ScheduleMonthCell.chipHeight * scale
            let top = compact ? geometry.size.height - 4 - chipHeight : Self.top(scale: scale)
            ForEach(bars, id: \.id) { bar in
                if let event = events.first(where: { $0.id == bar.id }) {
                    let span = CGFloat(bar.last - bar.first + 1)
                    ScheduleMonthChip(event: event)
                        .overlay { if compact { ScheduleEventBlock.rounded.stroke(Color.tingAmber, lineWidth: 1.5) } }
                        .frame(width: span * cell + (span - 1) * gap - 8, height: chipHeight)
                        .offset(x: CGFloat(bar.first) * (cell + gap) + 4, y: top + CGFloat(bar.row) * (chipHeight + 2))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct ScheduleWeekdayHeader: View {
    let calendar: Calendar

    var body: some View {
        HStack(spacing: 3) {
            ForEach(ScheduleFormat.weekdaySymbols(calendar), id: \.self) { symbol in
                Text(symbol.uppercased()).scaledFont(size: 9.5, weight: .semibold).tracking(1)
                    .foregroundStyle(Color.tingMuted)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 6)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Year's day number and cursor ring, then the day's events as chips.
private struct ScheduleMonthCell: View {
    let summary: ScheduleDaySummary
    let label: String
    /// `label` without the year.
    let shortLabel: String
    /// A month's first day: bold, as the window scrolls across months.
    let isFirst: Bool
    let isToday: Bool
    let isCursor: Bool
    /// False while Tab gave the keys to the day pane: the cursor ring dims.
    let gridFocused: Bool
    /// A day of another month than the title's.
    let isOutside: Bool
    let isWeekend: Bool
    /// Dots instead of titles, at most `dotLines` of `dotsInLine`.
    let compact: Bool
    let dotLines: Int
    let dotsInLine: Int
    /// Wide enough for "+N more" beside the number. Not a second `ViewThatFits` in that row: it doubled Month's time.
    let roomy: Bool
    /// Rows the multi-day bars over this day take above the chips.
    let barRows: Int
    /// Rows the cell holds under its number.
    let capacity: Int
    /// Multi-day events of this day drawn as bars, not in `summary`.
    let bars: Int
    /// Multi-day events of this day left out of the bars: counted in "+N more".
    let hiddenBars: Int
    /// A click on "+N more": the day in the right pane.
    let onMore: () -> Void
    @Environment(\.panelTextScale) private var scale

    static let numberHeight: CGFloat = 18
    static let chipHeight: CGFloat = 15
    static let dotGap: CGFloat = 3

    var body: some View {
        let numberHeight = Self.numberHeight * scale
        let chipHeight = Self.chipHeight * scale
        let fit = max(capacity - barRows, 0)
        let count = compact ? summary.count : summary.count + bars + hiddenBars
        VStack(alignment: .leading, spacing: 2) {
            // A narrow cell (the pane open) drops the year, then the month.
            HStack(spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    Text(label)
                    Text(shortLabel)
                    Text(shortLabel.filter(\.isNumber))
                }
                .lineLimit(1)
                .font(.system(size: 13 * scale, weight: isFirst ? .bold : .regular).monospacedDigit())
                .foregroundStyle(ScheduleDayMark.ink(isToday: isToday, isCursor: isCursor, muted: false))
                .frame(minWidth: 22 * scale, minHeight: numberHeight)
                .padding(.horizontal, 2)
                .modifier(ScheduleDayMark(isToday: isToday, isCursor: isCursor, gridFocused: gridFocused))
                .opacity(isOutside && !isCursor && !isToday ? 0.45 : 1)
                // Bars fill the cell: the rest is counted beside the number.
                if !compact, fit <= 0, summary.events.count + hiddenBars > 0 {
                    Spacer(minLength: 2)
                    Text("+\(summary.events.count + hiddenBars)\(roomy ? " more" : "")")
                        .scaledFont(size: 10).foregroundStyle(Color.tingMuted).lineLimit(1).fixedSize().padding(.trailing, 2)
                        .frame(height: numberHeight)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onMore)
                }
            }
            if compact {
                let dots = summary.events.prefix(dotLines * dotsInLine)
                VStack(alignment: .leading, spacing: Self.dotGap) {
                    ForEach(Array(stride(from: 0, to: dots.count, by: dotsInLine)), id: \.self) { first in
                        HStack(spacing: Self.dotGap) {
                            ForEach(dots[first..<min(first + dotsInLine, dots.count)]) { ScheduleEventDot(event: $0) }
                        }
                    }
                }
                .padding(.leading, 3)
            } else {
                let events = summary.events
                let shown = events.count + hiddenBars > fit ? max(fit - 1, 0) : events.count
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(events.prefix(shown)) { event in
                        ScheduleMonthChip(event: event).frame(height: chipHeight)
                    }
                    if events.count + hiddenBars > shown, fit > 0 {
                        ScheduleMoreLabel(count: events.count + hiddenBars - shown)
                            .padding(.leading, 4)
                            .frame(maxWidth: .infinity, minHeight: chipHeight, maxHeight: chipHeight, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture(perform: onMore)
                    }
                }
                .padding(.top, CGFloat(barRows) * (chipHeight + 2))
            }
        }
        .padding(4)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.tingInk.opacity(isOutside ? 0.015 : (isWeekend ? 0.065 : 0.035))))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ScheduleFormat.shortDay(summary.date)), \(count) event\(count == 1 ? "" : "s")")
        .accessibilityAddTraits(isCursor ? .isSelected : [])
    }
}

/// One event in a Month cell: a dot and its title, or for all-day events a bar filled as in Week.
private struct ScheduleMonthChip: View {
    let event: ScheduleEvent

    var body: some View {
        if event.isAllDay {
            title.padding(.leading, 6).padding(.trailing, 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .modifier(ScheduleEventBlock(event: event, focused: false, shape: ScheduleEventBlock.rounded))
        } else {
            HStack(spacing: 4) {
                ScheduleEventDot(event: event)
                title
            }
            .padding(.leading, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private var title: some View {
        Text(event.title).scaledFont(size: 10).lineLimit(1).foregroundStyle(event.isDimmed ? Color.tingMuted : Color.tingInk)
    }
}

/// An event as a dot in its calendar colour: half filled while the reply is tentative, hollow while missing.
struct ScheduleEventDot: View {
    let event: ScheduleEvent
    @Environment(\.panelTextScale) private var scale

    static let size: CGFloat = 5.5

    var body: some View {
        let color = ScheduleFormat.color(event.calendarColorHex)
        Circle().fill(event.isUnsettled ? .clear : color)
            .overlay(alignment: .leading) {
                if event.rsvp == .tentative { Rectangle().fill(color).frame(width: Self.size / 2 * scale) }
            }
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(color, lineWidth: 1.25))
            .frame(width: Self.size * scale, height: Self.size * scale)
    }
}
