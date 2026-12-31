import BobukUI
import SwiftUI
import TingCore

/// Which parts of the panel SwiftUI builds again, for the test of what a scroll redraws. Nothing in a release build.
@MainActor
enum ScheduleUpdates {
    enum Part: CaseIterable { case panel, card, heading, list, day, month }
    #if DEBUG
    static var onUpdate: ((Part) -> Void)?
    #endif

    /// Called as the body of `part` is built.
    static func note(_ part: Part) {
        #if DEBUG
        onUpdate?(part)
        #endif
    }
}

struct ScheduleView: View {
    let model: ScheduleModel
    let onRefresh: () -> Void
    let onRequestAccess: () -> Void
    let onOpenPrivacy: () -> Void
    let onSelect: (String) -> Void
    var onFocusEvent: (String) -> Void = { _ in }
    var onFocusInPane: (String) -> Void = { _ in }
    let onClose: () -> Void
    /// The gear: the actions menu.
    let onShowActions: () -> Void
    /// Every key and button of the views.
    var perform: (ScheduleKeyAction) -> Void = { _ in }

    var body: some View {
        let _ = ScheduleUpdates.note(.panel)
        ScheduleCard(model: model, onRefresh: onRefresh, onRequestAccess: onRequestAccess,
                     onOpenPrivacy: onOpenPrivacy, onSelect: onSelect, onFocusEvent: onFocusEvent, onFocusInPane: onFocusInPane,
                     onShowActions: onShowActions, onAction: perform,
                     footer: Self.actions(model: model, onRefresh: onRefresh, onClose: onClose, perform: perform).footerCommands)
            .tingPanelTextScale()
    }

    /// What My Schedule and its selected event can do (`PanelActions.schedule`), each as its key does it.
    static func actions(model: ScheduleModel, onRefresh: @escaping () -> Void, onClose: @escaping () -> Void,
                        perform: @escaping (ScheduleKeyAction) -> Void = { _ in }) -> [PanelMenuAction] {
        let browser = model.browser
        let mode = model.mode
        let hidden = browser.eventsHidden
        let event = model.joinTarget
        let day = browser.dayPlace(now: model.now)
        let state = PanelActions.ScheduleState(
            mode: mode, dayCount: browser.dayCount, canOpen: event?.calendarURL != nil,
            // With H ↩ joins, but a dimmed key would tell which events have a meeting: it is there for every one.
            canJoin: hidden ? event != nil : event?.meeting != nil, entersDay: (mode == .month || mode == .year) && !browser.paneFocused,
            canEnterDay: browser.canEnterPane(now: model.now), detailsShown: browser.paneShown, titlesHidden: hidden,
            dayPlace: day.place, atListTop: day.atListTop)
        return PanelMenuAction.list(PanelActions.schedule(state)) { id in
            switch id {
            case .openEvent: perform(.openEvent)
            case .toggleDetails: perform(.toggleDetails)
            case .join: perform(.join)
            case .enterDay: perform(.enterPane)
            case .today: perform(.today)
            case .toggleTitles: perform(.toggleHidden)
            case .previousPeriod: perform(.move(ScheduleKeys.period(mode: mode, sign: -1, dayCount: browser.dayCount)))
            case .nextPeriod: perform(.move(ScheduleKeys.period(mode: mode, sign: 1, dayCount: browser.dayCount)))
            case .jumpUp: perform(.jumpInDay(-1))
            case .jumpDown: perform(.jumpInDay(1))
            case .moreDays: perform(.changeDayCount(1))
            case .fewerDays: perform(.changeDayCount(-1))
            case .refresh: onRefresh()
            case .close: onClose()
            default: break
            }
        }
    }
}

private struct ScheduleCard: View {
    @Bindable var model: ScheduleModel
    let onRefresh: () -> Void
    let onRequestAccess: () -> Void
    let onOpenPrivacy: () -> Void
    let onSelect: (String) -> Void
    let onFocusEvent: (String) -> Void
    let onFocusInPane: (String) -> Void
    let onShowActions: () -> Void
    let onAction: (ScheduleKeyAction) -> Void
    let footer: [PanelFooterCommand]
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        let _ = ScheduleUpdates.note(.card)
        VStack(alignment: .leading, spacing: 0) {
            ScheduleHeader(model: model, onAction: onAction)
                // Up to the edges of the card, over the paddings around the header.
                .background { ScheduleDragArea().padding(.horizontal, -20).padding(.top, -18).padding(.bottom, -8) }
                .padding(.bottom, 14)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            PanelFooter(commands: footer, settings: .actions(onShowActions))
        }
        .foregroundStyle(Color.tingInk)
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 16)
        // The panel sets the width on open and while it is dragged; offscreen renders use the narrowest one.
        .frame(width: model.maxCardWidth.isFinite ? model.maxCardWidth : SchedulePanelSize.minimumWidth(textScale: scale))
        .pickerPanel(palette: TingPickerStyle.palette)
        .background {
            RoundedRectangle(cornerRadius: PickerMetrics.panelRadius, style: .continuous)
                .fill(Color.tingPanel)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("My Schedule")
    }

    @ViewBuilder private var content: some View {
        if let error = model.error {
            ScheduleMessage(symbol: "exclamationmark.triangle", title: "Calendar could not be loaded",
                            // The system wrote it, so with titles hidden it is not trusted to leave them out.
                            detail: model.browser.eventsHidden ? "Details are hidden together with event titles." : error,
                            button: "Try Again", action: onRefresh)
        } else {
            switch model.access {
            case .notDetermined:
                ScheduleMessage(symbol: "calendar.badge.plus", title: "See your schedule in Ting",
                                detail: "Allow read access to macOS Calendar. Ting does not change events or store their contents.",
                                button: "Allow Calendar Access", action: onRequestAccess)
            case .denied, .restricted, .writeOnly:
                ScheduleMessage(symbol: "calendar.badge.exclamationmark", title: "Calendar access is off",
                                detail: "Give Ting full Calendar access in System Settings to show events and availability.",
                                button: "Open Calendar Privacy", action: onOpenPrivacy)
            case .fullAccess:
                HStack(alignment: .top, spacing: 12) {
                    view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    if model.mode == .schedule {
                        // The frame outside: it keeps its size, so nothing else is laid out again for another day in it.
                        ScheduleListAside(model: model, onAction: onAction).modifier(ScheduleSidePaneFrame(model: model))
                    } else if model.browser.paneShown {
                        ScheduleSidePane(model: model, onFocus: onFocusInPane, onDoubleClick: { onAction(.doubleClickEvent) }) { onAction(.join) }
                    }
                }
            }
        }
    }
}

