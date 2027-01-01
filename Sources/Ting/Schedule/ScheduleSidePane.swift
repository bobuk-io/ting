import BobukUI
import SwiftUI
import TingCore

/// The right pane of Day, Week, Month and Year: the cursor day's events, and under them the details of the
/// focused one, so that focusing an event never takes the day away. In Day and Week, which show the events themselves,
/// only the details.
struct ScheduleSidePane: View {
    let model: ScheduleModel
    let onFocus: (String) -> Void
    let onDoubleClick: () -> Void
    let onJoin: () -> Void
    @Environment(\.panelTextScale) private var scale
    @State private var paneHeight: CGFloat = 0
    @State private var listHeight: CGFloat = 0
    /// An event just clicked in a list too long to stand beside details: until a second click can no longer come, the
    /// list keeps its height, or that click would land in the details.
    @State private var held: String?
    /// The list does not scroll to an event that was clicked there.
    @State private var clicked: String?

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
        let listsDay = browser.paneListsDay
        let waits = listsDay && held != nil && held == browser.focusedEventID
        let focused = waits ? nil : browser.focusedEvent(now: model.now)
        VStack(alignment: .leading, spacing: 6) {
            if listsDay {
                dayEvents(events, day: day, hasDetails: focused != nil)
                if focused != nil {
                    Rectangle().fill(Color.tingStroke.opacity(0.6)).frame(height: 0.75).padding(.vertical, 4)
                }
            }
            if let focused { ScheduleEventDetails(model: model, event: focused, onJoin: onJoin) }
        }
        .modifier(ScheduleSidePaneFrame(model: model, standard: browser.mode == .day && browser.dayCount > 3 ? Self.narrowWidth : Self.contentWidth))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { paneHeight = $0 }
        .task(id: held) {
            guard held != nil else { return }
            try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            if !Task.isCancelled { held = nil }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(listsDay ? "Events on \(ScheduleFormat.shortDay(day))" : "Event details")
    }

    @ViewBuilder private func dayEvents(_ events: [ScheduleEvent], day: Date, hasDetails: Bool) -> some View {
        let browser = model.browser
        Text(ScheduleFormat.shortDay(day)).scaledFont(size: ScheduleType.dayHeader, weight: .bold)
        if events.isEmpty {
            // Only Month knows it before the day is read.
            if browser.mode == .month || browser.detailRange?.contains(day) == true {
                Text("No events").scaledFont(size: 11).foregroundStyle(Color.tingMuted)
            }
        } else {
            list(events, day: day, focusedID: browser.focusedEventID, pages: browser.detailPages, scrolls: !hasDetails)
                // Beside details it takes what it needs, up to two fifths of the pane.
                .frame(maxHeight: hasDetails ? min(listHeight, longestList) : .infinity, alignment: .top)
        }
    }

    private var longestList: CGFloat { paneHeight * 0.4 }

    private func pick(_ id: String, hasDetails: Bool) {
        if id != model.browser.focusedEventID { clicked = id }
        if !hasDetails, listHeight > longestList { held = id }
        onFocus(id)
    }

    private func list(_ events: [ScheduleEvent], day: Date, focusedID: String?, pages: Int, scrolls: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 2) {
                    let allDay = events.filter(\.isAllDay)
                    let shapes = model.hiddenShapes
                    if !allDay.isEmpty {
                        ScheduleChipFlow(shapes: shapes.isEmpty ? [] : allDay.compactMap { shapes[$0.id] }, spacing: 4) {
                            ForEach(allDay) { event in
                                ScheduleAllDayChip(event: event, selected: event.id == focusedID) { pick(event.id, hasDetails: !scrolls) }
                                    .simultaneousGesture(TapGesture(count: 2).onEnded(onDoubleClick))
                                    .id(event.id)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    ForEach(events.filter { !$0.isAllDay }) { event in
                        ScheduleSidePaneRow(event: event, shape: shapes[event.id], day: day, focused: event.id == focusedID) { pick(event.id, hasDetails: !scrolls) }
                            .simultaneousGesture(TapGesture(count: 2).onEnded(onDoubleClick))
                            .id(event.id)
                    }
                }
                .padding(1)
                .background(ScrollPager(pages: pages, isActive: scrolls))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .scrollIndicators(.automatic)
            .onChange(of: focusedID) {
                if let focusedID, focusedID != clicked { proxy.scrollTo(focusedID) }
                clicked = nil
            }
            .onChange(of: held) {
                // After the list got its new height.
                if held == nil, let focusedID { DispatchQueue.main.async { proxy.scrollTo(focusedID) } }
            }
        }
    }
}

/// The pane's place beside a view: its width and a line on its left, which drags it wider or narrower.
struct ScheduleSidePaneFrame: ViewModifier {
    let model: ScheduleModel
    var standard: CGFloat = ScheduleSidePane.contentWidth
    @Environment(\.panelTextScale) private var scale
    /// The mouse is on the line or drags it.
    @State private var isHot = false

    func body(content: Content) -> some View {
        let width = model.paneWidth(standard: standard, scale: scale) * scale
        // The content lies over its place, which alone sizes the pane: another day in the small month does not measure the
        // list beside it again.
        Color.clear
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .overlay(alignment: .topLeading) { content.frame(width: width, alignment: .topLeading) }
            .padding(.leading, 12)
            .overlay(alignment: .leading) {
                Rectangle().fill(isHot ? Color.tingAmber : Color.tingStroke.opacity(0.6)).frame(width: isHot ? 2 : 0.75)
                    // The line gets thicker around its place.
                    .frame(width: 0.75)
                    .overlay { SchedulePaneHandle(model: model, standard: standard) { isHot = $0 } }
            }
    }
}

/// The strip around the line. A double-click brings the view's own width back.
private struct SchedulePaneHandle: View {
    let model: ScheduleModel
    let standard: CGFloat
    let onHot: (Bool) -> Void
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        let width = model.paneWidth(standard: standard, scale: scale)
        SchedulePaneEdge(width: width, scale: scale) { resize(to: $0) } onEnd: { model.savePaneWidth() } onHot: { onHot($0) }
            .frame(width: 11)
            .accessibilityElement()
            .accessibilityLabel("Right pane width")
            .accessibilityValue("\(Int(width)) points")
            .accessibilityAdjustableAction { direction in
                resize(to: width + (direction == .increment ? 20 : -20))
                model.savePaneWidth()
            }
    }

