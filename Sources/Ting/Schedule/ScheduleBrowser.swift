import Foundation
import Observation
import TingCore

/// Browsing state of My Schedule beyond today's list: the shared cursor date, the focused event of the
/// cursor day, and the events the day, week, month and year views draw. Today's seven-day load (and the selecta
/// glance built from it) stays in `ScheduleModel`.
@MainActor
@Observable
final class ScheduleBrowser {
    private(set) var cursor: ScheduleCursor
    private(set) var focusedEventID: String?
    /// Where the panel opens: today, on the next event. False once the person goes to another day or event.
    private(set) var isOnNextEvent = true
    /// An event the person chose: ← → go by events from it on into other days, and Esc drops it. Not so for the one the panel opens on.
    var hasPickedEvent: Bool { focusedEventID != nil && !isOnNextEvent }
    /// Views whose right pane is open (Space): it shows the focused event, or the cursor day. Each view keeps
    /// its own choice while Ting runs; all start closed.
    private var openPanes: Set<ScheduleViewMode> = []
    var paneShown: Bool { openPanes.contains(mode) }
    /// The view whose pane selecta's event opened: closed again at the next opening.
    private var paneForOnce: ScheduleViewMode?
    /// ⇟ ⇞: page steps for the details to scroll, counted so that each press is a change.
    private(set) var detailPages = 0
    /// Month and Year: Tab gave the keys to the day pane, where ↑↓ step through the cursor day's events.
    private(set) var paneFocused = false
    /// H: no event shows in any view, for sharing the screen. Kept until H again, across launches.
    private(set) var eventsHidden = false
    /// Day's columns: how many, kept across launches, and the first one's date.
    private(set) var dayCount = 1
    private(set) var dayTop: Date
    /// The Month view's six-week window: scrolled a week at a time as the cursor steps past it, aligned to
    /// the cursor's month after a jump, a view switch or today.
    private(set) var monthTop: Date
    /// The Year view's twelve months: scrolled a quarter at a time as the cursor steps past them, January
    /// to December after a year jump, a view switch or today.
    private(set) var yearTop: Date
    /// The small month of Year the cursor is in. It keeps the cursor on the neighbouring months' faded days too, until a
    /// step leaves its six weeks.
    private(set) var yearMonth: Date
    /// The window whose events are loaded (without meeting links), and those events. Until the current
    /// window loads, its days that overlap this one keep showing these.
    private(set) var gridTop: Date?
    private(set) var gridEvents: [ScheduleEvent] = []
    /// Events with meeting links for `detailRange`: the Schedule list from a date other than today, the days
    /// of Day and Week with a week around them, or the cursor day of the month and year panes.
    private(set) var detailEvents: [ScheduleEvent] = []
    private(set) var detailRange: Range<Date>?
    /// The range `detailEvents` came from. Unlike `detailRange` it survives `invalidate()`, so the views keep
    /// their events on screen while a calendar change reloads them.
    private(set) var listedRange: Range<Date>?
    /// The Schedule list's days: a week from the cursor day at first, for a fast start; more at either end as the list is
    /// scrolled or stepped there.
    private(set) var listRange: Range<Date>
    /// Counts the times the list was set around the cursor day, and which of them has loaded: each brings the
    /// cursor day to the top.
    private(set) var listAlignment = 0
    private(set) var loadedAlignment = 0
    /// The same for steps to a day near by, which only has to be in view.
    private(set) var listReveal = 0
    private(set) var loadedReveal = 0
    /// Days added at an end, and the most kept once they hold many events: the far end is let go.
    private static let listStep = 7
    private static let listLimit = 56
    /// The most kept however few events they have.
    private static let quietListLimit = 800
    private static let listEventLimit = 200
    /// Days loaded on each side of Day's and Week's columns, for the arrows to find the next event in.
    private static let stepMargin = 7
    /// Days to look through, in turn, for an arrow that found no event in the loaded ones.
    private static let searchDays = [92, 366]
    /// The arrow that is still looking: finds its target among the events of a longer range.
    @ObservationIgnored private var search: (sign: Int, find: (Range<Date>, [ScheduleEvent]) -> ScheduleEventSteps.Target?)?
    var isSearching: Bool { search != nil }
    /// Why that longer read failed, until the next move, click or refresh.
    private(set) var searchError: String?