private extension ScheduleCard {
    @ViewBuilder var view: some View {
        switch model.mode {
        case .schedule:
            ScheduleContent(plan: model.dayPlan, shapes: model.hiddenShapes, availability: model.availability, next: model.nextDayEvent,
                            hidden: model.browser.eventsHidden, now: model.now, cursorDay: model.browser.cursor.date,
                            showsFreeTime: model.showsFreeTime,
                            hasCalendars: !model.calendars.isEmpty,
                            hasSelection: model.selectedCalendarIDs?.isEmpty != true,
                            selectedRowID: model.selectedRowID,
                            alignment: [model.browser.listAlignment, model.browser.loadedAlignment],
                            reveal: [model.browser.listReveal, model.browser.loadedReveal],
                            onSelect: onSelect, onDoubleClick: { onAction(.doubleClickEvent) },
                            onScroll: model.listScrolled,
                            onNearEnd: { sign, day, byHand in Task { await model.extendList(sign, showing: day, byHand: byHand) } })
        case .day, .week:
            ScheduleGridView(browser: model.browser, now: model.now,
                             start: .init(hour: model.dayStartsAt, shown: model.hoursShown, count: model.gridStarts), onAction: onAction, onFocus: onFocusEvent)
        case .month:
            ScheduleMonthView(browser: model.browser, now: model.now, onAction: onAction)
        case .year:
            ScheduleYearView(browser: model.browser, now: model.now, onAction: onAction)
        }
    }
}

/// Beside the list: the selected event's details, or the month. Its own view, as the marked day changes while the list
/// scrolls: the card and the list stay as they are.
private struct ScheduleListAside: View {
    let model: ScheduleModel
    let onAction: (ScheduleKeyAction) -> Void

    var body: some View {
        if model.browser.paneShown, let event = model.selectedEvent {
            ScheduleEventDetails(model: model, event: event) { onAction(.join) }
        } else {
            ScheduleMonthAside(model: model, day: model.markedDay, now: model.now, calendar: model.browser.calendar,
                               asksForEvent: model.browser.paneShown) { day in
                onAction(.show(day))
            }
        }
    }
}

/// The title and the tabs. The title follows the marked day of a scrolled list, so it is read here and not in the card,
/// and the row is built again only when a text in it changes: for Schedule, in another month.
private struct ScheduleHeader: View {
    let model: ScheduleModel
    let onAction: (ScheduleKeyAction) -> Void

    var body: some View {
        ScheduleHeaderRow(title: ScheduleFormat.title(model), shortTitle: ScheduleFormat.title(model, short: true), mode: model.mode,
                          titlesHidden: model.browser.eventsHidden, isLoading: model.isLoading, onAction: onAction)
            .equatable()
    }
}

private struct ScheduleHeaderRow: View, @MainActor Equatable {
    let title: String
    let shortTitle: String
    let mode: ScheduleViewMode
    let titlesHidden: Bool
    let isLoading: Bool
    /// Always the controller's, so it is not compared.
    let onAction: (ScheduleKeyAction) -> Void

    static func == (old: Self, new: Self) -> Bool {
        old.title == new.title && old.shortTitle == new.shortTitle && old.mode == new.mode && old.titlesHidden == new.titlesHidden
            && old.isLoading == new.isLoading
    }

    var body: some View {
        let _ = ScheduleUpdates.note(.heading)
        ViewThatFits(in: .horizontal) {
            row(title, compact: false).fixedSize(horizontal: false, vertical: true)
            row(shortTitle, compact: false)
            row(shortTitle, compact: true)
        }
    }