    /// Stores what fits, never more; nil is the view's own width.
    private func resize(to width: CGFloat?) {
        model.setPaneWidth(width.map { model.paneWidth(standard: standard, scale: scale, dragged: $0) })
    }
}

/// The mouse on the strip: AppKit's resize cursor and its events, which follow a drag outside the strip.
private struct SchedulePaneEdge: NSViewRepresentable {
    let width: CGFloat
    let scale: CGFloat
    let onResize: (CGFloat?) -> Void
    let onEnd: () -> Void
    let onHot: (Bool) -> Void

    func makeNSView(context: Context) -> EdgeView { EdgeView() }
    func updateNSView(_ view: EdgeView, context: Context) { view.edge = self }

    final class EdgeView: NSView {
        var edge: SchedulePaneEdge?
        private var start: (x: CGFloat, width: CGFloat)?

        /// Not a cursor rect: the panel opens without making Ting active, and SwiftUI's own view puts the arrow back.
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
                                           owner: self))
        }

        override func cursorUpdate(with event: NSEvent) { NSCursor.resizeLeftRight.set() }
        override func mouseMoved(with event: NSEvent) { NSCursor.resizeLeftRight.set() }

        override func mouseEntered(with event: NSEvent) {
            NSCursor.resizeLeftRight.set()
            edge?.onHot(true)
        }

        override func mouseExited(with event: NSEvent) { if start == nil { cool() } }

        private func cool() {
            NSCursor.arrow.set()
            edge?.onHot(false)
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let edge else { return }
            if event.clickCount == 2 {
                start = nil
                edge.onResize(nil)
                return edge.onEnd()
            }
            start = (event.locationInWindow.x, edge.width)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let edge, let start else { return }
            NSCursor.resizeLeftRight.set()
            edge.onResize(start.width - (event.locationInWindow.x - start.x) / edge.scale)
        }

        override func mouseUp(with event: NSEvent) {
            guard let start else { return }
            self.start = nil
            if event.locationInWindow.x != start.x { edge?.onEnd() }
            // Past the limit the mouse ends outside the strip.
            if !bounds.contains(convert(event.locationInWindow, from: nil)) { cool() }
        }
    }
}

/// All-day chips on as many lines as they need, the same with H and without: the lines are those of the titles, none
/// taken as narrower than "Busy". What only gives sizes is laid out and never drawn.
struct ScheduleChipFlow<Chips: View>: View {
    /// With H the events of the chips, in their order; empty while titles show.
    let shapes: [ScheduleEvent]
    let spacing: CGFloat
    @ViewBuilder let chips: Chips

    private static var busy: ScheduleEvent {
        ScheduleEvent(id: "busy", calendarID: "", calendarTitle: "", title: "Busy", start: .distantPast, end: .distantPast, isAllDay: true)
    }

    var body: some View {
        ScheduleChipLayout(shapeCount: shapes.count, spacing: spacing) {
            ScheduleAllDayChip(event: Self.busy, selected: false) {}.hidden()
            ForEach(shapes) { ScheduleAllDayChip(event: $0, selected: false) {}.hidden() }
            chips
        }
    }
}

/// The first subview is a "Busy", the next `shapeCount` the chips with titles, the rest the chips to draw.
private struct ScheduleChipLayout: Layout {
    let shapeCount: Int
    let spacing: CGFloat

    private func frames(width: CGFloat?, subviews: Subviews) -> [CGRect] {
        let width = width ?? .infinity
        // A longer title is cut, not the chip.
        let sizes = subviews.map { view in
            let size = view.sizeThatFits(.unspecified)
            return CGSize(width: min(size.width, width), height: size.height)
        }
        guard let busy = sizes.first else { return [] }
        let chips = sizes.dropFirst(1 + shapeCount)
        let titles = shapeCount == chips.count ? sizes.dropFirst().prefix(shapeCount) : chips
        let lines = FlowLayout.frames(sizes: titles.map { CGSize(width: max($0.width, busy.width), height: $0.height) },
                                      width: width, spacing: spacing, lineSpacing: 4)
        var x: CGFloat = 0
        return zip(lines, chips).map { line, size in
            if line.minX == 0 { x = 0 }
            defer { x += size.width + spacing }
            return CGRect(origin: CGPoint(x: x, y: line.minY), size: size)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let chips = frames(width: proposal.width, subviews: subviews)
        return CGSize(width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? chips.map(\.maxX).max() ?? 0, height: chips.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews.prefix(1 + shapeCount) { view.place(at: bounds.origin, anchor: .topLeading, proposal: .zero) }
        for (view, frame) in zip(subviews.dropFirst(1 + shapeCount), frames(width: bounds.width, subviews: subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading, proposal: ProposedViewSize(frame.size))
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
            // One weight: bold could take a second line and move the rows below, also under a double-click.
            Text(event.title).scaledFont(size: 12).lineLimit(2)
                .strikethrough(event.showsDeclined)
            ScheduleClockTime(text: ScheduleFormat.dayRange(event, on: day))
        }
    }
}
