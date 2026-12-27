import BobukCore
import Foundation

/// What a key does in the schedule panel.
public enum ScheduleKeyAction: Equatable, Sendable {
    case switchMode(ScheduleViewMode)
    case move(ScheduleStep)
    /// A click on a day.
    case show(Date)
    /// ↑ ↓: the next or previous event, in Schedule on into the days after or before. There a day's all-day events are
    /// one row: its first one stands for them.
    case moveEvent(Int)
    /// ⌘↓ (1) and ⌘↑ (-1) in Day and Week: between the whole day, with no event selected, its first timed event and its
    /// last event. An all-day event is before the first timed one.
    /// Also in the day's list of Month and Year, where ⌘↑ stops at the first event.
    case jumpInDay(Int)
    /// ← → with an event focused in Day and Week: the event beside it, else the closest one of the next or previous day
    /// with one.
    case moveEventDay(Int)
    /// Tab and ⇧Tab: next or previous event of the cursor day in Day and Week. In Schedule, with ← → too, the next or
    /// previous of all events.
    case focusEvent(Int)
    /// Tab and ⇧Tab in Month and Year: keys move between the grid and the day pane.
    case togglePane
    /// A key that does nothing in this state; taken so it does not beep.
    case ignore
    /// Space: the right pane, with the focused event or the cursor day.
    case toggleDetails
    /// A double-click on an event: Calendar or its meeting, as `ScheduleSettings.doubleClick` says.
    case doubleClickEvent
    /// A double-click on a day of Month: the pane opens, or stays open.
    case showDetails
    /// ⇟ ⇞ with the pane open: its details a page down or up.
    case scrollDetails(Int)
    /// Esc before it closes the panel: the pane, then the focused event.
    case stepBack
    /// + and − in Day: more or fewer days side by side.
    case changeDayCount(Int)
    /// A sideways scroll in Day: the days slide under the cursor.
    case slideDays(Int)
    case today
    case join
    /// ↩ in the Month and Year grids: the keys go to the day pane, on the cursor day's first event.
    case enterPane
    /// ⌘O: the focused event in Calendar.
    case openEvent
    /// H: hides every event, for sharing the screen.
    case toggleHidden
}

/// Modifier keys, free of AppKit so the mapping stays testable.
public struct ScheduleKeyModifiers: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let command = ScheduleKeyModifiers(rawValue: 1 << 0)
    public static let shift = ScheduleKeyModifiers(rawValue: 1 << 1)
    public static let option = ScheduleKeyModifiers(rawValue: 1 << 2)
    public static let control = ScheduleKeyModifiers(rawValue: 1 << 3)
}