    /// Fixed, not the autoupdating one: that would move the stored days by itself when the time zone changes.
    private(set) var calendar: Calendar
    /// The view the panel opens in; `mode` differs while an event from selecta shows in the list.
    @ObservationIgnored private var rememberedMode: ScheduleViewMode
    @ObservationIgnored private let service: any ScheduleServing
    @ObservationIgnored private var cache = ScheduleMonthCache<[ScheduleEvent]>(capacity: 7)
    @ObservationIgnored private var serial = 0
    /// Observed: open details read people and notes again when it changes.
    private(set) var revision = 0
    /// Where the last view is kept between openings and launches; nil keeps it in memory only (tests).
    @ObservationIgnored private let modeDefaults: UserDefaults?
    static let modeKey = "scheduleViewMode"
    static let hiddenKey = "scheduleEventsHidden"
    static let dayCountKey = "scheduleDayCount"

    init(service: any ScheduleServing, now: Date = Date(), calendar: Calendar = .current,
         modeDefaults: UserDefaults? = nil) {
        self.service = service
        self.calendar = calendar
        self.modeDefaults = modeDefaults
        let saved = modeDefaults?.string(forKey: Self.modeKey).flatMap(ScheduleViewMode.init(rawValue:))
        rememberedMode = saved ?? .schedule
        cursor = ScheduleCursor(date: now, mode: saved ?? .schedule, calendar: calendar)
        dayTop = calendar.startOfDay(for: now)
        listRange = Self.listRange(around: now, calendar: calendar)
        monthTop = ScheduleDates.monthWindowTop(aligning: now, calendar: calendar)
        yearTop = ScheduleDates.yearWindowTop(aligning: now, calendar: calendar)
        yearMonth = ScheduleDates.monthStart(of: now, calendar: calendar)
        eventsHidden = modeDefaults?.bool(forKey: Self.hiddenKey) ?? false
        let count = modeDefaults?.integer(forKey: Self.dayCountKey) ?? 0
        if ScheduleDates.dayCounts.contains(count) { dayCount = count }
    }

    var mode: ScheduleViewMode { cursor.mode }
    var cachedMonths: [Date] { cache.months }
    /// The columns of the Day and Week grids.
    var gridDays: [Date] {
        mode == .week ? ScheduleDates.week(containing: cursor.date, calendar: calendar)
            : ScheduleDates.dayWindow(from: dayTop, count: dayCount, calendar: calendar)
    }

    func isToday(_ now: Date) -> Bool { calendar.isDate(cursor.date, inSameDayAs: now) }

    /// What the views draw: the events, or with H their masked copies, `label` in place of each title and in the same order.
    func display(_ events: [ScheduleEvent], label: (ScheduleEvent) -> String) -> [ScheduleEvent] {
        guard eventsHidden else { return events }
        // Events of the same time stand by title, which the copies do not have.
        var ranks: [String: Int] = [:]
        var last: (event: ScheduleEvent, rank: Int)?
        for event in events.sorted(by: SchedulePlanner.eventOrder) {
            let isTied = last.map { $0.event.isAllDay == event.isAllDay && $0.event.start == event.start && $0.event.end == event.end } ?? false
            let rank = isTied ? (last?.rank ?? 0) + 1 : 0
            ranks[event.id] = rank
            last = (event, rank)
        }
        return events.map { event in
            var copy = event.masked(label(event))
            copy.rank = ranks[event.id] ?? 0
            return copy
        }
    }