    /// ⌘R refreshes; the actions menu has it too.
    private func row(_ title: String, compact: Bool) -> some View {
        HStack(spacing: 8) {
            Text(title).scaledFont(size: ScheduleType.title, weight: .bold).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
            // With H, in every view and state. Its place is kept, so that H moves nothing.
            Image(systemName: "eye.slash").scaledFont(size: 11).foregroundStyle(Color.tingMuted)
                .opacity(titlesHidden ? 1 : 0)
                .help(titlesHidden ? "Titles hidden · H to show" : "")
                .accessibilityLabel("Titles hidden. Press H to show them.")
                .accessibilityHidden(!titlesHidden)
            if isLoading { ProgressView().controlSize(.small) }
            Spacer(minLength: 4)
            ScheduleTabs(mode: mode, compact: compact) { onAction(.switchMode($0)) }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct ScheduleMessage: View {
    let symbol: String
    let title: String
    let detail: String
    let button: String
    let action: () -> Void
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).scaledFont(size: 28, weight: .light).foregroundStyle(Color.tingAmber)
                .accessibilityHidden(true)
            Text(title).scaledFont(size: 16, weight: .semibold)
            Text(detail).scaledFont(size: 12).foregroundStyle(Color.tingMuted).multilineTextAlignment(.center)
                .frame(maxWidth: 380 * scale)
            Button(button, action: action).buttonStyle(.tingQuiet(prominent: true))
        }
        .frame(maxWidth: .infinity, minHeight: 300)
        .accessibilityElement(children: .contain)
    }
}

private struct ScheduleContent: View {
    let plan: SchedulePlan
    /// With H, the events behind the "Busy" ones, by ID: `ScheduleModel.hiddenShapes`.
    let shapes: [String: ScheduleEvent]
    let availability: ScheduleAvailability
    let next: ScheduleEvent?
    let hidden: Bool
    let now: Date
    /// The list opens scrolled to this day, with the days before it above, out of view.
    let cursorDay: Date
    let showsFreeTime: Bool
    let hasCalendars: Bool
    let hasSelection: Bool
    let selectedRowID: String?
    /// Changes when the cursor day belongs back at the top.
    let alignment: [Int]
    /// Changes when the cursor day has to be in view, with no more scrolling than that takes.
    let reveal: [Int]
    let onSelect: (String) -> Void
    let onDoubleClick: () -> Void
    let onScroll: (Date) -> Void
    /// Less than a page is left at the end (1) or the start (-1), with this day at the top.
    let onNearEnd: (_ sign: Int, _ day: Date, _ byHand: Bool) -> Void

    private var shownDays: [ScheduleDay] {
        let shown = plan.days.filter { !$0.events.isEmpty || (showsFreeTime && !$0.freeSlots.isEmpty) || $0.date == cursorDay }
        return shown.isEmpty ? Array(plan.days.prefix(1)) : shown
    }

    /// The cursor day's header, or the first shown day after it.
    private var anchorID: String? {
        (shownDays.first { $0.date >= cursorDay } ?? shownDays.last).map(ScheduleDayView.headID)
    }

    @State private var rowFrames = RowFrames()
    @State private var scroller = ScheduleListScroller()

    /// A row already in full view never moves the list. A day's first event that needs scrolling in
    /// brings its day header along, so stepping up into a day shows the day it belongs to.
    private func scrollTarget(for rowID: String) -> String {
        for day in shownDays {
            guard let first = day.events.first, day.rowID(for: first) == rowID else { continue }
            if rowFrames.isFullyVisible(rowID) { return rowID }
            return ScheduleDayView.headID(day)
        }
        return rowID
    }

    private var firstRowIDs: Set<String> {
        Set(shownDays.compactMap { day in day.events.first.map(day.rowID(for:)) })
    }

    private func scrollToCursorDay(_ proxy: ScrollViewProxy) {
        guard let anchorID else { return }
        DispatchQueue.main.async { proxy.scrollTo(anchorID, anchor: .top) }
    }

