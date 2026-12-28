import BobukUI
import SwiftUI
import TingCore

/// Day and Week: one column per day on a grid of 24 hours that scrolls; all-day events lie over its top, as in
/// Calendar.app. An hour has the height that the settings say and keeps its place, whatever the days hold.
struct ScheduleGridView: View {
    let browser: ScheduleBrowser
    let now: Date
    let start: ScheduleGridWatcher.Start
    let onAction: (ScheduleKeyAction) -> Void
    let onFocus: (String) -> Void
    @Environment(\.panelTextScale) private var scale
    @State private var width: CGFloat = 0
    @State private var scroller = ScheduleGridScroller()
    /// The first of the two rows of all-day events in view. It moves only for a selected event out of view: a click on one
    /// in view leaves it under the mouse for the second click.
    @State private var allDayTop = 0

    var body: some View {
        let calendar = browser.calendar
        let cursor = browser.cursor.date
        let days = browser.gridDays
        let loaded = [days.first, days.last].allSatisfy { day in day.map { browser.listedRange?.contains($0) == true } ?? false }
        // With H: one-colour blocks showing only their times, for sharing the screen.
        let shown = loaded ? browser.display(browser.detailEvents.filter { !$0.isDeclined }) {
            $0.isAllDay ? "All day" : ScheduleFormat.range($0.start, $0.end)
        } : []
        let events = shown.filter { !$0.isAllDay }
        let allDay = shown.filter(\.isAllDay)
        // Too narrow for "Mon 21": the letter goes above the number.
        let column = (width - 26 * scale) / CGFloat(max(days.count, 1)) - 3
        let stacked = width > 0 && column < 62 * scale
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 3) {
                Color.clear.frame(width: 26 * scale, height: 1)
                ForEach(days, id: \.self) { day in
                    ScheduleGridHead(day: day, isToday: calendar.isDate(day, inSameDayAs: now), isCursor: day == cursor,
                                     stacked: stacked, calendar: calendar)
                        .onTapGesture { onAction(.show(day)) }
                }
            }
            GeometryReader { geometry in
                let hourHeight = geometry.size.height / CGFloat(start.shown)
                let allRows = ScheduleAllDayBand.layout(allDay, days: days, calendar: calendar, maxRows: .max)
                let band = allRows.rows(2, from: allDayTop)
                let focusedRow = allRows.bars.first { $0.id == browser.focusedEventID }?.row
                let strip = ScheduleAllDayStrip.height(band, scale: scale)
                ZStack(alignment: .top) {
                    ScrollView(.vertical) {
                        HStack(spacing: 3) {
                            ScheduleHourLabels().frame(width: 26 * scale)
                            ForEach(days, id: \.self) { day in
                                ScheduleGridColumn(day: day, calendar: calendar,
                                                   events: events, now: now,
                                                   focusedID: day == cursor ? browser.focusedEventID : nil,
                                                   tinted: days.count > 1 && day == cursor,
                                                   onFocus: { id in
                                                       scroller.click(id)
                                                       if day != cursor { onAction(.show(day)) }
                                                       onFocus(id)
                                                   }, onDoubleClick: { onAction(.doubleClickEvent) })
                            }
                        }
                        .frame(height: 24 * hourHeight)
                        .background(ScheduleGridWatcher(scroller: scroller, start: start, hourHeight: hourHeight, covered: strip, isLoaded: loaded,
                                                        focusedID: browser.focusedEventID, focusedHours: focusedHours(events),
                                                        blocks: blocks(events, days: days, hourHeight: hourHeight)))
                    }
                    // Lets the first hours out from under the all-day events. Not set on the scroll view itself: SwiftUI puts
                    // its own insets back there.
                    .contentMargins(.top, strip, for: .scrollContent)
                    if strip > 0 {
                        ScheduleAllDayStrip(layout: band, days: days, cursor: cursor, events: allDay,
                                            focusedID: browser.focusedEventID, onAction: onAction, onFocus: onFocus)
                            .frame(height: strip)
                    }
                }
                // Not in the stack: a mark that comes or goes does not lay out the grid again.
                .overlay {
                    ScheduleEdgeMarks(marks: scroller.marks, days: days) { edge, day in
                        scroller.reveal(edge, of: day, margin: ScheduleGridScroller.markHeight * scale)
                    }
                    .padding(.top, strip)
                }
                .onChange(of: focusedRow, initial: true) {
                    allDayTop = focusedRow.map { min(max(allDayTop, $0 - 1), $0) } ?? 0
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// The hours of each day that its events take as drawn, for the marks at the edges.
    private func blocks(_ events: [ScheduleEvent], days: [Date], hourHeight: CGFloat) -> [Date: [ClosedRange<Double>]] {
        guard hourHeight > 0 else { return [:] }
        return Dictionary(uniqueKeysWithValues: days.map { day in
            (day, events.compactMap { event in
                ScheduleDates.clockHours(from: event.start, to: event.end, on: day, calendar: browser.calendar)
                    .map { ScheduleHiddenEvents.block($0, minimum: ScheduleGridColumn.minimumBlock / hourHeight) }
            })
        })
    }

    private func focusedHours(_ events: [ScheduleEvent]) -> ClosedRange<Double>? {
        events.first { $0.id == browser.focusedEventID }
            .flatMap { ScheduleDates.clockHours(from: $0.start, to: $0.end, on: browser.cursor.date, calendar: browser.calendar) }
    }
}

/// "↑ 2" and "↓ 1" at the ends of each day: how many of its events are out of view there. A click brings the nearest one in
/// view. They lie over the grid and say nothing about the events, so titles hidden with H stay hidden.
private struct ScheduleEdgeMarks: View {
    let marks: ScheduleGridMarks
    let days: [Date]
    let onReveal: (ScheduleHiddenEvents.Edge, Date) -> Void
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        HStack(spacing: 3) {
            Color.clear.frame(width: 26 * scale).allowsHitTesting(false)
            ForEach(days, id: \.self) { day in
                let counts = marks.counts[day] ?? .init()
                VStack(spacing: 0) {
                    mark(.above, counts, day)
                    Spacer(minLength: 0)
                    mark(.below, counts, day)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    @ViewBuilder private func mark(_ edge: ScheduleHiddenEvents.Edge, _ counts: ScheduleHiddenEvents.Counts, _ day: Date) -> some View {
        let count = counts[edge]
        if count > 0 {
            Button { onReveal(edge, day) } label: {
                HStack(spacing: 2) {
                    Image(systemName: edge == .above ? "arrow.up" : "arrow.down").scaledFont(size: 8, weight: .bold)
                    Text("\(count)").scaledFont(size: 10, weight: .semibold).monospacedDigit()
                }
                .foregroundStyle(Color.tingInk)
                .padding(.horizontal, 5)
                .frame(height: 14 * scale)
                .background(Capsule().fill(Color.tingPanel))
                .overlay(Capsule().strokeBorder(Color.tingStroke, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .focusable(false)
            .padding(2)
            .help(ScheduleHiddenEvents.label(count, edge))
            .accessibilityLabel(ScheduleHiddenEvents.label(count, edge))
        }
    }
}

/// The hours beside the grid. Large text in a low panel names only every second or third one, so that the grid never
/// pushes the footer out.
private struct ScheduleHourLabels: View {
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        GeometryReader { geometry in
            let row = geometry.size.height / 24
            let step = max(1, Int((ScheduleType.time * 1.3 * scale / max(row, 1)).rounded(.up)))
            ForEach(Array(stride(from: 0, to: 24, by: step)), id: \.self) { hour in
                Text("\(hour)").scaledFont(size: ScheduleType.time, design: .monospaced).foregroundStyle(Color.tingMuted)
                    .fixedSize()
                    .offset(y: CGFloat(hour) * row)
            }
        }
    }
}

/// "Mon 21", the number marked as in Month and Year: solid accent for the cursor, a tint for today.
private struct ScheduleGridHead: View {
    let day: Date
    let isToday: Bool
    let isCursor: Bool
    let stacked: Bool
    let calendar: Calendar

    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 3))
        layout {
            Text(stacked ? calendar.veryShortWeekdaySymbols[calendar.component(.weekday, from: day) - 1]
                 : ScheduleFormat.weekdayShort(day))
                .scaledFont(size: ScheduleType.weekday)
                .foregroundStyle(isToday ? Color.tingAmber : (isCursor ? Color.tingInk : Color.tingMuted))
            Text("\(calendar.component(.day, from: day))").scaledFont(size: ScheduleType.dayHeader, weight: .bold)
                .foregroundStyle(ScheduleDayMark.ink(isToday: isToday, isCursor: isCursor, muted: false))
                .padding(.horizontal, 3)
                .modifier(ScheduleDayMark(isToday: isToday, isCursor: isCursor, gridFocused: true))
        }
        .lineLimit(1)
        .fixedSize()
        .frame(minWidth: 0, maxWidth: .infinity, alignment: stacked ? .center : .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ScheduleFormat.shortDay(day))
        .accessibilityAddTraits(isCursor ? .isSelected : [])
    }
}

/// All-day events as bars across their days, in two rows at most; "+2 more" under a day lists them all in the right pane.
private struct ScheduleAllDayStrip: View {
    let layout: ScheduleAllDayBand.Layout
    let days: [Date]
    let cursor: Date
    let events: [ScheduleEvent]
    let focusedID: String?
    let onAction: (ScheduleKeyAction) -> Void
    let onFocus: (String) -> Void
    @Environment(\.panelTextScale) private var scale

    private static let rowHeight: CGFloat = 19
    private static let moreHeight: CGFloat = 13
    /// Under the last row, with the line that parts it from the hours.
    private static let bottom: CGFloat = 5

    static func height(_ layout: ScheduleAllDayBand.Layout, scale: CGFloat) -> CGFloat {
        guard layout.rowCount > 0 else { return 0 }
        return (CGFloat(layout.rowCount) * rowHeight + (layout.more.isEmpty ? 0 : moreHeight)) * scale + bottom
    }

    var body: some View {
        bars(layout, rowHeight: Self.rowHeight * scale)
            .background(Color.tingPanel)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.tingStroke).frame(height: 1) }
            // The events under it get no clicks.
            .contentShape(Rectangle())
            .onTapGesture {}
    }

    /// Columns line up with the hour grid's: the hour labels' width, then 3-point gaps.
    private func bars(_ layout: ScheduleAllDayBand.Layout, rowHeight: CGFloat) -> some View {
        GeometryReader { geometry in
            let label = 26 * scale
            let column = (geometry.size.width - label - 3 * CGFloat(days.count)) / CGFloat(days.count)
            ForEach(layout.bars, id: \.id) { bar in
                if let event = events.first(where: { $0.id == bar.id }) {
                    let span = CGFloat(bar.last - bar.first + 1)
                    ScheduleAllDayBar(event: event, focused: event.id == focusedID)
                        .frame(width: max(span * column + (span - 1) * 3, 0), height: rowHeight - 2)
                        .offset(x: label + 3 + CGFloat(bar.first) * (column + 3), y: CGFloat(bar.row) * rowHeight)
                        .onTapGesture { focus(event.id, first: bar.first, last: bar.last) }
                        .simultaneousGesture(TapGesture(count: 2).onEnded { onAction(.doubleClickEvent) })
                }
            }
            ForEach(layout.more.keys.sorted(), id: \.self) { index in
                ScheduleMoreLabel(count: layout.more[index] ?? 0)
                    .padding(.leading, 6)
                    .frame(width: max(column, 0), height: Self.moreHeight * scale, alignment: .leading)
                    .contentShape(Rectangle())
                    .offset(x: label + 3 + CGFloat(index) * (column + 3), y: CGFloat(layout.rowCount) * rowHeight)
                    .onTapGesture {
                        onAction(.show(days[index]))
                        onAction(.showDetails)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(layout.more[index] ?? 0) more all-day, \(ScheduleFormat.shortDay(days[index]))")
                    .accessibilityHint("Lists the events of the day.")
                    .accessibilityAddTraits(.isButton)
            }
        }
    }

    /// A click focuses the event; off the cursor day it first moves the cursor to the event's first day.
    private func focus(_ id: String, first: Int, last: Int) {
        let cursorIndex = days.firstIndex(of: cursor)
        if cursorIndex.map({ !(first...last).contains($0) }) ?? true { onAction(.show(days[first])) }
        onFocus(id)
    }
}

/// The events of a day that have no room, also in Month.
struct ScheduleMoreLabel: View {
    let count: Int

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text("+\(count) more")
            Text("+\(count)")
        }
        .scaledFont(size: 10).foregroundStyle(Color.tingMuted).lineLimit(1)
    }
}

private struct ScheduleAllDayBar: View {
    let event: ScheduleEvent
    let focused: Bool