    /// The cursor day's events in planner order, in Day and Week all-day ones by their rows. Before its own load finishes, the grid's copy stands in.
    func cursorDayEvents(now: Date) -> [ScheduleEvent] {
        let source = listedRange?.contains(cursor.date) == true ? detailEvents : gridEvents
        let events = dayEvents(source, on: cursor.date, now: now)
        guard mode == .day || mode == .week else { return events }
        let rows = allDayRows(source, showing: cursor.date)
        return events.filter(\.isAllDay).sorted { rows[$0.id] ?? 0 < rows[$1.id] ?? 0 } + events.filter { !$0.isAllDay }
    }

    /// The rows Day and Week draw all-day events in, on the screen that shows `day`.
    private func allDayRows(_ events: [ScheduleEvent], showing day: Date) -> [String: Int] {
        let days: [Date]
        if mode == .week {
            days = ScheduleDates.week(containing: day, calendar: calendar)
        } else {
            let step = ScheduleDates.dayCount(from: cursor.date, to: day, calendar: calendar)
            let top = ScheduleDates.dayWindowTop(dayTop, showing: day, step: step, count: dayCount, calendar: calendar)
            days = ScheduleDates.dayWindow(from: top, count: dayCount, calendar: calendar)
        }
        let layout = ScheduleAllDayBand.layout(events.filter { !$0.isDeclined }, days: days, calendar: calendar, maxRows: .max)
        return Dictionary(layout.bars.map { ($0.id, $0.row) }, uniquingKeysWith: { first, _ in first })
    }

    /// The focused event as the views show it, once the cursor day is loaded: with H no more than the masked block does.
    func focusedEvent(now: Date) -> ScheduleEvent? {
        focusedOriginal(now: now).map { eventsHidden ? $0.masked("Busy") : $0 }
    }

    /// The focused event with its meeting link, also with H: to join or open, never to show.
    func focusedOriginal(now: Date) -> ScheduleEvent? {
        guard let focusedEventID, detailRange?.contains(cursor.date) == true else { return nil }
        return dayEvents(detailEvents, on: cursor.date, now: now).first { $0.id == focusedEventID }
    }

    /// Calendar data changed: what is loaded stays on screen until the reload, but is not acted on.
    func invalidate() {
        revision += 1
        cache.invalidate()
        detailRange = nil
    }

    /// Calendars turned off in Settings.
    func removeEvents(where isRemoved: (ScheduleEvent) -> Bool) {
        detailEvents.removeAll(where: isRemoved)
        gridEvents.removeAll(where: isRemoved)
    }

    /// Access was taken away: nothing read before stays.
    func removeAll() {
        endSearch()
        detailEvents = []
        gridEvents = []
        invalidate()
    }

    /// Another time zone or first weekday: the views stay on their local days and read them again.
    func setCalendar(_ calendar: Calendar) {
        let (day, top) = (ScheduleLocalDate(cursor.date, calendar: self.calendar), ScheduleLocalDate(dayTop, calendar: self.calendar))
        self.calendar = calendar
        cursor = ScheduleCursor(date: day.start(in: calendar), mode: mode, calendar: calendar)
        alignWindows()
        dayTop = top.start(in: calendar)
        endSearch()
        listedRange = nil
        gridTop = nil
        invalidate()
    }

    // MARK: Actions

    func switchMode(_ mode: ScheduleViewMode, isRemembered: Bool = true) {
        if isRemembered {
            rememberedMode = mode
            modeDefaults?.set(mode.rawValue, forKey: Self.modeKey)
        }
        guard mode != cursor.mode else { return }
        cursor.mode = mode
        alignWindows()
        clearFocus()
    }

    func toggleHidden() {
        eventsHidden.toggle()
        modeDefaults?.set(eventsHidden, forKey: Self.hiddenKey)
    }

    /// ↩ in the Month and Year grids: the pane (shown if hidden) takes the keys on the first event.
    /// A loaded day without events changes nothing.
    func enterPane(now: Date) {
        guard canEnterPane(now: now) else { return }
        togglePane(now: now)
    }