    var body: some View {
        let _ = ScheduleUpdates.note(.list)
        VStack(alignment: .leading, spacing: 12) {
            AvailabilityCard(availability: availability, next: next, hidden: hidden, now: now)
            if !hasCalendars {
                Text("No calendars are available in macOS Calendar.")
                    .scaledFont(size: 12).foregroundStyle(Color.tingMuted)
                    .frame(maxWidth: .infinity, minHeight: 160, alignment: .center)
            } else if !hasSelection {
                Text("No calendars are selected. Choose calendars in Settings › My Schedule.")
                    .scaledFont(size: 12).foregroundStyle(Color.tingMuted)
                    .frame(maxWidth: .infinity, minHeight: 160, alignment: .center)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        // Not lazy: scrollTo must reach rows inside days that have not been laid out yet.
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(shownDays) { day in
                                ScheduleDayView(day: day, shapes: shapes.isEmpty ? [] : day.events.compactMap { shapes[$0.id] }, now: now, calendar: ScheduleFormat.calendar, showsFreeTime: showsFreeTime,
                                                selectedRowID: selectedRowID.flatMap { id in day.events.contains { day.rowID(for: $0) == id } ? id : nil },
                                                onSelect: { scroller.clicked = $0; onSelect($0) }, onDoubleClick: onDoubleClick,
                                                onFirstRowFrame: { rowFrames.frames[$0] = $1 })
                                    .equatable()
                                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ScheduleListScroller.space)) } action: {
                                        scroller.place(day.date, at: $0)
                                    }
                            }
                        }
                        .padding(.vertical, 2)
                        .coordinateSpace(name: ScheduleListScroller.space)
                        .background(ScheduleListWatcher(scroller: scroller, days: shownDays.map(\.date), loadedDays: plan.days.count,
                                                        onScroll: onScroll, onNearEnd: onNearEnd))
                        // Days keep their place; the scroller sits in the gap before the month or details.
                        .padding(.leading, 20)
                        .padding(.trailing, 10)
                    }
                    .scrollIndicators(.automatic)
                    .coordinateSpace(name: ScheduleDayView.scrollSpace)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowFrames.viewportHeight = $0 }
                    // Refreshes and day rollover replace the first events: drop frames of rows that are gone.
                    .onChange(of: firstRowIDs) { rowFrames.keep(firstRowIDs) }
                    .padding(.leading, -20)
                    .padding(.trailing, -10)
                    // Before the day's own section comes or goes: what is at the top stays there.
                    .onChange(of: cursorDay) { scroller.hold() }
                    // Minimal scroll, as in native lists: rows already in view stay where they are. The row
                    // selected with a new cursor day may be on a later one: that day is brought in below.
                    .onChange(of: selectedRowID) { old, _ in
                        let clicked = scroller.clicked
                        scroller.clicked = nil
                        guard let selectedRowID, selectedRowID != clicked else { return }
                        let isOnCursorDay = shownDays.first { $0.date == cursorDay }.map { day in
                            day.events.contains { day.rowID(for: $0) == selectedRowID }
                        } == true
                        // From nothing to another day: ↑ or ↓.
                        guard old == nil, isOnCursorDay else { return proxy.scrollTo(scrollTarget(for: selectedRowID)) }
                        // After the day itself: its next event may be further down.
                        DispatchQueue.main.async { DispatchQueue.main.async { proxy.scrollTo(selectedRowID) } }
                    }
                    // A new cursor day, or its days loaded: the cursor day back at the top. After the
                    // selection's own scroll, and a turn later, so the new rows are laid out.
                    .onAppear { scrollToCursorDay(proxy) }
                    .onChange(of: alignment) { scrollToCursorDay(proxy) }
                    .onChange(of: reveal) { DispatchQueue.main.async { scroller.reveal(cursorDay) } }
                }
                .frame(minHeight: 260, maxHeight: .infinity)
                .accessibilityLabel("Upcoming calendar events")
            }
        }
    }
}

/// Where each day's first event sits in the scroll view. A plain class, so a scroll does not redraw the list.
@MainActor
private final class RowFrames {
    var frames: [String: CGRect] = [:]
    var viewportHeight: CGFloat = 0

    func isFullyVisible(_ rowID: String) -> Bool {
        guard let frame = frames[rowID] else { return false }
        return frame.minY >= -0.5 && frame.maxY <= viewportHeight + 0.5
    }

    func keep(_ rowIDs: Set<String>) {
        frames = frames.filter { rowIDs.contains($0.key) }
    }
}

/// What is going on now and for how long: "Free · for 22 min", "Design review · 8 min left", and under it until
/// when, or the event's times.
private struct AvailabilityCard: View {
    let availability: ScheduleAvailability
    /// The first timed event after today, for a day without more of them.
    let next: ScheduleEvent?
    let hidden: Bool
    let now: Date
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        let (title, length) = texts
        HStack(spacing: 9) {
            Circle().fill(isFree ? Color.green.opacity(0.8) : Color.tingAmber).frame(width: 8 * scale, height: 8 * scale)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // A long title gives way, never the time.
                HStack(spacing: 0) {
                    Text(title).lineLimit(1)
                    Text(" · \(length)").lineLimit(1).fixedSize()
                }
                .scaledFont(size: 13, weight: .semibold)
                if let event {
                    ScheduleClockTime(text: ScheduleFormat.dayRange(event, on: ScheduleFormat.calendar.startOfDay(for: now)))
                } else {
                    // Always a second line: the box keeps its height, and the list below its place.
                    Text(freeDetail).scaledFont(size: 10).foregroundStyle(Color.tingMuted).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.tingInk.opacity(0.055)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.tingStroke.opacity(0.55), lineWidth: 0.75))
        .accessibilityElement(children: .combine)
    }

    private var freeDetail: String {
        if case .free(let until?) = availability { return "until \(ScheduleFormat.time(until))" }
        return ScheduleFormat.next(next, hidden: hidden, now: now)
    }

    private var isFree: Bool {
        if case .free = availability { return true }
        return false
    }

    private var event: ScheduleEvent? {
        switch availability {
        case .busy(let event), .next(let event): event
        case .free: nil
        }
    }

    private var texts: (title: String, length: String) {
        switch availability {
        case .busy(let event):
            (event.title, ScheduleFormat.progress(event, at: now))
        case .next(let event):
            (event.title, "in \(ScheduleFormat.left(until: event.start, at: now))")
        case .free(let until?):
            ("Free", "for \(ScheduleFormat.left(until: until, at: now))")
        case .free(nil):
            ("Free", "for the rest of today")
        }
    }
}

/// Equatable: a key press or a minute redraws only the days it changes, not every row of the list.
private struct ScheduleDayView: View, @MainActor Equatable {
    let day: ScheduleDay
    /// With H, the day's events with their titles: laid out but never drawn, so that each "Busy" is as high as its event.
    let shapes: [ScheduleEvent]
    let now: Date
    let calendar: Calendar
    let showsFreeTime: Bool
    /// Only when it is a row of this day.
    let selectedRowID: String?
    let onSelect: (String) -> Void
    let onDoubleClick: () -> Void
    let onFirstRowFrame: (String, CGRect) -> Void

