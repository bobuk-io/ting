import Foundation
import Observation
import TingCore

/// What My Schedule shows, and the snapshot selecta reads: `events` are always the seven days from the real today;
/// `browser` holds the days the panel is on.
@MainActor
@Observable
final class ScheduleModel {
    /// The panel's width less its margins: a large `textScale` widens the card only this far.
    var maxCardWidth: CGFloat = .infinity
    /// The right pane's dragged width at 100 % text, one for all views; nil until it is dragged.
    private(set) var storedPaneWidth: CGFloat?
    @ObservationIgnored private let defaults: UserDefaults?
    private static let paneWidthKey = "schedulePaneWidth"
    private(set) var access: ScheduleAccess = .notDetermined
    private(set) var calendars: [ScheduleCalendarInfo] = []
    private(set) var events: [ScheduleEvent] = []
    private(set) var isLoading = false
    private var loadError: String?
    /// Why the calendar could not be read: at the last refresh, or for an arrow that looked past the loaded days.
    var error: String? { loadError ?? browser.searchError }
    private(set) var now = Date()
    private(set) var isOpen = false
    /// A row ID (`ScheduleDay.rowID(for:)`), so each day's copy of a multi-day event is its own stop.
    private(set) var selectedRowID: String?
    /// The selected row is the person's choice, not the default for the cursor day.
    private var pickedRow = false
    /// What a key steps through in the Schedule list: every event, or its rows, where a day's all-day events, side by
    /// side, are one with its first event selected.
    enum ListStep { case events, rows }
    @ObservationIgnored private var listStep = ListStep.events
    /// Steps still to go beyond the loaded rows.
    @ObservationIgnored private(set) var rowsToGo = 0
    /// The day the list was scrolled to by hand; nil while it follows the selection.
    private(set) var scrolledDay: Date?
    /// People and notes of the event whose details show, until they or the panel close.
    private(set) var openExtras: OpenExtras?
    private(set) var openings = 0
    /// The availability card and the free rows of the list (a setting).
    var showsFreeTime = true
    /// Minutes a gap needs to count as free (a setting).
    var minFreeTime = ScheduleSettings.defaultMinFreeTime
    private var minimumFreeTime: TimeInterval { TimeInterval(minFreeTime * 60) }
    /// The names of invited people in the details (a setting).
    var showsPeople = true
    var doubleClick = ScheduleDoubleClick.calendar
    var dayStartsAt = ScheduleSettings.defaultDayStart
    var hoursShown = ScheduleSettings.defaultHoursShown
    /// Changes with each T and each opening that did not keep the place: Day and Week go back to their first hour.
    private(set) var gridStarts = 0
    var selectedCalendarIDs: [String]?
    var meetingHosts: [ScheduleMeetingHost] = []

    struct OpenExtras {
        let eventID: String
        let people: [ScheduleEventExtras.Person]
        /// With its links to click, found once per read.
        let notes: AttributedString?
    }

    @ObservationIgnored private let service: any ScheduleServing
    @ObservationIgnored private var refreshSerial = 0
    /// Set while a closed panel keeps the day and event it was left on (`Config.keepSearchFor`).
    @ObservationIgnored private var keptPlace = SearchRetention<Void>()
    /// An event from selecta, until its day is in the list.
    @ObservationIgnored private var wantedEventID: String?
    @ObservationIgnored private var selectaCurrentPercent = SelectaCurrentEventPercent.half
    @ObservationIgnored private var loadingRange: Range<Date>?
    // A successful load can report denied access without producing a glance snapshot.
    @ObservationIgnored private var loadedRange: Range<Date>?
    @ObservationIgnored private var snapshotRange: Range<Date>?
    @ObservationIgnored private var storeRevision = 0
    @ObservationIgnored private(set) var isSnapshotStale = false

    /// Day, week, month and year browsing, and the Schedule list from another date.
    @ObservationIgnored let browser: ScheduleBrowser