    func canEnterPane(now: Date) -> Bool {
        guard mode == .month || mode == .year, !paneFocused else { return false }
        let loaded = paneShown && detailRange?.contains(cursor.date) == true
        return !(loaded && cursorDayEvents(now: now).isEmpty)
    }

    func move(_ step: ScheduleStep) {
        isOnNextEvent = false
        cursor = cursor.moved(step, calendar: calendar)
        switch step {
        case .day(let days):
            dayTop = ScheduleDates.dayWindowTop(dayTop, showing: cursor.date, step: days, count: dayCount, calendar: calendar)
        case .week, .year: dayTop = cursor.date
        }
        switch step {
        // ⌘← ⌘→ in Month: the window goes along, so the cursor keeps its row.
        case .week(let weeks) where mode == .month && abs(weeks) > 1:
            monthTop = ScheduleDates.day(7 * weeks, after: monthTop, calendar: calendar)
        case .day, .week: monthTop = ScheduleDates.monthWindowTop(monthTop, showing: cursor.date, calendar: calendar)
        case .year: monthTop = ScheduleDates.monthWindowTop(aligning: cursor.date, calendar: calendar)
        }
        switch step {
        case .day, .week:
            placeYearMonth(yearMonth)
            yearTop = ScheduleDates.yearWindowTop(yearTop, showing: yearMonth, calendar: calendar)
        case .year(let years):
            placeYearMonth(calendar.date(byAdding: .year, value: years, to: yearMonth) ?? yearMonth)
            yearTop = ScheduleDates.yearWindowTop(aligning: yearMonth, calendar: calendar)
        }
        if case .day(let days) = step, mode == .schedule { revealInList(days.signum()) } else { alignList() }
        clearFocus()
    }

    /// A click on a day.
    func show(_ day: Date) {
        step(to: day)
        yearMonth = ScheduleDates.monthStart(of: day, calendar: calendar)
        yearTop = ScheduleDates.yearWindowTop(yearTop, showing: yearMonth, calendar: calendar)
        alignList()
    }

    /// `month` while its six weeks have the cursor, else the cursor's own month.
    private func placeYearMonth(_ month: Date) {
        let shown = ScheduleDates.monthGrid(containing: month, calendar: calendar).contains(cursor.date)
        yearMonth = shown ? month : ScheduleDates.monthStart(of: cursor.date, calendar: calendar)
    }

    /// As a move by days: the Schedule list stays where it is when it has the day.
    func step(to day: Date) {
        move(.day(ScheduleDates.dayCount(from: cursor.date, to: day, calendar: calendar)))
    }

    /// The cursor day among the list's days, with more of them if it is just past an end.
    private func revealInList(_ sign: Int) {
        if !listRange.contains(cursor.date) { extendList(sign) }
        guard listRange.contains(cursor.date) else { return alignList() }
        listReveal += 1
    }

    /// Today and its next event in the last view: T, and the panel as it opens.
    func goToToday(_ now: Date) {
        cursor = ScheduleCursor(date: now, mode: cursor.mode, calendar: calendar)
        alignWindows()
        clearFocus()
        isOnNextEvent = true
    }

    /// The panel opens: today, in the view the person chose last.
    func reopen(_ now: Date) {
        if let paneForOnce { openPanes.remove(paneForOnce) }
        paneForOnce = nil
        cursor.mode = rememberedMode
        goToToday(now)
    }

    /// + and − in Day: the days from the cursor on.
    func changeDayCount(_ delta: Int) {
        let count = dayCount + delta
        guard ScheduleDates.dayCounts.contains(count) else { return }
        dayCount = count
        dayTop = cursor.date
        modeDefaults?.set(count, forKey: Self.dayCountKey)
    }

    /// A sideways scroll in Day: the columns move by `days`, the cursor with them.
    func slideDays(_ days: Int) {
        let top = ScheduleDates.day(days, after: dayTop, calendar: calendar)
        move(.day(days))
        dayTop = top
    }

    func scrollDetails(_ pages: Int) { detailPages += pages }