    @Environment(\.panelTextScale) private var scale

    static func == (old: Self, new: Self) -> Bool {
        old.day == new.day && old.shapes == new.shapes && old.selectedRowID == new.selectedRowID && old.showsFreeTime == new.showsFreeTime
            && old.calendar == new.calendar
            && (old.now == new.now || (!old.showsClock && !new.showsClock && new.calendar.isDate(old.now, inSameDayAs: new.now)))
    }

    /// The time shows in it: today, or an event going on now.
    private var showsClock: Bool {
        calendar.isDate(day.date, inSameDayAs: now) || day.events.contains { $0.start <= now && $0.end > now }
    }

    static let scrollSpace = "schedule-scroll"

    /// Scroll target for the header plus the rows up to the first event.
    static func headID(_ day: ScheduleDay) -> String {
        "day-head@\(Int(day.date.timeIntervalSinceReferenceDate))"
    }

    private enum Line: Identifiable {
        case row(ScheduleDay.Row)
        case now

        var id: String {
            switch self {
            case .row(let row): row.id
            case .now: "now"
            }
        }
    }

    /// Timed events with, today, the now line after what has started, and free time if the setting has it. Under an event
    /// still going on the line would call it over: that row shows the time itself, and so does free time going on.
    private var lines: [Line] {
        let rows = day.rows.filter { row in
            switch row {
            case .event(let event): !event.isAllDay
            case .free: showsFreeTime
            }
        }
        var lines = rows.map(Line.row)
        guard ScheduleFormat.calendar.isDate(day.date, inSameDayAs: now) else { return lines }
        let next = rows.firstIndex { row in
            switch row {
            case .event(let event): event.start > now
            case .free(let slot): slot.start >= now
            }
        }
        let place = next ?? lines.count
        if place > 0, case .event(let event) = rows[place - 1], event.end > now { return lines }
        if place < rows.count, case .free(let slot) = rows[place], slot.start <= now { return lines }
        lines.insert(.now, at: place)
        return lines
    }

    var body: some View {
        let _ = ScheduleUpdates.note(.day)
        let lines = lines
        let allDay = day.events.filter(\.isAllDay)
        // The head ends with the day's first event, the only row whose frame is needed.
        let firstEvent = lines.firstIndex { if case .row(.event) = $0 { true } else { false } } ?? lines.count - 1
        let headCount = allDay.isEmpty ? firstEvent + 1 : 0
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                Text(ScheduleFormat.day(day.date, now: now)).scaledFont(size: ScheduleType.dayHeader, weight: .bold)
                    .foregroundStyle(calendar.isDate(day.date, inSameDayAs: now) ? Color.tingAmber : Color.tingInk)
                    .accessibilityAddTraits(.isHeader)
                if !allDay.isEmpty { chips(allDay) }
                if day.events.isEmpty {
                    Text("No events").scaledFont(size: 11).foregroundStyle(Color.tingMuted)
                        .padding(.leading, ScheduleRowColumns.titleInset * scale)
                }
                ForEach(lines.prefix(headCount)) { lineView($0, measured: true) }
            }
            .id(Self.headID(day))
            ForEach(lines.dropFirst(headCount)) { lineView($0, measured: false) }
        }
    }

    private func chips(_ events: [ScheduleEvent]) -> some View {
        ScheduleChipFlow(shapes: shapes.filter(\.isAllDay), spacing: 5) {
            ForEach(events) { event in
                let rowID = day.rowID(for: event)
                ScheduleAllDayChip(event: event, selected: rowID == selectedRowID, isPast: event.isPast(on: day.date, at: now, calendar: ScheduleFormat.calendar)) { onSelect(rowID) }
                    .simultaneousGesture(TapGesture(count: 2).onEnded(onDoubleClick))
                    .id(rowID)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.scrollSpace)) } action: {
                        onFirstRowFrame(rowID, $0)
                    }
            }
        }
        .padding(.leading, ScheduleRowColumns.titleInset * scale)
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func lineView(_ line: Line, measured: Bool) -> some View {
        switch line {
        case .now: ScheduleNowRow(now: now)
        case .row(.free(let slot)): ScheduleFreeRow(slot: slot, now: now)
        case .row(.event(let event)):
            let rowID = day.rowID(for: event)
            let eventRow = ScheduleEventRow(event: event, shape: shapes.first { $0.id == event.id }, day: day.date, now: now, selected: rowID == selectedRowID,
                                            onSelect: { onSelect(rowID) }, onDoubleClick: onDoubleClick)
                .id(rowID)
            if measured {
                eventRow.onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.scrollSpace)) } action: {
                    onFirstRowFrame(rowID, $0)
                }
            } else {
                eventRow
            }
        }
    }
}

/// The list's columns, before the text scale: times right-aligned, then the calendar's edge and the title.
@MainActor
private enum ScheduleRowColumns {
    /// Holds "12:45 PM", the widest time, at the row's size.
    static let time: CGFloat = 60
    /// From the row's outside to its titles, for rows without a time.
    static var titleInset: CGFloat { PickerMetrics.rowInset + time + 10 }
}