    init(service: any ScheduleServing, calendar: Calendar = .current, modeDefaults: UserDefaults? = nil) {
        self.service = service
        defaults = modeDefaults
        storedPaneWidth = (modeDefaults?.object(forKey: Self.paneWidthKey) as? Double).map { CGFloat($0) }
        ScheduleFormat.calendar = calendar
        browser = ScheduleBrowser(service: service, calendar: calendar, modeDefaults: modeDefaults)
    }

    /// The right pane's width at 100 % text. `standard` is the view's own; `dragged` is what the mouse asks for.
    func paneWidth(standard: CGFloat, scale: CGFloat, dragged: CGFloat? = nil) -> CGFloat {
        let card = maxCardWidth.isFinite ? maxCardWidth : SchedulePanelSize.minimumWidth(textScale: scale)
        // Less the card's margins, the gap before the pane and the pane's own margin.
        return SchedulePanelSize.paneWidth(stored: dragged ?? storedPaneWidth, standard: standard, contentWidth: card - 40 - 12 - 12, textScale: scale)
    }

    /// While the pane's edge is dragged. nil is each view's own width again.
    func setPaneWidth(_ width: CGFloat?) { storedPaneWidth = width }

    /// After the drag.
    func savePaneWidth() {
        guard let storedPaneWidth else { defaults?.removeObject(forKey: Self.paneWidthKey); return }
        defaults?.set(Double(storedPaneWidth.rounded()), forKey: Self.paneWidthKey)
    }

    var plan: SchedulePlan { SchedulePlanner.plan(events: events, now: now, calendar: browser.calendar, minimumFreeTime: minimumFreeTime) }

    /// The Schedule list: the days loaded around the cursor day, as far as it was scrolled. Until they load,
    /// today's plan or an empty list from the cursor day.
    /// With H the events are "Busy" blocks in one colour, for sharing the screen.
    var dayPlan: SchedulePlan {
        let calendar = browser.calendar
        if let range = browser.shownListRange {
            let count = ScheduleDates.dayCount(from: range.lowerBound, to: range.upperBound, calendar: calendar)
            return listPlan(of: browser.detailEvents, dayCount: count, start: range.lowerBound)
        }
        guard !browser.isToday(now) else { return listPlan(of: events, dayCount: SchedulePlanner.defaultDayCount, start: now) }
        return listPlan(of: [], dayCount: SchedulePlanner.defaultDayCount, start: browser.cursor.date)
    }

    /// The last plan and what it was made from: one key press or redraw asks for it several times.
    @ObservationIgnored private var lastPlan: (input: PlanInput, plan: SchedulePlan)?
    private struct PlanInput: Equatable {
        let events: [ScheduleEvent]
        let dayCount: Int
        let start: Date
        let now: Date
        let calendar: Calendar
        let minimumFreeTime: TimeInterval
        let isHidden: Bool
    }

    private func listPlan(of events: [ScheduleEvent], dayCount: Int, start: Date) -> SchedulePlan {
        let input = PlanInput(events: events, dayCount: dayCount, start: start, now: now, calendar: browser.calendar,
                              minimumFreeTime: minimumFreeTime, isHidden: browser.eventsHidden)
        if let lastPlan, lastPlan.input == input { return lastPlan.plan }
        let plan = SchedulePlanner.plan(events: browser.display(events) { _ in "Busy" }, now: now, calendar: browser.calendar,
                                        dayCount: dayCount, start: start, minimumFreeTime: minimumFreeTime)
        lastPlan = (input, plan)
        return plan
    }

    /// Whether the person is free now: from today's events, wherever the list is scrolled to.
    var availability: ScheduleAvailability {
        SchedulePlanner.plan(events: browser.display(events) { _ in "Busy" }, now: now, calendar: browser.calendar, dayCount: 1,
                             minimumFreeTime: minimumFreeTime).availability
    }