    var body: some View {
        Text(event.title).scaledFont(size: ScheduleType.allDay).lineLimit(1)
            .foregroundStyle(event.isDimmed ? Color.tingMuted : Color.tingInk)
            .padding(.leading, 6)
            .padding(.trailing, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .modifier(ScheduleEventBlock(event: event, focused: focused, shape: ScheduleEventBlock.rounded))
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([event.title, "all day", event.rsvp?.title].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(focused ? .isSelected : [])
    }
}

private struct ScheduleGridColumn: View {
    /// A short event is drawn this high.
    static let minimumBlock: CGFloat = 12

    let day: Date
    let calendar: Calendar
    let events: [ScheduleEvent]
    let now: Date
    let focusedID: String?
    /// The cursor day among several.
    let tinted: Bool
    let onFocus: (String) -> Void
    let onDoubleClick: () -> Void
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let shown = events.filter { span(of: $0) != nil }
            let lanes = ScheduleLanes.assign(shown)
            ZStack(alignment: .topLeading) {
                ForEach(1..<24, id: \.self) { index in
                    Rectangle().fill(Color.tingMuted.opacity(0.18)).frame(height: 0.5)
                        .offset(y: CGFloat(index) / 24 * height)
                }
                ForEach(shown) { event in
                    if let span = span(of: event) {
                        let placement = lanes[event.id] ?? .init(lane: 0, laneCount: 1)
                        let laneWidth = (geometry.size.width - 4) / CGFloat(placement.laneCount)
                        let focused = event.id == focusedID
                        let blockHeight = max(Self.minimumBlock, (span.upperBound - span.lowerBound) * height)
                        ScheduleGridLabel(event: event, day: day, wide: laneWidth >= 150 * scale, height: blockHeight - 4)
                        .padding(.leading, 7)
                        .padding(.trailing, 4)
                        .padding(.vertical, 2)
                        .frame(width: max(laneWidth - 1, 4), height: blockHeight,
                               alignment: .topLeading)
                        .modifier(ScheduleEventBlock(event: event, focused: focused, shape: ScheduleEventBlock.rounded))
                        .offset(x: 2 + CGFloat(placement.lane) * laneWidth, y: span.lowerBound * height)
                        .onTapGesture { onFocus(event.id) }
                        .simultaneousGesture(TapGesture(count: 2).onEnded(onDoubleClick))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel([event.title, ScheduleFormat.blockRange(event, on: day), event.location, event.rsvp?.title]
                            .compactMap { $0 }.joined(separator: ", "))
                        .accessibilityAddTraits(focused ? .isSelected : [])
                    }
                }
                if let nowY = fraction(of: now) {
                    // As in Calendar.app: the dot sits half outside the day, with a rim that parts it from the events.
                    Rectangle().fill(Color.tingAmber).frame(height: 2)
                        .overlay(alignment: .leading) {
                            Circle().fill(Color.tingAmber).frame(width: 10, height: 10)
                                .background(Circle().fill(Color.tingPanel).padding(-1))
                                .offset(x: -5)
                        }
                        .offset(y: nowY * height - 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 5).fill(tinted ? Color.tingAmber.opacity(0.09) : Color.tingInk.opacity(0.045)))
        .frame(maxWidth: .infinity)
    }

    /// Where `date` falls in the column, from 0 at the top to 1 at the bottom; nil on another day.
    private func fraction(of date: Date) -> CGFloat? {
        guard calendar.isDate(date, inSameDayAs: day) else { return nil }
        return CGFloat(ScheduleDates.clockHour(of: date, on: day, calendar: calendar) / 24)
    }

    /// The event's top and bottom as fractions of the column, clipped to this day.
    private func span(of event: ScheduleEvent) -> ClosedRange<CGFloat>? {
        ScheduleDates.clockHours(from: event.start, to: event.end, on: day, calendar: calendar)
            .map { CGFloat($0.lowerBound / 24)...CGFloat($0.upperBound / 24) }
    }
}

/// A block's title with its time under it, then the place on the lines left. A short block has them
/// after its title if it is wide, and only the title if it is not.
private struct ScheduleGridLabel: View {
    let event: ScheduleEvent
    let day: Date
    let wide: Bool
    let height: CGFloat
    @Environment(\.panelTextScale) private var scale

    /// The title's lines are 14 points high, the smaller ones 12.
    private static let titleLine: CGFloat = 14
    private static let line: CGFloat = 12

    var body: some View {
        let height = height / scale
        // A narrow block gives the title a second line once the time has one.
        let titleLines = !wide && height >= 2 * Self.titleLine + Self.line ? 2 : 1
        let lines = Int((height - CGFloat(titleLines) * Self.titleLine) / Self.line)
        if lines >= 1 {
            VStack(alignment: .leading, spacing: 0) {
                title.lineLimit(titleLines)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    // Before the place, which would take half the line and leave no room for the clock.
                    time.layoutPriority(1)
                    if wide && lines == 1 { place(lines: 1) }
                }
                if lines > 1 { place(lines: min(lines - 1, 2)) }
            }
        } else if wide {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                title.lineLimit(1).layoutPriority(1)
                time.layoutPriority(2)
                place(lines: 1)
            }
        } else {
            title.lineLimit(1)
        }
    }