    /// Esc: the pane, then the focused event. In Month and Year an event is only focused in the pane.
    func stepBack() {
        if paneShown { return toggleDetails() }
        focusDay()
    }

    /// Day's columns from the cursor on, and the Month and Year windows back to its month and year.
    private func alignWindows() {
        alignList()
        dayTop = cursor.date
        monthTop = ScheduleDates.monthWindowTop(aligning: cursor.date, calendar: calendar)
        yearTop = ScheduleDates.yearWindowTop(aligning: cursor.date, calendar: calendar)
        yearMonth = ScheduleDates.monthStart(of: cursor.date, calendar: calendar)
    }

    /// Tab and ⇧Tab in Day and Week wrap around the cursor day's events.
    func focusEvent(_ delta: Int, now: Date) {
        endSearch()
        let events = cursorDayEvents(now: now)
        guard !events.isEmpty else { return }
        isOnNextEvent = false
        guard let current = events.firstIndex(where: { $0.id == focusedEventID }) else {
            focusedEventID = (delta >= 0 ? events.first : events.last)?.id
            return
        }
        focusedEventID = events[(current + delta % events.count + events.count) % events.count].id
    }

    /// Tab in Month and Year: the keys go to the day pane (shown if hidden), on its first event;
    /// the next Tab gives them back to the grid.
    func togglePane(now: Date) {
        guard mode == .month || mode == .year else { return }
        if paneFocused { return clearFocus() }
        openPanes.insert(mode)
        paneFocused = true
        isOnNextEvent = false
        focusedEventID = cursorDayEvents(now: now).first?.id
    }

    /// Day and Week: an event picked in the pane's list of the day leaves the list there, above its details, so that the
    /// second click of a double-click meets the same event. One picked in the grid has the pane for itself.
    private(set) var keepsDayList = false

    /// What the pane has of the cursor day: its events, or only the selected one's details.
    var paneListsDay: Bool { mode == .month || mode == .year || focusedEventID == nil || keepsDayList }

    /// A click in the pane's list.
    func focusInPane(_ eventID: String) {
        focus(eventID)
        keepsDayList = true
    }

    /// A click on an event of the cursor day; in Month and Year the keys go to the pane with it.
    func focus(_ eventID: String) {
        keepsDayList = false
        if mode == .month || mode == .year { paneFocused = true }
        endSearch()
        isOnNextEvent = false
        guard eventID != focusedEventID else { return }
        focusedEventID = eventID
    }

    /// ↑↓: the cursor day's next or previous event, stopping at the ends: only ←→ leave the day. In Day and Week the
    /// day itself is above its first event: ↑ there selects none, and ←→ then go by days.
    func stepEvent(_ delta: Int, now: Date) {
        let events = cursorDayEvents(now: now)
        guard !events.isEmpty else { return }
        let focused = events.firstIndex { $0.id == focusedEventID }
        if mode == .day || mode == .week, delta < 0, focused ?? 0 == 0 { return focusDay() }
        let current = focused ?? (delta >= 0 ? -1 : events.count)
        let target = events[min(max(current + delta, 0), events.count - 1)].id
        guard target != focusedEventID else { return }
        endSearch()
        focusedEventID = target
        isOnNextEvent = false
    }

    /// ⌘↓: from the whole day or an all-day event the first timed event, from a timed one the last. A day with only
    /// all-day events goes through those.
    /// ⌘↑: back to the first timed event, and from there or an all-day one the whole day; in the day pane of Month and Year
    /// its first event, as leaving the pane would give the next ⌘↑ to the grid.
    func jumpInDay(_ sign: Int, now: Date) {
        let events = cursorDayEvents(now: now)
        let first = events.firstIndex { !$0.isAllDay } ?? 0
        let focused = events.firstIndex { $0.id == focusedEventID }
        if sign < 0, focused ?? 0 <= first {
            guard paneFocused, let top = events.first else { return focusDay() }
            return focus(top.id)
        }
        guard !events.isEmpty else { return }
        focus(events[sign > 0 && focused ?? -1 >= first ? events.count - 1 : first].id)
    }