    /// With H, the events behind the "Busy" ones, by ID. Views only take their size, so that nothing moves on H; it tells
    /// how many lines a title has and nothing else. Empty while titles show.
    var hiddenShapes: [String: ScheduleEvent] {
        guard browser.eventsHidden else { return [:] }
        return Dictionary((browser.detailEvents + events).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The first event after today that takes time, among the days read for `availability`.
    var nextDayEvent: ScheduleEvent? {
        let tomorrow = ScheduleDates.day(1, after: now, calendar: browser.calendar)
        let next = events.filter { $0.takesTime && $0.start >= tomorrow }.min { $0.start < $1.start }
        return next.flatMap { browser.display([$0]) { _ in "Busy" }.first }
    }

    /// Event rows in the order the panel shows them.
    var navigableRows: [(id: String, event: ScheduleEvent)] {
        Self.eventRows(of: dayPlan.days)
    }

    private static func eventRows(of days: [ScheduleDay]) -> [(id: String, event: ScheduleEvent)] {
        days.flatMap { day in
            day.rows.compactMap { row in
                guard case .event(let event) = row else { return nil }
                return (day.rowID(for: event), event)
            }
        }
    }

    /// As the list shows it: with H its masked copy.
    var selectedEvent: ScheduleEvent? {
        guard let selectedRowID else { return nil }
        return navigableRows.first { $0.id == selectedRowID }?.event
    }

    /// The selected event as the calendar has it, also with H: to join or open, never to show.
    var selectedOriginal: ScheduleEvent? {
        guard let id = selectedEvent?.id else { return nil }
        return (browser.shownListRange == nil ? events : browser.detailEvents).first { $0.id == id }
    }

    /// The day the list is on: a picked event's, else the cursor's.
    var listDay: Date {
        guard pickedRow else { return browser.cursor.date }
        return dayPlan.days.first { day in day.events.contains { day.rowID(for: $0) == selectedRowID } }?.date ?? browser.cursor.date
    }

    /// The day in the title and the small month: the top one of a list scrolled by hand, else the selection's.
    var markedDay: Date { scrolledDay ?? listDay }

    /// The events on screen are older than the last calendar change: not to be opened or joined. The Schedule list
    /// keeps its rows until the reload after a change ends.
    var isStale: Bool {
        isSnapshotStale || (mode == .schedule && browser.shownListRange != nil && browser.detailRange != browser.listedRange)
    }

    var selectedEventID: String? { selectedEvent?.id }

    func configure(_ config: Config) {
        let settings = config.schedule
        keptPlace.duration = .seconds(config.keepSearchFor)
        selectaCurrentPercent = settings.selectaCurrentPercent
        showsFreeTime = settings.showsFreeTime
        minFreeTime = settings.minFreeTime
        showsPeople = settings.showsPeople
        doubleClick = settings.doubleClick
        dayStartsAt = settings.dayStartsAt
        hoursShown = settings.hoursShown
        guard selectedCalendarIDs != settings.calendars || meetingHosts != settings.meetingHosts else { return }
        invalidateGlance()
        selectedCalendarIDs = settings.calendars
        meetingHosts = settings.meetingHosts
        // At once, before the reload: a calendar turned off leaves the panel.
        events.removeAll { !calendarIsSelected($0.calendarID) }
        browser.removeEvents { !calendarIsSelected($0.calendarID) }
        reconcileSelection()
    }

    private func invalidateGlance() {
        browser.invalidate()
        loadingRange = nil
        loadedRange = nil
        snapshotRange = nil
        refreshSerial += 1
        isLoading = false
    }

    func calendarStoreDidChange() {
        // Keep the last rows for display, but do not use them for actions.
        storeRevision += 1
        isSnapshotStale = true
        rowsToGo = 0
        browser.endSearch()
        browser.invalidate()
    }

    func glance(at date: Date) -> ScheduleGlance? {
        guard access.canRead, service.mayUseCachedEvents, let snapshotRange, snapshotRange.contains(date),
              calendars.contains(where: { calendarIsSelected($0.id) }) else { return nil }
        return ScheduleGlance(events: events, now: date, currentPercent: selectaCurrentPercent)
    }

    /// The real clock. A panel that is on today moves to the new day at midnight; any other day stays, also as the same
    /// local day in another time zone. True when the views need other days now.
    @discardableResult
    func updateNow(_ date: Date = Date(), calendar: Calendar = .current) -> Bool {
        let zoneChanged = calendar != browser.calendar
        guard now != date || zoneChanged else { return false }
        let wasOnToday = isOnToday
        now = date
        if zoneChanged {
            let picked = pickedRow ? selectedEvent : nil
            let day = ScheduleLocalDate(listDay, calendar: browser.calendar)
            ScheduleFormat.calendar = calendar
            browser.setCalendar(calendar)
            // The list goes back to the cursor's day.
            scrolledDay = nil
            if let picked { keepPicked(picked, on: day.start(in: calendar)) }
        }
        let follows = wasOnToday && !browser.isToday(date)
        if follows {
            browser.goToToday(date)
            dropListSelection()
        }
        reconcileSelection()
        return zoneChanged || follows
    }

    /// The event picked in the list, in the new time zone's days: on its own day, or on `day` if it goes on over that.
    private func keepPicked(_ event: ScheduleEvent, on day: Date) {
        browser.show(event.start < day && event.end > day ? day : browser.calendar.startOfDay(for: event.start))
        dropListSelection()
        wantedEventID = event.id
    }

    private var isOnToday: Bool {
        browser.isToday(now) && scrolledDay == nil && browser.calendar.isDate(listDay, inSameDayAs: now)
    }

    /// `keepsPlace`: the next open within `Config.keepSearchFor` finds the day and event again. The clock of `time` also
    /// runs while the Mac sleeps.
    func setOpen(_ open: Bool, keepsPlace: Bool = false, at time: ContinuousClock.Instant = .now) {
        isOpen = open
        guard open else {
            browser.endSearch()
            if keepsPlace && isOnAnotherPlace { keptPlace.keep((), closedAt: time) } else { keptPlace.discard() }
            return dropExtras()
        }
        openings += 1
        if keptPlace.take(at: time) == nil {
            startGrid()
            browser.reopen(now)
            dropListSelection()
        }
        reconcileSelection()
    }

    func startGrid() { gridStarts += 1 }

    func forgetPlace() { keptPlace.discard() }

    /// The person left the day or event the panel opens on.
    private var isOnAnotherPlace: Bool {
        !browser.isOnNextEvent || (mode == .schedule && (pickedRow || scrolledDay != nil))
    }

    func select(_ rowID: String) {
        guard navigableRows.contains(where: { $0.id == rowID }) else { return }
        selectedRowID = rowID
        pickedRow = true
        wantedEventID = nil
        rowsToGo = 0
        scrolledDay = nil
    }

    /// Selecta's event, in the view the panel is in. Month and Year have no place to select it, so there the list shows
    /// it, this time only. With its details: the panel often opens on that event anyway, and would look the same.
    func selectEvent(_ eventID: String) {
        guard let event = (events + browser.detailEvents).first(where: { $0.id == eventID }) else { return }
        if mode == .month || mode == .year { browser.switchMode(.schedule, isRemembered: false) }
        let today = browser.calendar.startOfDay(for: now)
        browser.show(event.start < today && event.end > today ? today : browser.calendar.startOfDay(for: event.start))
        browser.showDetails(isRemembered: false)
        dropListSelection()
        guard mode == .schedule else {
            // Shows the event also when it was selected before and is scrolled out of view.
            startGrid()
            return browser.focus(eventID)
        }
        wantedEventID = eventID
        reconcileSelection()
    }

    /// The IDs `step` stops at, and the selection's place among them: an all-day event's is its day's first one.
    /// `next`: with nothing selected, the first stop after the now line, or from another cursor day on.
    private func stops(_ step: ListStep) -> (ids: [String], current: Int?, next: Int) {
        var ids: [String] = []
        var current: Int?
        var next: Int?
        let cursorDay = browser.cursor.date
        let isToday = browser.isToday(now)
        for day in dayPlan.days {
            var hasAllDay = false
            for row in Self.eventRows(of: [day]) {
                if step == .events || !row.event.isAllDay || !hasAllDay { ids.append(row.id) }
                if row.event.isAllDay { hasAllDay = true }
                if row.id == selectedRowID { current = ids.count - 1 }
                let isAhead = day.date > cursorDay || (day.date == cursorDay && (!isToday || (!row.event.isAllDay && row.event.end > now)))
                if next == nil, isAhead { next = ids.count - 1 }
            }
        }
        return (ids, current, next ?? ids.count)
    }

    /// With nothing selected ↓ goes to the first event after now and ↑ to the last one before it.
    func moveSelection(by delta: Int, over step: ListStep) {
        let (ids, place, next) = stops(step)
        wantedEventID = nil
        listStep = step
        let current = place ?? (delta > 0 ? next - 1 : next)
        let target = min(max(current + delta, 0), ids.count - 1)
        guard ids.indices.contains(target), place != nil || target != current else {
            // None that way among the loaded days.
            rowsToGo = delta
            return
        }
        rowsToGo = current + delta - target
        if target != place { selectedRowID = ids[target] }
        pickedRow = true
        scrolledDay = nil
    }

    /// A step past the loaded rows: the list grows until it has the row, up to a year of empty days.
    func finishSelectionMove() async {
        guard rowsToGo != 0 else { return }
        let originID = selectedRowID
        let range = browser.listRange
        for _ in 0..<53 {
            let sign = rowsToGo.signum()
            browser.extendList(sign)
            await browser.load(calendarIDs: selectedCalendarIDs, meetingHosts: meetingHosts, now: now)
            // Another key ended the move, or its own load takes over.
            guard mode == .schedule, rowsToGo != 0, browser.isListLoaded else { return }
            let (ids, place, next) = stops(listStep)
            // A row let go at the far end: every row left is on the way.
            let current = place ?? (originID == nil ? (sign > 0 ? next - 1 : next) : (sign > 0 ? -1 : ids.count))
            let target = min(max(current + rowsToGo, 0), ids.count - 1)
            guard ids.indices.contains(target), target != current else { continue }
            rowsToGo -= target - current
            selectedRowID = ids[target]
            pickedRow = true
            if rowsToGo == 0 { return }
        }
        // Nothing that way: the list stays where it was, without the empty days looked through.
        rowsToGo = 0
        guard selectedRowID == originID else { return }
        browser.restoreList(range)
        await browser.load(calendarIDs: selectedCalendarIDs, meetingHosts: meetingHosts, now: now)
    }

    /// The list was scrolled by hand to `day`: the title and the small month follow.
    func listScrolled(to day: Date) {
        if scrolledDay != day { scrolledDay = day }
    }

    /// The list is near an end: more days there. A selected row that goes is replaced by one of the day in view.
    /// Before the day it opened on only yesterday comes by itself, so that there is something to scroll up to: looking back is rare.
    func extendList(_ sign: Int, showing day: Date, byHand: Bool = true) async {
        guard isOpen, mode == .schedule, access.canRead, browser.isListLoaded, rowsToGo == 0 else { return }
        let isYesterday = !byHand && sign < 0
        // The list asks for days before only once it has a page after: without one the opening day could not stay at the top.
        if isYesterday, browser.listRange.lowerBound < browser.cursor.date { return }
        browser.extendList(sign, days: isYesterday ? 1 : nil)
        await browser.load(calendarIDs: selectedCalendarIDs, meetingHosts: meetingHosts, now: now)
        guard mode == .schedule, let selectedRowID, !navigableRows.contains(where: { $0.id == selectedRowID }),
              let row = Self.eventRows(of: dayPlan.days.filter { $0.date >= day }).first else { return }
        self.selectedRowID = row.id
        pickedRow = true
    }

    func needsNewScheduleWindow(at date: Date, calendar: Calendar) -> Bool {
        let range = Self.scheduleWindow(at: date, calendar: calendar)
        return loadingRange != range && loadedRange != range
    }

    private static func scheduleWindow(at date: Date, calendar: Calendar) -> Range<Date> {
        let start = calendar.startOfDay(for: date)
        return start..<ScheduleDates.day(SchedulePlanner.defaultDayCount, after: start, calendar: calendar)
    }

    func refresh(at date: Date = Date(), calendar: Calendar = .current) async {
        refreshSerial += 1
        let serial = refreshSerial
        let revision = storeRevision
        updateNow(date, calendar: calendar)
        isLoading = true
        let range = Self.scheduleWindow(at: date, calendar: calendar)
        loadingRange = range
        defer {
            if serial == refreshSerial {
                loadingRange = nil
                isLoading = false
            }
        }
        do {
            let data = try await service.load(from: range.lowerBound, to: range.upperBound,
                                              calendarIDs: selectedCalendarIDs, meetingHosts: meetingHosts)
            guard serial == refreshSerial, revision == storeRevision, !Task.isCancelled else { return }
            loadedRange = range
            if access != data.access { access = data.access }
            if calendars != data.calendars { calendars = data.calendars }
            if events != data.events {
                events = data.events
                // Also when no calendar change was reported: the views must not keep older copies of these.
                browser.invalidate()
            }
            if !access.canRead {
                browser.removeAll()
                dropExtras()
            }
            snapshotRange = data.access.canRead ? range : nil
            isSnapshotStale = false
            reconcileSelection()
            if loadError != nil { loadError = nil }
            if browser.searchError != nil { browser.endSearch() }
        } catch {
            guard serial == refreshSerial, revision == storeRevision,
                  !Task.isCancelled, !(error is CancellationError) else { return }
            let description = error.localizedDescription
            if loadError != description { loadError = description }
        }
    }

    func requestAccess() async {
        isLoading = true
        do {
            access = try await service.requestAccess()
            loadError = nil
            await refresh()
            if isOpen { await loadBrowse() }
        } catch {
            loadError = error.localizedDescription
            isLoading = false
        }
    }

    func calendarIsSelected(_ id: String) -> Bool {
        selectedCalendarIDs?.contains(id) ?? true
    }

    func reconcileSelection() {
        let rows = navigableRows
        guard !rows.isEmpty else {
            selectedRowID = nil
            return
        }
        let cursorDay = browser.cursor.date
        if let wantedEventID {
            if browser.isListLoaded { self.wantedEventID = nil }
            if let row = Self.eventRows(of: dayPlan.days.filter { $0.date == cursorDay }).first(where: { $0.event.id == wantedEventID }) {
                return select(row.id)
            }
        }
        if let selectedRowID, rows.contains(where: { $0.id == selectedRowID }) { return }
        pickedRow = false
        let isToday = browser.isToday(now)
        // The cursor day's first event; today the one going on or next. None when the day has none (left).
        let ofDay = Self.eventRows(of: dayPlan.days.filter { $0.date == cursorDay })
        selectedRowID = ofDay.first { !isToday || $0.event.isNext(at: now) }?.id
        // The list goes to it.
        if selectedRowID != nil { scrolledDay = nil }
    }

    /// People and notes for the details on screen, and only for them.
    func readExtras(for event: ScheduleEvent) async {
        if !mayShowExtras || openExtras?.eventID != event.id { dropExtras() }
        guard mayShowExtras else { return }
        let openings = openings
        let extras = await service.extras(for: event)
        guard mayShowExtras, openings == self.openings, !Task.isCancelled else { return }
        openExtras = extras.map {
            OpenExtras(eventID: event.id, people: $0.people, notes: $0.notes.map(ScheduleText.linked))
        }
    }

    var mayShowExtras: Bool { isOpen && browser.paneShown && !browser.eventsHidden }

    func dropExtras() { if openExtras != nil { openExtras = nil } }

    /// Leaving a day of the list: from the event whose details show, else from the day the small month marks, not from
    /// the day the list was opened on.
    func adoptMarkedDay() {
        let day = browser.paneShown && selectedEvent != nil ? listDay : markedDay
        guard mode == .schedule, day != browser.cursor.date else { return }
        browser.step(to: day)
    }

    /// The cursor moved in Schedule: the selection goes to the new day once its list loads.
    func dropListSelection() {
        pickedRow = false
        wantedEventID = nil
        rowsToGo = 0
        scrolledDay = nil
        if mode == .schedule { selectedRowID = nil }
    }
}