    private var title: some View { Text(event.title).scaledFont(size: ScheduleType.weekEventTitle, weight: wide ? .medium : nil) }

    /// With H the title is the time already.
    @ViewBuilder private var time: some View {
        let range = ScheduleFormat.blockRange(event, on: day)
        if !event.calendarTitle.isEmpty {
            ViewThatFits(in: .horizontal) {
                ScheduleClockTime(text: range)
                ScheduleClockTime(text: range, showsClock: false)
                ScheduleClockTime(text: ScheduleFormat.dayTime(event, on: day))
                ScheduleClockTime(text: ScheduleFormat.dayTime(event, on: day), showsClock: false)
            }
        }
    }

    @ViewBuilder private func place(lines: Int) -> some View {
        if let location = event.location {
            Text(location).scaledFont(size: 10).foregroundStyle(Color.tingMuted).lineLimit(lines)
        }
    }
}

/// A time under an event's title, after a small clock.
struct ScheduleClockTime: View {
    let text: String
    var showsClock = true
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 1.5 * scale) {
            if showsClock { Image(systemName: "clock").scaledFont(size: 9).accessibilityHidden(true) }
            Text(text).scaledFont(size: 10).monospacedDigit().lineLimit(1)
        }
        .foregroundStyle(Color.tingMuted)
    }
}