    /// Where `jumpInDay` starts from.
    func dayPlace(now: Date) -> PanelActions.ScheduleDayPlace {
        guard mode == .day || mode == .week || paneFocused else { return .noEvents }
        let events = cursorDayEvents(now: now)
        guard !events.isEmpty else { return .noEvents }
        guard let focused = events.firstIndex(where: { $0.id == focusedEventID }) else { return .day }
        let first = events.firstIndex { !$0.isAllDay } ?? 0
        return focused < first ? .allDay : focused == first ? .first : .later
    }

    /// The day pane of Month and Year is on its first event: ⌘↑ has nowhere to go.
    func isAtListTop(now: Date) -> Bool {
        paneFocused && cursorDayEvents(now: now).first?.id == focusedEventID
    }

    private func focusDay() {
        clearFocus()
        isOnNextEvent = false
    }

    /// ←→ with an event focused: the one beside it, else the closest one of the next or previous day with events. From the
    /// event the panel opened on, just the next or previous day.
    func stepEventDay(_ sign: Int, now: Date) {
        guard detailRange != nil,
              let event = cursorDayEvents(now: now).first(where: { $0.id == focusedEventID }) else { return move(.day(sign)) }
        if isOnNextEvent, ScheduleEventSteps.beside(sign, event, among: cursorDayEvents(now: now)) == nil { return move(.day(sign)) }
        let day = cursor.date
        step(sign) { [calendar, unowned self] range, events in
            ScheduleEventSteps.across(sign, from: event, on: day, in: range, calendar: calendar,
                                      rows: { self.allDayRows(events, showing: $0) }) {
                self.dayEvents(events, on: $0, now: now)
            }
        }
    }

    /// Goes to the event `find` gives, or leaves the search to the next load when the loaded days have none.
    private func step(_ sign: Int, find: @escaping (Range<Date>, [ScheduleEvent]) -> ScheduleEventSteps.Target?) {
        guard let range = detailRange else { return }
        searchError = nil
        if let target = find(range, detailEvents) { go(to: target) } else { search = (sign, find) }
    }

    /// Up to a year ahead or back; a later load takes over a search that is still running.
    private func finishSearch(calendarIDs: [String]?, serial: Int, revision: Int) async {
        guard let search else { return }
        for count in Self.searchDays {
            let edge = ScheduleDates.day(search.sign * count, after: cursor.date, calendar: calendar)
            let range = min(cursor.date, edge)..<ScheduleDates.day(1, after: max(cursor.date, edge), calendar: calendar)
            let read: Result<ScheduleData, any Error>
            do {
                read = .success(try await service.loadSummary(from: range.lowerBound, to: range.upperBound, calendarIDs: calendarIDs))
            } catch {
                read = .failure(error)
            }
            // Another key may have ended the search or taken it over, or a calendar change made these events old.
            guard serial == self.serial, revision == self.revision, isSearching, !Task.isCancelled else { return }
            switch read {
            case .success(let data):
                if let target = search.find(range, data.events) { return go(to: target) }
            case .failure(let error):
                self.search = nil
                if !(error is CancellationError) { searchError = error.localizedDescription }
                return
            }
        }
        if serial == self.serial { self.search = nil }
    }

    /// The arrow stops looking, and what its last read said goes.
    func endSearch() {
        search = nil
        if searchError != nil { searchError = nil }
    }

    private func go(to target: ScheduleEventSteps.Target) {
        endSearch()
        let days = ScheduleDates.dayCount(from: cursor.date, to: target.day, calendar: calendar)
        if days != 0 { move(.day(days)) }
        focusedEventID = target.eventID
        isOnNextEvent = false
    }

    /// Space: the right pane opens or closes. Closing it gives the keys back to the Month and Year grids.
    func toggleDetails() {
        paneForOnce = nil
        if openPanes.remove(mode) == nil { openPanes.insert(mode) } else if paneFocused { clearFocus() }
    }