/// The time now, in the times' column, and a line across the list.
private struct ScheduleNowRow: View {
    let now: Date
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        HStack(spacing: 10) {
            Text(ScheduleFormat.time(now)).scaledFont(size: 11, weight: .bold).monospacedDigit().lineLimit(1)
                .frame(width: ScheduleRowColumns.time * scale, alignment: .trailing)
            Rectangle().frame(height: 1.5)
                .overlay(alignment: .leading) { Circle().frame(width: 6, height: 6) }
        }
        .foregroundStyle(Color.tingAmber)
        .padding(.leading, PickerMetrics.rowInset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Now, \(ScheduleFormat.time(now))")
    }
}

private struct ScheduleEventRow: View {
    let event: ScheduleEvent
    /// With H, the event with its title: only its size is used.
    let shape: ScheduleEvent?
    let day: Date
    let now: Date
    let selected: Bool
    let onSelect: () -> Void
    let onDoubleClick: () -> Void
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        Button(action: onSelect) {
            PickerRow(selected: selected, palette: TingPickerStyle.palette) {
                HStack(alignment: .top, spacing: 10) {
                    ScheduleRowTimes(top: times.top, bottom: times.bottom, isRunning: isRunning)
                    ScheduleEdge(event: event).frame(width: 4, height: 30 * scale)
                        .modifier(ScheduleRunningDot(elapsed: isRunning ? elapsed : nil))
                    if let shape {
                        titles(shape).hidden().overlay(alignment: .topLeading) { titles(event) }
                    } else {
                        titles(event)
                    }
                }
                // A two-line title outgrows the row's minimum height; keep a margin inside the selection plate.
                .padding(.vertical, 4)
                .opacity(event.isPast(on: day, at: now, calendar: ScheduleFormat.calendar) ? 0.5 : 1)
            }
        }
        .buttonStyle(.plain)
        // Arrows move the selection; with macOS keyboard navigation on, a focused row would draw a ring
        // that looks like a second selection.
        .focusable(false)
        .simultaneousGesture(TapGesture(count: 2).onEnded(onDoubleClick))
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(event.meeting == nil ? "" : "Return joins the meeting.")
    }

    private func titles(_ event: ScheduleEvent) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(event.title).scaledFont(size: 12.5, weight: isCurrent ? .semibold : .medium).lineLimit(2)
                        .strikethrough(event.showsDeclined)
                    if !event.isBusy {
                        Text("free").scaledFont(size: 9, weight: .semibold).foregroundStyle(Color.tingMuted)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Color.tingInk.opacity(0.06)))
                    }
                }
                Text([event.calendarTitle, reply, event.location].compactMap { $0 }.joined(separator: ", "))
                    .scaledFont(size: 10.5).foregroundStyle(Color.tingMuted).lineLimit(1)
            }
            Spacer(minLength: 6)
            if let meeting = event.meeting {
                Text(meeting.platform.title)
                    .scaledFont(size: 9.5, weight: .semibold)
                    .foregroundStyle(Color.tingAmber)
                    .lineLimit(1)
            }
        }
    }

    private var isCurrent: Bool { event.start <= now && event.end > now }

    /// Start over length. On a later day of an event over midnight, its end there.
    /// Going on, in today's row: it takes the now line's place with a dot on its edge and how far it is.
    private var isRunning: Bool { isCurrent && !event.isPast(on: day, at: now, calendar: ScheduleFormat.calendar) }
    private var elapsed: CGFloat { now.timeIntervalSince(event.start) / event.end.timeIntervalSince(event.start) }

    private var times: (top: String, bottom: String) {
        guard event.start < day else {
            if isRunning { return (ScheduleFormat.time(event.start), ScheduleFormat.progress(event, at: now)) }
            return (ScheduleFormat.time(event.start), ScheduleFormat.length(from: event.start, to: event.end))
        }
        return ("until", ScheduleFormat.end(event, on: day))
    }

    private var reply: String? { event.isUnsettled || event.showsDeclined ? event.replyTitle?.lowercased() : nil }

    private var accessibilityLabel: String {
        let time = ScheduleFormat.range(event.start, event.end)
        return [isRunning ? "Now" : nil, time, event.title, event.calendarTitle, event.replyTitle, event.location, event.meeting?.platform.title]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

/// The start and under it the length, or how far a running row is.
private struct ScheduleRowTimes: View {
    let top: String
    let bottom: String
    let isRunning: Bool
    var ink = Color.tingInk
    var muted = Color.tingMuted
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(top).scaledFont(size: 12, weight: .semibold).monospacedDigit().foregroundStyle(ink)
            Text(bottom).scaledFont(size: 10.5, weight: isRunning ? .semibold : .regular)
                .foregroundStyle(isRunning ? Color.tingAmber : muted)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(width: ScheduleRowColumns.time * scale, alignment: .trailing)
    }
}

/// The time now on the edge of a running row, 0 at its top and 1 at its end; nil without one.
private struct ScheduleRunningDot: ViewModifier {
    let elapsed: CGFloat?
    @Environment(\.panelTextScale) private var scale

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let elapsed {
                    Circle().fill(Color.tingAmber).frame(width: 8, height: 8)
                        .background(Circle().fill(Color.tingPanel).padding(-1))
                        .offset(y: elapsed * 30 * scale - 4)
                }
            }
            .accessibilityHidden(true)
    }
}

