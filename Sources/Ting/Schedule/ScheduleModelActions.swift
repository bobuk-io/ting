import Foundation
import TingCore

/// What the controller does after a key action.
enum ScheduleActionResult: Equatable {
    case handled
    /// The view now needs data: run `ScheduleModel.loadBrowse()`.
    case load
    case join
    /// ⌘O: the event or the day in Calendar.
    case open
}

extension ScheduleModel {
    var mode: ScheduleViewMode { browser.mode }

    /// The event ↩ joins and ⌘O opens, as the panel shows it: the selected row in Schedule, the focused event elsewhere.
    var joinTarget: ScheduleEvent? {
        mode == .schedule ? selectedEvent : browser.focusedEvent(now: now)
    }

    /// The same event as the calendar has it. With H `joinTarget` has no link to open; this one is for the controller
    /// alone, never for a view or a message.
    var actionTarget: ScheduleEvent? {
        mode == .schedule ? selectedOriginal : browser.focusedOriginal(now: now)
    }

    func apply(_ action: ScheduleKeyAction) -> ScheduleActionResult {
        // People and notes go at once with the details they were read for.
        defer { if !mayShowExtras { dropExtras() } }
        switch action {
        case .join:
            return .join
        // With H every other key works as usual, on "Busy" blocks. Not this one: Calendar would show the event.
        case .openEvent:
            return browser.eventsHidden ? .handled : .open
        case .doubleClickEvent:
            return apply(doubleClick == .join ? .join : .openEvent)
        case .toggleHidden:
            browser.toggleHidden()
            return .load
        case .scrollDetails(let pages):
            browser.scrollDetails(pages)
            return .handled
        case .stepBack:
            browser.stepBack()
            return .handled
        case .changeDayCount(let delta):
            browser.changeDayCount(delta)
            return .load
        case .slideDays(let days):
            browser.slideDays(days)
            return .load
        case .enterPane:
            let paneWasShown = browser.paneShown
            browser.enterPane(now: now)
            return browser.paneShown != paneWasShown ? .load : .handled
        case .moveEvent(let delta) where mode == .schedule:
            moveSelection(by: delta, over: .rows)
            return rowsToGo == 0 ? .handled : .load
        case .focusEvent(let delta) where mode == .schedule:
            moveSelection(by: delta, over: .events)
            return rowsToGo == 0 ? .handled : .load
        case .moveEvent(let delta):
            browser.stepEvent(delta, now: now)
            return .handled
        case .jumpInDay(let sign):
            browser.jumpInDay(sign, now: now)
            return .handled
        case .moveEventDay(let sign):
            browser.stepEventDay(sign, now: now)
            return .load
        case .focusEvent(let delta):
            browser.focusEvent(delta, now: now)
            return .handled
        case .togglePane:
            let paneWasShown = browser.paneShown
            browser.togglePane(now: now)
            return browser.paneShown != paneWasShown ? .load : .handled
        case .ignore:
            return .handled
        case .toggleDetails:
            let paneWasShown = browser.paneShown
            browser.toggleDetails()
            return browser.paneShown != paneWasShown ? .load : .handled
        case .showDetails:
            guard !browser.paneShown else { return .handled }
            browser.showDetails()
            return .load
        case .switchMode(let mode):
            // The key of the view on screen keeps the day and the selection; the view is still the one to come back to.
            guard mode != self.mode else {
                browser.switchMode(mode)
                return .handled
            }
            adoptMarkedDay()
            browser.switchMode(mode)
            dropListSelection()
            return .load
        case .move(let step):
            adoptMarkedDay()
            browser.move(step)
            dropListSelection()
            return .load
        case .show(let day):
            browser.show(day)
            dropListSelection()
            return .load
        case .today:
            browser.goToToday(now)
            dropListSelection()
            startGrid()
            return .load
        }
    }

    /// Loads what the current view draws, then keeps the Schedule selection on a listed row.
    func loadBrowse() async {
        guard access.canRead else { return }
        await browser.load(calendarIDs: selectedCalendarIDs, meetingHosts: meetingHosts, now: now)
        // The key that cancelled this load brings its own.
        guard !Task.isCancelled else { return }
        if mode == .schedule { await finishSelectionMove() }
        reconcileSelection()
    }
}