    func showDetails(isRemembered: Bool = true) {
        if isRemembered { paneForOnce = nil } else if !paneShown { paneForOnce = mode }
        openPanes.insert(mode)
    }

    private static func listRange(around date: Date, calendar: Calendar) -> Range<Date> {
        calendar.startOfDay(for: date)..<ScheduleDates.day(7, after: date, calendar: calendar)
    }

    private func alignList() {
        listRange = Self.listRange(around: cursor.date, calendar: calendar)
        listAlignment += 1
    }

    /// The loaded days the Schedule list shows, also while more are on their way.
    var shownListRange: Range<Date>? { listedRange.flatMap { $0.overlaps(listRange) ? $0 : nil } }
    var isListLoaded: Bool { detailRange == listRange }

    /// More days at the end (1) or the start (-1) of the Schedule list: a week.
    func extendList(_ sign: Int, days: Int? = nil) {
        let days = days ?? Self.listStep
        func moved(_ date: Date, _ days: Int) -> Date { ScheduleDates.day(days, after: date, calendar: calendar) }
        var (start, end) = (listRange.lowerBound, listRange.upperBound)
        if sign > 0 { end = moved(end, days) } else { start = moved(start, -days) }
        let limit = detailEvents.count > Self.listEventLimit ? Self.listLimit : Self.quietListLimit
        if sign > 0 { start = max(start, moved(end, -limit)) } else { end = min(end, moved(start, limit)) }
        listRange = start..<end
    }

    /// The list as it was before a step that found nothing.
    func restoreList(_ range: Range<Date>) { listRange = range }

    private func clearFocus() {
        endSearch()
        focusedEventID = nil
        paneFocused = false
        keepsDayList = false
    }

    // MARK: Loading

    /// The range of full events the current view needs; nil when it needs none.
    func neededDetailRange(now: Date) -> Range<Date>? {
        let day = cursor.date
        switch mode {
        case .schedule:
            return listRange
        case .day, .week:
            let shown = gridDays
            return shown.first.map {
                days(from: ScheduleDates.day(-Self.stepMargin, after: $0, calendar: calendar), count: shown.count + 2 * Self.stepMargin)
            }
        case .month, .year:
            return paneShown ? days(from: day, count: 1) : nil
        }
    }

    /// Loads what the current view draws; a later call or `invalidate()` drops a result still on its way.
    func load(calendarIDs: [String]?, meetingHosts: [ScheduleMeetingHost], now: Date) async {
        serial += 1
        let serial = serial
        let revision = revision
        await finishSearch(calendarIDs: calendarIDs, serial: serial, revision: revision)
        guard serial == self.serial else { return }
        if mode == .month {
            let top = monthTop
            if let events = await windowEvents(top, calendarIDs: calendarIDs, revision: revision) {
                guard serial == self.serial else { return }
                gridTop = top
                gridEvents = events
            }
        }
        if let range = neededDetailRange(now: now), range != detailRange,
           let events = await detailEvents(in: range, calendarIDs: calendarIDs, meetingHosts: meetingHosts) {
            guard serial == self.serial, revision == self.revision else { return }
            detailEvents = events
            detailRange = range
            if mode == .schedule {
                loadedAlignment = listAlignment
                loadedReveal = listReveal
            }
            listedRange = range
            let dayEvents = cursorDayEvents(now: now)
            if let focusedEventID, !dayEvents.contains(where: { $0.id == focusedEventID }) {
                self.focusedEventID = nil
            }
            // Tab into a pane before its day loaded (Year): focus its first event once it is there.
            if paneFocused && self.focusedEventID == nil {
                self.focusedEventID = dayEvents.first?.id
            }
        }
        guard serial == self.serial else { return }
        focusNextEvent(now: now)
        guard mode == .month else { return }
        // Neighbours next, so a week's scroll and ⌘←→ show their events at once.
        let top = monthTop
        for days in [7, -7, 28, -28] {
            _ = await windowEvents(ScheduleDates.day(days, after: top, calendar: calendar), calendarIDs: calendarIDs, revision: revision)
        }
    }