/// Free time, laid out as an event and all in green. Not a stop for the arrows.
private struct ScheduleFreeRow: View {
    let slot: ScheduleFreeSlot
    let now: Date
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        // Today's slot going on starts now.
        let isRunning = slot.start <= now && slot.end > now
        let length = ScheduleFormat.left(until: slot.end, at: slot.start)
        HStack(alignment: .top, spacing: 10) {
            ScheduleRowTimes(top: ScheduleFormat.time(slot.start), bottom: isRunning ? "\(length) left" : length, isRunning: isRunning,
                             ink: .tingSuccess, muted: .tingSuccess)
            Rectangle().fill(Color.tingSuccess.opacity(0.5)).frame(width: 4, height: 30 * scale)
                .modifier(ScheduleRunningDot(elapsed: isRunning ? 0 : nil))
            Text("Free").scaledFont(size: 12.5, weight: isRunning ? .semibold : .medium).foregroundStyle(Color.tingSuccess)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, PickerMetrics.rowInset)
        .frame(minHeight: PickerMetrics.rowHeight * scale)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(isRunning ? "Now, " : "")\(ScheduleFormat.range(slot.start, slot.end)), Free for \(length)")
    }
}

@MainActor
enum ScheduleFormat {
    /// The panel's calendar, set by its model. The formatters follow it, so a change of time zone changes every text.
    static var calendar = Calendar.current { didSet { if calendar != oldValue { formatters = [:] } } }
    private static var formatters: [String: DateFormatter] = [:]

    /// A date in a localized template; "" is the short time.
    private static func text(_ template: String, _ date: Date) -> String {
        let formatter = formatters[template] ?? {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = calendar.locale ?? .autoupdatingCurrent
            if template.isEmpty { formatter.timeStyle = .short } else { formatter.setLocalizedDateFormatFromTemplate(template) }
            formatters[template] = formatter
            return formatter
        }()
        return formatter.string(from: date)
    }

    static func time(_ date: Date) -> String { text("", date) }
    /// "Tue, Dec 15"
    static func shortDay(_ date: Date) -> String { text("EEEMMMd", date) }
    /// "December 2026"
    static func monthTitle(_ date: Date) -> String { text("MMMMyyyy", date) }
    /// The Month window's title from its first and last month: "December 2026", "February – March 2027",
    /// "December 2026 – January 2027".
    static func windowTitle(_ months: [Date]) -> String {
        guard let first = months.first else { return "" }
        guard let last = months.last, last != first else { return monthTitle(first) }
        let sameYear = calendar.isDate(first, equalTo: last, toGranularity: .year)
        return "\(sameYear ? monthName(first) : monthTitle(first)) – \(monthTitle(last))"
    }
    /// A Month cell's day: "17"; a month's first day "1 Jan", January's "1 Jan 2027".
    /// `full: false` leaves the year out, for a cell too narrow to hold it.
    static func monthCellDay(_ date: Date, calendar: Calendar, full: Bool = true) -> String {
        let day = calendar.component(.day, from: date)
        guard day == 1 else { return "\(day)" }
        return text(full && calendar.component(.month, from: date) == 1 ? "dMMMyyyy" : "dMMM", date)
    }
    /// "December", the stand-alone form (nominative where the language has cases)
    static func monthName(_ date: Date) -> String { text("LLLL", date) }
    static func weekdayShort(_ date: Date) -> String { text("EEE", date) }


    /// "22 – 26 December", or "December 22 – 26" where the month comes first; "28 Dec – 3 Jan". A short range
    /// has short months.
    private static func dayRange(_ first: Date, _ last: Date, short: Bool, calendar: Calendar) -> String {
        guard calendar.isDate(first, equalTo: last, toGranularity: .month) else {
            return "\(shortDate(first)) – \(shortDate(last))"
        }
        let template = short ? "dMMM" : "dMMMM"
        let start = text(template, first)
        let dayFirst = start.first?.isNumber == true
        return dayFirst ? "\(calendar.component(.day, from: first)) – \(text(template, last))"
            : "\(start) – \(calendar.component(.day, from: last))"
    }

    /// "Dec 22"
    static func shortDate(_ date: Date) -> String { text("dMMM", date) }

    /// The header's title: the months, days or years on screen.
    static func title(_ model: ScheduleModel, short: Bool = false) -> String {
        let browser = model.browser
        let calendar = browser.calendar
        switch browser.mode {
        case .schedule:
            return monthTitle(model.markedDay)
        case .day, .week:
            let days = browser.gridDays
            guard let first = days.first, let last = days.last else { return "" }
            // The year only where it is not this one.
            let thisYear = calendar.isDate(last, equalTo: model.now, toGranularity: .year)
                || calendar.isDate(first, equalTo: model.now, toGranularity: .year)
            guard days.count > 1 else { return text(thisYear ? "EEEdMMMM" : "EEEdMMMMyyyy", first) }
            let range = dayRange(first, last, short: short || browser.mode == .week, calendar: calendar)
                + (thisYear ? "" : ", \(calendar.component(.year, from: last))")
            guard browser.mode == .week, !short else { return range }
            return "\(range), week \(calendar.component(.weekOfYear, from: first))"
        case .month:
            let months = ScheduleDates.monthWindowTitle(ScheduleDates.monthWindow(from: browser.monthTop, calendar: calendar),
                                                        calendar: calendar)
            guard short, let first = months.first, let last = months.last else { return windowTitle(months) }
            guard first != last else { return text("MMMyyyy", first) }
            return "\(text("MMMyyyy", first)) – \(text("MMMyyyy", last))"
        case .year:
            let months = ScheduleDates.yearWindow(from: browser.yearTop, calendar: calendar)
            guard let first = months.first, let last = months.last else { return "" }
            let years = [first, last].map { calendar.component(.year, from: $0) }
            return years[0] == years[1] ? "\(years[0])" : "\(years[0]) – \(years[1])"
        }
    }

