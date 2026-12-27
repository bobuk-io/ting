import SwiftUI
import TingCore

/// The right pane of Day, Week, Month and Year: the cursor day's events, and under them the details of the
/// focused one, so that focusing an event never takes the day away. In Day and Week, which show the events themselves,
/// only the details.
struct ScheduleSidePane: View {
    let model: ScheduleModel
    let onFocus: (String) -> Void
    let onJoin: () -> Void
    @Environment(\.panelTextScale) private var scale
    @State private var paneHeight: CGFloat = 0
    @State private var listHeight: CGFloat = 0

    /// Width inside the pane, before the text scale.
    static let contentWidth: CGFloat = 186
    /// Beside four or five days, whose columns need the room more.
    static let narrowWidth: CGFloat = 150

    static var hint: some View {
        Text("Select an event to see its details.").scaledFont(size: 11).foregroundStyle(Color.tingMuted)
    }

    var body: some View {
        let browser = model.browser
        let day = browser.cursor.date
        let events = browser.display(browser.cursorDayEvents(now: model.now)) { _ in "Busy" }
        let focused = browser.focusedEvent(now: model.now)
        let listsDay = browser.mode == .month || browser.mode == .year
        VStack(alignment: .leading, spacing: 6) {
            if listsDay {
                dayEvents(events, day: day, hasDetails: focused != nil)
                if focused != nil {
                    Rectangle().fill(Color.tingStroke.opacity(0.6)).frame(height: 0.75).padding(.vertical, 4)
                }
            } else if browser.focusedEventID == nil {
                Self.hint
            }
            if let focused { ScheduleEventDetails(model: model, event: focused, onJoin: onJoin) }
        }
        .modifier(ScheduleSidePaneFrame(width: browser.mode == .day && browser.dayCount > 3 ? Self.narrowWidth : Self.contentWidth))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { paneHeight = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(listsDay ? "Events on \(ScheduleFormat.shortDay(day))" : "Event details")
    }

    @ViewBuilder private func dayEvents(_ events: [ScheduleEvent], day: Date, hasDetails: Bool) -> some View {
        let browser = model.browser
        Text(ScheduleFormat.shortDay(day)).scaledFont(size: ScheduleType.dayHeader, weight: .bold)
        if events.isEmpty {
            // Year has nothing to show until the day is read.
            if browser.mode == .month || browser.detailRange?.contains(day) == true {
                Text("No events").scaledFont(size: 11).foregroundStyle(Color.tingMuted)
            }
        } else {
            list(events, day: day, focusedID: browser.focusedEventID, pages: browser.detailPages, scrolls: !hasDetails)
                // Beside details it takes what it needs, up to two fifths of the pane.
                .frame(maxHeight: hasDetails ? min(listHeight, paneHeight * 0.4) : .infinity, alignment: .top)
        }
    }

    private func list(_ events: [ScheduleEvent], day: Date, focusedID: String?, pages: Int, scrolls: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 2) {
                    let allDay = events.filter(\.isAllDay)
                    let shapes = model.hiddenShapes
                    if !allDay.isEmpty {
                        PanelFooterFlow(spacing: 4, lineSpacing: 4) {
                            ForEach(allDay) { event in
                                ScheduleAllDayChip(event: event, selected: event.id == focusedID) { onFocus(event.id) }
                                    .id(event.id)
                            }
                        }
                        .modifier(ScheduleChipLines(shapes: shapes.isEmpty ? [] : allDay.compactMap { shapes[$0.id] }, spacing: 4))
                        .padding(.vertical, 2)
                    }
                    ForEach(events.filter { !$0.isAllDay }) { event in
                        ScheduleSidePaneRow(event: event, shape: shapes[event.id], day: day, focused: event.id == focusedID) { onFocus(event.id) }
                            .id(event.id)
                    }
                }
                .padding(1)
                .background(ScrollPager(pages: pages, isActive: scrolls))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .scrollIndicators(.automatic)
            .onChange(of: focusedID) {
                if let focusedID { proxy.scrollTo(focusedID) }
            }
        }
    }
}

/// The pane's place beside a view: a fixed width and a line on its left.
struct ScheduleSidePaneFrame: ViewModifier {
    var width: CGFloat = ScheduleSidePane.contentWidth
    @Environment(\.panelTextScale) private var scale

    func body(content: Content) -> some View {
        content
            .frame(width: width * scale, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.leading, 12)
            .overlay(alignment: .leading) {
                Rectangle().fill(Color.tingStroke.opacity(0.6)).frame(width: 0.75)
            }
    }
}

/// With H: "Busy" chips take as many lines as the chips with titles, which are laid out and never drawn.
struct ScheduleChipLines: ViewModifier {
    /// Empty while titles show.
    let shapes: [ScheduleEvent]
    let spacing: CGFloat

    func body(content: Content) -> some View {
        let allDay = shapes.filter(\.isAllDay)
        if allDay.isEmpty {
            content
        } else {
            PanelFooterFlow(spacing: spacing, lineSpacing: 4) {
                ForEach(allDay) { ScheduleAllDayChip(event: $0, selected: false) {} }
            }
            .hidden()
            .overlay(alignment: .topLeading) { content }
        }
    }
}

/// An all-day event: its title filled in the calendar colour, as wide as it is.
struct ScheduleAllDayChip: View {
    let event: ScheduleEvent
    let selected: Bool
    /// Over, in the Schedule list: as pale as its past rows.
    var isPast = false
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            Text(event.title).scaledFont(size: ScheduleType.allDay, weight: .medium).lineLimit(1)
                .strikethrough(event.showsDeclined)
                .padding(.leading, 8).padding(.trailing, 6).padding(.vertical, 2.5)
                .modifier(ScheduleEventBlock(event: event, focused: selected, shape: ScheduleEventBlock.rounded,
                                             opacity: isPast ? 0.5 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityLabel([event.title, "All day", event.calendarTitle, event.replyTitle].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ScheduleSidePaneRow: View {
    let event: ScheduleEvent
    /// With H, the event with its title: only its size is used.
    let shape: ScheduleEvent?
    let day: Date
    let focused: Bool
    let onFocus: () -> Void

    var body: some View {
        Button(action: onFocus) {
            Group {
                if let shape {
                    titles(shape).hidden().overlay(alignment: .topLeading) { titles(event) }
                } else {
                    titles(event)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .overlay(alignment: .leading) { ScheduleEdge(event: event).frame(width: 3).padding(.vertical, 3).padding(.leading, 2) }
            .background(RoundedRectangle(cornerRadius: 6).fill(focused ? Color.tingAmber.opacity(0.16) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityLabel([event.title, ScheduleFormat.range(event.start, event.end), event.replyTitle]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(focused ? .isSelected : [])
    }

    private func titles(_ event: ScheduleEvent) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(event.title).scaledFont(size: 12, weight: focused ? .semibold : .regular).lineLimit(2)
                .strikethrough(event.showsDeclined)
            ScheduleClockTime(text: ScheduleFormat.dayRange(event, on: day))
        }
    }
}