    /// Day and Week opened on today: its event going on now, or the next one.
    private func focusNextEvent(now: Date) {
        guard isOnNextEvent, focusedEventID == nil, mode == .day || mode == .week,
              detailRange?.contains(cursor.date) == true else { return }
        focusedEventID = cursorDayEvents(now: now).first { $0.isNext(at: now) }?.id
    }

    /// Summary events of the Month window starting at `top`, cached by that date.
    private func windowEvents(_ top: Date, calendarIDs: [String]?, revision: Int) async -> [ScheduleEvent]? {
        if let cached = cache.value(for: top) { return cached }
        let grid = ScheduleDates.monthWindow(from: top, calendar: calendar)
        let range = days(from: top, count: grid.count)
        guard let data = try? await service.loadSummary(from: range.lowerBound, to: range.upperBound,
                                                        calendarIDs: calendarIDs),
              revision == self.revision else { return nil }
        cache.store(data.events, for: top)
        return data.events
    }

    /// Full events of `range`; only its days that are not loaded yet are read.
    private func detailEvents(in range: Range<Date>, calendarIDs: [String]?,
                              meetingHosts: [ScheduleMeetingHost]) async -> [ScheduleEvent]? {
        var missing = range
        var kept: [ScheduleEvent] = []
        if let loaded = detailRange, loaded.overlaps(range) {
            let (before, after) = (range.lowerBound < loaded.lowerBound, range.upperBound > loaded.upperBound)
            if !(before && after) {
                kept = detailEvents.filter { $0.end > range.lowerBound && $0.start < range.upperBound }
                guard before || after else { return kept }
                missing = before ? range.lowerBound..<loaded.lowerBound : loaded.upperBound..<range.upperBound
            }
        }
        guard let data = try? await service.load(from: missing.lowerBound, to: missing.upperBound,
                                                 calendarIDs: calendarIDs, meetingHosts: meetingHosts) else { return nil }
        // An event over the seam is in both.
        let ids = Set(kept.map(\.id))
        return kept + data.events.filter { !ids.contains($0.id) }
    }

    private func days(from start: Date, count: Int) -> Range<Date> {
        start..<ScheduleDates.day(count, after: start, calendar: calendar)
    }

    /// What the view shows of a day: the Day and Week grids leave out declined events.
    private func dayEvents(_ events: [ScheduleEvent], on day: Date, now: Date) -> [ScheduleEvent] {
        let all = SchedulePlanner.plan(events: events, now: now, calendar: calendar, dayCount: 1, start: day)
            .days.first?.events ?? []
        switch mode {
        case .day, .week: return all.filter { !$0.isDeclined }
        case .schedule, .month, .year: return all
        }
    }
}

extension ScheduleEvent {
    /// Over, or its part on `day` is: in the Schedule list an event over several days pales day by day.
    func isPast(on day: Date, at now: Date, calendar: Calendar) -> Bool {
        guard end > now else { return true }
        return calendar.startOfDay(for: day) < calendar.startOfDay(for: now)
    }

    /// Still to come or going on: what the panel opens on. Not an all-day event, nor a declined one.
    func isNext(at now: Date) -> Bool { !isAllDay && !isDeclined && end > now }

    /// H, for sharing the screen: the event as a plain block in one colour with `title` in place of its own,
    /// and nothing else of it (calendar, place, links, reply, whether an all-day event is free). A new value, so that
    /// whatever an event gets later stays out too.
    func masked(_ title: String) -> ScheduleEvent {
        ScheduleEvent(id: id, calendarID: "", calendarTitle: "", calendarColorHex: "8E8E93", title: title,
                      start: start, end: end, isAllDay: isAllDay,
                      // Timed ones keep it: the free time around them shows it anyway.
                      isBusy: isAllDay || isBusy,
                      // The views leave a declined event out or show it as any other.
                      isDeclined: isDeclined)
    }
}