public enum ScheduleKeys {
    /// `latin` is the key's letter on a Latin layout (`KeyTranslator.latin`), so S D W M Y T work on any layout.
    /// Returns nil for keys the panel passes on (⌘R, ⌘, ⌘K, and Esc with nothing to step back from).
    /// Without `eventIsPicked` the focused event is only the one the panel opened on: Esc does not stop at it.
    /// ← → move a day (in Schedule to every event in turn), ⌘← ⌘→ the view's period.
    public static func action(keyCode: UInt16, latin: String?, modifiers: ScheduleKeyModifiers, composing: Bool,
                              mode: ScheduleViewMode, dayCount: Int = 1, paneShown: Bool = false,
                              paneFocused: Bool = false, hasFocusedEvent: Bool,
                              eventIsPicked: Bool = true) -> ScheduleKeyAction? {
        guard !composing else { return nil }
        // In Month and Year with the day pane focused, ↑↓ and ⌘↑ ⌘↓ move between the day's events, and ← → do nothing.
        let inPane = paneFocused && (mode == .month || mode == .year)
        let onEvent = hasFocusedEvent && (mode == .day || mode == .week)
        switch keyCode {
        case VirtualKey.left, VirtualKey.right:
            let sign = keyCode == VirtualKey.left ? -1 : 1
            let step: ScheduleStep
            switch modifiers {
            case [] where mode == .schedule: return .focusEvent(sign)
            case [] where onEvent: return .moveEventDay(sign)
            case []: step = .day(sign)
            case .command: step = period(mode: mode, sign: sign, dayCount: dayCount)
            default: return nil
            }
            return inPane && modifiers.isEmpty ? .ignore : .move(step)
        case VirtualKey.up, VirtualKey.down:
            let sign = keyCode == VirtualKey.up ? -1 : 1
            if modifiers == .command {
                // Where the days run down, as ⌘← ⌘→; Day, Week and the day pane have a day's events there.
                return mode == .day || mode == .week || inPane ? .jumpInDay(sign) : .move(period(mode: mode, sign: sign, dayCount: dayCount))
            }
            guard modifiers.isEmpty else { return nil }
            return !(mode == .month || mode == .year) || inPane ? .moveEvent(sign) : .move(.week(sign))
        case VirtualKey.pageUp, VirtualKey.pageDown:
            let sign = keyCode == VirtualKey.pageUp ? -1 : 1
            guard modifiers.isEmpty else { return nil }
            if paneShown { return .scrollDetails(sign) }
            return mode == .schedule ? .moveEvent(8 * sign) : nil
        case VirtualKey.escape:
            return modifiers.isEmpty && (paneShown || inPane || (onEvent && eventIsPicked)) ? .stepBack : nil
        case VirtualKey.tab:
            if mode == .month || mode == .year { return modifiers.isSubset(of: .shift) ? .togglePane : nil }
            switch modifiers {
            case []: return .focusEvent(1)
            case .shift: return .focusEvent(-1)
            default: return nil
            }
        case VirtualKey.space:
            return modifiers.isEmpty ? .toggleDetails : nil
        case _ where VirtualKey.isReturn(keyCode):
            guard modifiers.isEmpty else { return nil }
            if inPane && !hasFocusedEvent { return .ignore }
            return returnAction(mode: mode, hasFocusedEvent: hasFocusedEvent)
        default:
            guard let latin = latin?.lowercased() else { return nil }
            if modifiers == .command { return commandLetter(latin) }
            // "+" is ⇧= on many layouts and a key of its own on others.
            if modifiers.isSubset(of: .shift), ["+", "=", "-"].contains(latin) {
                return mode == .day ? .changeDayCount(latin == "-" ? -1 : 1) : .ignore
            }
            guard modifiers.isEmpty else { return nil }
            switch latin {
            case "t": return .today
            case "h": return .toggleHidden
            default: return ScheduleViewMode(rawValue: latin).map(ScheduleKeyAction.switchMode)
            }
        }
    }

    /// Calendar.app's ⌘T and ⌘1-4 (Day to Year), ⌘5 for Schedule, and ⌘O.
    private static func commandLetter(_ latin: String) -> ScheduleKeyAction? {
        switch latin {
        case "t": return .today
        case "o": return .openEvent
        case "1": return .switchMode(.day)
        case "2": return .switchMode(.week)
        case "3": return .switchMode(.month)
        case "4": return .switchMode(.year)
        case "5": return .switchMode(.schedule)
        default: return nil
        }
    }

    /// ⌘←→: the previous or next screen: a day in Schedule, the days Day shows, a week, four weeks in Month, a year.
    public static func period(mode: ScheduleViewMode, sign: Int, dayCount: Int = 1) -> ScheduleStep {
        switch mode {
        case .schedule: .day(sign)
        case .day: .day(sign * dayCount)
        case .week: .week(sign)
        case .month: .week(4 * sign)
        case .year: .year(sign)
        }
    }

    /// ↩ joins the chosen event; in the Month and Year grids it moves the keys to the day pane.
    private static func returnAction(mode: ScheduleViewMode, hasFocusedEvent: Bool) -> ScheduleKeyAction {
        switch mode {
        case .schedule, .day, .week: .join
        case .month, .year: hasFocusedEvent ? .join : .enterPane
        }
    }
}