    /// On a later day of an event over midnight: its end time there, or the date it ends on.
    static func end(_ event: ScheduleEvent, on day: Date) -> String {
        calendar.isDate(event.end, inSameDayAs: day) ? time(event.end) : shortDate(event.end)
    }

    /// An event's one time on `day`, where there is no room for both: its start, or "until" its end on a later day.
    static func dayTime(_ event: ScheduleEvent, on day: Date) -> String {
        event.start < day ? "until \(end(event, on: day))" : time(event.start)
    }

    /// An event's times on `day`: "14:00–15:00", or "until 03:00" on a later day of it.
    static func dayRange(_ event: ScheduleEvent, on day: Date) -> String {
        guard event.start >= day else { return dayTime(event, on: day) }
        // More than a day long: an end time alone would look like today's.
        guard event.end.timeIntervalSince(event.start) < 86_400 else { return "\(time(event.start)) – \(shortDate(event.end))" }
        return range(event.start, event.end)
    }

    /// A block's times in the grid: both, also after midnight. More than a day long it has its days, or it would read as
    /// a short event.
    static func blockRange(_ event: ScheduleEvent, on day: Date) -> String {
        event.end.timeIntervalSince(event.start) < 86_400 ? range(event.start, event.end) : dayRange(event, on: day)
    }

    /// The details' time: "Tue, Dec 22, 14:00–15:00"; all-day events have only their days.
    static func when(_ event: ScheduleEvent) -> String {
        // An event up to midnight ends on the day before.
        let last = max(event.start, event.end.addingTimeInterval(-1))
        let sameDay = calendar.isDate(event.start, inSameDayAs: last)
        if event.isAllDay { return sameDay ? shortDay(event.start) : "\(shortDay(event.start)) – \(shortDay(last))" }
        if sameDay { return "\(shortDay(event.start)), \(range(event.start, event.end))" }
        return "\(shortDay(event.start)), \(time(event.start)) – \(shortDay(event.end)), \(time(event.end))"
    }

    /// An event's fill in its calendar colour: fainter when it does not take the time, none until it is answered.
    static func fill(_ event: ScheduleEvent) -> Color {
        event.rsvp == .pending ? .clear : color(event.calendarColorHex).opacity(event.isDimmed ? 0.14 : 0.28)
    }

    /// "30 min", "1 hr", "1h 30m", as Outlook has it
    static func length(from start: Date, to end: Date) -> String {
        let minutes = max(0, Int(end.timeIntervalSince(start) / 60))
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes / 60)h \(minutes % 60)m"
    }

    /// From the minute the clock shows, so at 20:08 there are 22 minutes until 20:30.
    static func left(until end: Date, at now: Date) -> String {
        length(from: Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60), to: end)
    }

    /// How far a running event is: "now" and "3 min ago" for its first five minutes, when what matters is how late you
    /// are, then "25 min left". A short event says what is left as soon as that is less.
    static func progress(_ event: ScheduleEvent, at now: Date) -> String {
        let minute = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        let passed = max(0, minute.timeIntervalSince(event.start))
        guard passed <= 5 * 60, passed <= event.end.timeIntervalSince(minute) else { return "\(left(until: event.end, at: now)) left" }
        return passed < 60 ? "now" : "\(length(from: event.start, to: minute)) ago"
    }

    /// Short weekday names starting at the calendar's first weekday.
    static func weekdaySymbols(_ calendar: Calendar) -> [String] {
        let symbols = calendar.shortWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    static func range(_ start: Date, _ end: Date) -> String { "\(time(start))–\(time(end))" }

    /// "Next: tomorrow 09:30, Standup"; the time first, so that a long title gives way.
    static func next(_ event: ScheduleEvent?, hidden: Bool, now: Date) -> String {
        guard let event else { return "No busy events in the next \(SchedulePlanner.defaultDayCount - 1) days" }
        let isTomorrow = calendar.isDate(event.start, inSameDayAs: ScheduleDates.day(1, after: now, calendar: calendar))
        let when = "Next: \(isTomorrow ? "tomorrow" : weekdayShort(event.start)) \(time(event.start))"
        return hidden ? when : "\(when), \(event.title)"
    }

    static func day(_ date: Date, now: Date) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today, \(text("EEEEdMMM", date))" }
        if calendar.isDate(date, inSameDayAs: ScheduleDates.day(1, after: now, calendar: calendar)) { return "Tomorrow, \(text("EEEEdMMM", date))" }
        return text("EEEEdMMM", date)
    }

    static func color(_ hex: String) -> Color {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard clean.count == 6, let value = Int(clean, radix: 16) else { return Color.tingMuted }
        return Color(red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }
}