/// An event's fill in its calendar colour with the reply on its edge, and an accent outline when focused.
struct ScheduleEventBlock: ViewModifier {
    let event: ScheduleEvent
    let focused: Bool
    let shape: UnevenRoundedRectangle
    /// Of the block, not of the selection's outline.
    var opacity: Double = 1

    static let rounded = UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: 3)

    func body(content: Content) -> some View {
        let color = ScheduleFormat.color(event.calendarColorHex)
        content
            .background(shape.fill(ScheduleFormat.fill(event)))
            .overlay(alignment: .leading) { ScheduleEdge(event: event).frame(width: 3) }
            .overlay {
                if event.rsvp == .pending { shape.stroke(color.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) }
            }
            .clipShape(shape)
            .opacity(opacity)
            .overlay { if focused { shape.stroke(Color.tingAmber, lineWidth: 2) } }
    }
}

/// An event's edge in its calendar colour: solid, or dashed while the reply is tentative or missing.
struct ScheduleEdge: View {
    let event: ScheduleEvent

    var body: some View {
        let color = ScheduleFormat.color(event.calendarColorHex)
        if event.isUnsettled {
            Canvas { context, size in
                var line = Path()
                line.move(to: CGPoint(x: size.width / 2, y: 0))
                line.addLine(to: CGPoint(x: size.width / 2, y: size.height))
                context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: size.width, dash: [4, 3]))
            }
        } else {
            Rectangle().fill(color)
        }
    }
}

extension ScheduleEvent {
    /// Tentative or not answered yet.
    var isUnsettled: Bool { rsvp == .tentative || rsvp == .pending }

    /// A timed event that shows as Free. All-day events are never busy or free, so never dimmed.
    var isDimmed: Bool { !isBusy && !isAllDay }

    /// Declined, except with H, whose copies have no calendar title and show no reply.
    var showsDeclined: Bool { isDeclined && !calendarTitle.isEmpty }

    /// The reply in words.
    var replyTitle: String? { showsDeclined ? "Declined" : rsvp?.title }
}
