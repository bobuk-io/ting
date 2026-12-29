// The actions of Ting's panels (#99): what each panel and its selected item can do, with the key
// that does it. The footer keeps the main action and the way out; the actions menu (the gear and
// ⌘K) lists the rest with their keys, then Settings… for the panel's own page.
import Foundation

/// A Ting panel with an actions menu. Micro-app panels have none.
public enum PanelKind: String, CaseIterable, Sendable {
    case selecta, launcha, clipbawd, schedule, chatta, emojja, lingva, windowSwitch

    public var title: String {
        switch self {
        case .selecta: "selecta"
        case .launcha: "launcha"
        case .clipbawd: "Clipbawd"
        case .schedule: "My Schedule"
        case .chatta: "Chatta"
        case .emojja: "Emojja"
        case .lingva: "Lingva"
        case .windowSwitch: "Switch Window"
        }
    }

    /// The page that the menu's Settings… and ⌘, open.
    public var settingsPage: SettingsPage {
        switch self {
        case .selecta: .bindings
        case .launcha: .activation
        case .clipbawd: .clipbawd
        case .schedule: .schedule
        case .chatta: .chatta
        case .emojja: .emojja
        case .lingva: .lingva
        case .windowSwitch: .windows
        }
    }
}

/// What an action does; the panel maps it to the handler its key calls.
public enum PanelActionID: String, Hashable, Sendable {
    case open, joinMeeting, openEvent, jumpTop, jumpBottom, back
    case reveal, jumpToFiles, editShortcut
    case paste, pasteAlternate, pasteKeepOpen, copy, remove, forget, previousGroup, nextGroup
    case join, refresh, toggleTitles, today, enterDay, previousPeriod, nextPeriod
    case jumpUp, jumpDown, moreDays, fewerDays
    case send, previousPrompt, newChat, stop
    case switchWindow, previousRow, nextRow
    case translateAsTyped, takeSuggestion, learn, lookUp, toggleDetails, scrollDetailsUp, scrollDetailsDown
    case close
}

/// One action of a panel: its menu title, its key and its footer word.
public struct PanelAction: Equatable, Sendable, Identifiable {
    /// Where the action shows.
    public enum Role: Sendable, Equatable {
        /// ↩ or the configured send key, and selecta's event keys: the footer and the menu.
        case primary
        /// Every other key: only the menu.
        case secondary
        /// Only the footer, which has room for all of them and dims those that do nothing now: My Schedule.
        case footer
        /// Esc: only the footer. In the menu Esc closes the menu.
        case exit
    }

    /// Acts on the selected row or on the whole panel; the menu puts a line between the two.
    public enum Scope: Sendable, Equatable { case selection, panel }

    public let id: PanelActionID
    /// The menu title: `Show in Finder`.
    public let title: String
    /// The key as the panel takes it: `⌘↩`, `⇧⌘⌫`, `esc`, or a configured shortcut.
    public let keys: String
    /// The footer word, in lowercase: `reveal`.
    public let label: String
    /// For VoiceOver and tooltips when the footer word is not clear.
    public let spoken: String?
    public let role: Role
    public let scope: Scope
    /// False when the key does nothing now (no selection, nothing to reveal); the menu shows it dimmed.
    public let isEnabled: Bool

    public init(_ id: PanelActionID, title: String, keys: String, label: String, spoken: String? = nil,
                role: Role = .secondary, scope: Scope = .selection, isEnabled: Bool = true) {
        self.id = id
        self.title = title
        self.keys = keys
        self.label = label
        self.spoken = spoken
        self.role = role
        self.scope = scope
        self.isEnabled = isEnabled
    }

    public var inFooter: Bool { role != .secondary }
    public var inMenu: Bool { role != .exit && role != .footer }
}

/// Each panel's actions from its state, and the footer and menu chosen from them.
public enum PanelActions {
    /// The shortcut that opens the actions menu: exactly ⌘K, by the Latin layout.
    public static let menuKeys = "⌘K"
    /// The gear's label and tooltip.
    public static let gearLabel = "Actions"
    public static let gearHelp = "Actions · ⌘K"
    /// The menu's Settings… entry, and its key.
    public static let settingsTitle = "Settings…"
    public static let settingsKeys = "⌘,"

    /// The footer: the main action and the way out, in the panel's order.
    public static func footer(_ actions: [PanelAction]) -> [PanelAction] { actions.filter(\.inFooter) }

    /// The menu's own part: every action but Esc's, selected-row actions first.
    public static func menu(_ actions: [PanelAction]) -> [PanelAction] {
        let shown = actions.filter(\.inMenu)
        return shown.filter { $0.scope == .selection } + shown.filter { $0.scope == .panel }
    }

    /// True for exactly ⌘K: launcha's ⇧⌘K stays the row shortcut, ⌥⌘K and ⌃⌘K are not it.
    public static func isMenuShortcut(latin: String?, command: Bool, shift: Bool, option: Bool, control: Bool) -> Bool {
        latin == "k" && command && !shift && !option && !control
    }

    // MARK: selecta

    public struct SelectaState: Equatable, Sendable {
        public enum Selected: Equatable, Sendable {
            case none
            case binding
            /// A calendar event; `canJoin` when it has a meeting to join now.
            case event(canJoin: Bool)
            /// A locked widget row and what ↩ does to it: `approve`, `allow`, `reload`.
            case widget(String)
        }

        public var selected: Selected
        /// The menu has a binding of the Return key, which ↩ runs whatever is selected.
        public var hasReturnBinding: Bool
        public var joinKeys: String
        public var openEventKeys: String
        /// Where that opens the event (a setting).
        public var openEventTarget: ScheduleOpenTarget
        /// `calendar` or `widgets` while that section shows, else nil.
        public var section: String?
        public var sectionAtTop: Bool
        public var hasBindings: Bool
        public var inGroup: Bool

        public init(selected: Selected = .none, hasReturnBinding: Bool = false, joinKeys: String = "", openEventKeys: String = "",
                    openEventTarget: ScheduleOpenTarget = .mySchedule,
                    section: String? = nil, sectionAtTop: Bool = false, hasBindings: Bool = true, inGroup: Bool = false) {
            self.selected = selected
            self.hasReturnBinding = hasReturnBinding
            self.joinKeys = joinKeys
            self.openEventKeys = openEventKeys
            self.openEventTarget = openEventTarget
            self.section = section
            self.sectionAtTop = sectionAtTop
            self.hasBindings = hasBindings
            self.inGroup = inGroup
        }
    }

    public static func selecta(_ state: SelectaState) -> [PanelAction] {
        var actions: [PanelAction] = []
        switch state.selected {
        case .event(let canJoin):
            if canJoin {
                actions.append(.init(.joinMeeting, title: "Join Meeting", keys: state.joinKeys, label: "join",
                                     spoken: "join the meeting", role: .primary))
            }
            // The place, not "open": My Schedule's own ⌘O always goes to Calendar.
            let place = state.openEventTarget.title
            actions.append(.init(.openEvent, title: "Open in \(place)", keys: state.openEventKeys, label: place.lowercased(),
                                 spoken: "open the event in \(place)", role: .primary))
        case .widget(let verb):
            actions.append(.init(.open, title: "\(verb.prefix(1).uppercased())\(verb.dropFirst()) Widget", keys: "↩",
                                 label: verb, spoken: "\(verb) the widget", role: .primary))
        case .binding, .none:
            actions.append(.init(.open, title: "Open", keys: "↩", label: "open", role: .primary,
                                 isEnabled: state.selected == .binding || state.hasReturnBinding))
        }
        if let section = state.section {
            let top = state.sectionAtTop ? section : "bindings"
            let bottom = state.sectionAtTop ? "bindings" : section
            if state.sectionAtTop || state.hasBindings {
                actions.append(.init(.jumpTop, title: "Jump to \(top.capitalized)", keys: "⌘↑", label: top,
                                     spoken: "jump to \(top)", scope: .panel))
            }
            if !state.sectionAtTop || state.hasBindings {
                actions.append(.init(.jumpBottom, title: "Jump to \(bottom.capitalized)", keys: "⌘↓", label: bottom,
                                     spoken: "jump to \(bottom)", scope: .panel))
            }
        }
        if state.inGroup {
            actions.append(.init(.back, title: "Back", keys: "←", label: "back", spoken: "one level up", scope: .panel))
        }
        actions.append(.init(.close, title: "Close", keys: "esc", label: "close", role: .exit, scope: .panel))
        return actions
    }

    // MARK: launcha

    public struct LaunchaState: Equatable, Sendable {
        /// What ↩ does to the selected result; nil without one.
        public var returnAction: LaunchaReturnAction?
        public var canReveal: Bool
        public var canJumpToFiles: Bool
        public var canEditShortcut: Bool

        public init(returnAction: LaunchaReturnAction? = nil, canReveal: Bool = false, canJumpToFiles: Bool = false, canEditShortcut: Bool = false) {
            self.returnAction = returnAction
            self.canReveal = canReveal
            self.canJumpToFiles = canJumpToFiles
            self.canEditShortcut = canEditShortcut
        }
    }

    /// Without a selected result there is no ↩ at all: a dimmed one would still have to name an action.
    public static func launcha(_ state: LaunchaState) -> [PanelAction] {
        let primary = state.returnAction.map {
            PanelAction(.open, title: $0.title, keys: LaunchaReturnAction.keys, label: $0.label, spoken: $0.spoken, role: .primary)
        }
        return (primary.map { [$0] } ?? []) + [
         .init(.reveal, title: "Show in Finder", keys: "⌘↩", label: "reveal", spoken: "show in Finder",
               isEnabled: state.canReveal),
         .init(.editShortcut, title: "Set Global Shortcut…", keys: "⌘⇧K", label: "shortcut", spoken: "set global shortcut",
               isEnabled: state.canEditShortcut),
         .init(.jumpToFiles, title: "Jump to Files", keys: "⌘↓", label: "files", spoken: "jump to files",
               scope: .panel, isEnabled: state.canJumpToFiles),
         .init(.close, title: "Close", keys: "esc", label: "pull up", spoken: "close", role: .exit, scope: .panel)]
    }

    // MARK: Clipbawd

    public struct ClipbawdState: Equatable, Sendable {
        public var hasSelection: Bool
        /// `clipbawd.pastePlainText`: ↩ pastes plain text and ⇧↩ the item whole.
        public var pastePlainText: Bool

        public init(hasSelection: Bool = false, pastePlainText: Bool = false) {
            self.hasSelection = hasSelection
            self.pastePlainText = pastePlainText
        }
    }

    public static func clipbawd(_ state: ClipbawdState) -> [PanelAction] {
        let plain = state.pastePlainText
        let some = state.hasSelection
        return [
            .init(.paste, title: plain ? "Paste as Plain Text" : "Paste", keys: "↩", label: plain ? "plain" : "paste",
                  spoken: plain ? "paste as plain text" : "paste", role: .primary, isEnabled: some),
            .init(.pasteAlternate, title: plain ? "Paste with Formatting" : "Paste as Plain Text", keys: "⇧↩",
                  label: plain ? "rich" : "plain", spoken: plain ? "paste with formatting" : "paste as plain text", isEnabled: some),
            .init(.copy, title: plain ? "Copy as Plain Text" : "Copy", keys: "⌘↩", label: "copy", isEnabled: some),
            .init(.remove, title: "Remove from History", keys: "⇧⌘⌫", label: "remove", isEnabled: some),
            .init(.close, title: "Close", keys: "esc", label: "close", role: .exit, scope: .panel),
        ]
    }

    // MARK: My Schedule

    /// What is selected in Day, Week and the day pane of Month and Year, for ⌘↑ and ⌘↓: nothing on a day without events, the whole day, an all-day
    /// event above the timed ones, the first timed event, or a later one.
    public enum ScheduleDayPlace: Sendable { case noEvents, day, allDay, first, later }

    public struct ScheduleState: Equatable, Sendable {
        public var mode: ScheduleViewMode
        /// Day's columns.
        public var dayCount: Int
        /// The selected event has a link to Calendar.
        public var canOpen: Bool
        /// The selected event has a meeting link.
        public var canJoin: Bool
        /// On a day of Month or Year ↩ goes to its events.
        public var entersDay: Bool
        /// False on a day known to have none.
        public var canEnterDay: Bool
        public var detailsShown: Bool
        public var titlesHidden: Bool
        public var dayPlace: ScheduleDayPlace
        /// The day pane of Month and Year is on its first event.
        public var atListTop: Bool

        public init(mode: ScheduleViewMode = .schedule, dayCount: Int = 1, canOpen: Bool = false, canJoin: Bool = false,
                    entersDay: Bool = false, canEnterDay: Bool = true, detailsShown: Bool = false, titlesHidden: Bool = false,
                    dayPlace: ScheduleDayPlace = .noEvents, atListTop: Bool = false) {
            self.mode = mode
            self.dayCount = dayCount
            self.canOpen = canOpen
            self.canJoin = canJoin
            self.entersDay = entersDay
            self.canEnterDay = canEnterDay
            self.detailsShown = detailsShown
            self.titlesHidden = titlesHidden
            self.dayPlace = dayPlace
            self.atListTop = atListTop
        }
    }

    /// Unlike other panels, the footer has what acts on the event and the day, and leaves Close to the menu.
    /// The menu lists only what the panel does not show: not the footer's actions, nor the views, which have their tabs.
    public static func schedule(_ state: ScheduleState) -> [PanelAction] {
        let place = state.dayPlace
        let inGrid = state.mode == .day || state.mode == .week
        let toFirst = place == .later || !inGrid
        // Month and Year have them only in the day pane; in their grids the keys move the weeks.
        let jumps: [PanelAction] = !inGrid && place == .noEvents ? [] : [
            .init(.jumpUp, title: toFirst ? "First Event" : "Whole Day", keys: "⌘↑", label: toFirst ? "first event" : "whole day",
                  scope: .panel, isEnabled: place != .noEvents && place != .day && !state.atListTop),
            .init(.jumpDown, title: place == .first || place == .later ? "Last Event" : "First Event", keys: "⌘↓",
                  label: place == .first || place == .later ? "last event" : "first event", scope: .panel, isEnabled: place != .noEvents),
        ]
        let days: [PanelAction] = state.mode != .day ? [] : [
            .init(.moreDays, title: "More Days", keys: "+", label: "more days", scope: .panel,
                  isEnabled: ScheduleDates.dayCounts.contains(state.dayCount + 1)),
            .init(.fewerDays, title: "Fewer Days", keys: "−", label: "fewer days", scope: .panel,
                  isEnabled: ScheduleDates.dayCounts.contains(state.dayCount - 1)),
        ]
        return [.init(.openEvent, title: "Open in Calendar", keys: "⌘O", label: "calendar", spoken: "open in Calendar", role: .footer,
                      isEnabled: state.canOpen),
                .init(.toggleDetails, title: state.detailsShown ? "Hide Details" : "Show Details", keys: "space",
                      label: state.detailsShown ? "hide details" : "details", role: .footer),
                state.entersDay
                    ? .init(.enterDay, title: "Go to Events", keys: "↩", label: "events", spoken: "go to the events of the day",
                            role: .footer, isEnabled: state.canEnterDay)
                    : .init(.join, title: "Join Meeting", keys: "↩", label: "join", spoken: "join the selected meeting", role: .footer,
                            isEnabled: state.canJoin),
                .init(.today, title: "Today", keys: "T", label: "today", role: .footer, scope: .panel),
                .init(.toggleTitles, title: state.titlesHidden ? "Show Event Titles" : "Hide Event Titles", keys: "H",
                      label: state.titlesHidden ? "show titles" : "hide titles", role: .footer, scope: .panel),
                .init(.previousPeriod, title: "Previous", keys: "⌘←", label: "previous", scope: .panel),
                .init(.nextPeriod, title: "Next", keys: "⌘→", label: "next", scope: .panel)]
            + jumps + days
            + [.init(.refresh, title: "Refresh", keys: "⌘R", label: "refresh", scope: .panel),
               .init(.close, title: "Close", keys: "⌘W", label: "close", scope: .panel)]
    }

    // MARK: Chatta

    public struct ChattaState: Equatable, Sendable {
        /// The configured send key: `⌘↩` or `↩`.
        public var sendKeys: String
        public var canSend: Bool
        /// An earlier prompt to recall.
        public var hasHistory: Bool

        public init(sendKeys: String = "⌘↩", canSend: Bool = false, hasHistory: Bool = false) {
            self.sendKeys = sendKeys
            self.canSend = canSend
            self.hasHistory = hasHistory
        }
    }

    public static func chatta(_ state: ChattaState) -> [PanelAction] {
        [.init(.send, title: "Send", keys: state.sendKeys, label: "send", role: .primary, scope: .panel, isEnabled: state.canSend),
         .init(.previousPrompt, title: "Previous Prompt", keys: "↑", label: "history", spoken: "recall the previous prompt",
               scope: .panel, isEnabled: state.hasHistory),
         .init(.newChat, title: "New Chat", keys: "⌘N", label: "new chat", scope: .panel),
         .init(.stop, title: "Stop", keys: "esc", label: "stop", role: .exit, scope: .panel)]
    }

    // MARK: Emojja

    public struct EmojjaState: Equatable, Sendable {
        public var hasSelection: Bool
        /// The selected item is recently used, so ⇧⌘⌫ can forget it.
        public var canForget: Bool

        public init(hasSelection: Bool = false, canForget: Bool = false) {
            self.hasSelection = hasSelection
            self.canForget = canForget
        }
    }

    public static func emojja(_ state: EmojjaState) -> [PanelAction] {
        let some = state.hasSelection
        return [
            .init(.paste, title: "Paste", keys: "↩", label: "paste", role: .primary, isEnabled: some),
            .init(.pasteKeepOpen, title: "Paste and Keep Open", keys: "⌥↩", label: "paste, stay",
                  spoken: "paste and keep Emojja open", isEnabled: some),
            .init(.copy, title: "Copy", keys: "⌘↩", label: "copy", isEnabled: some),
            .init(.forget, title: "Forget as Recently Used", keys: "⇧⌘⌫", label: "forget", spoken: "forget as recently used",
                  isEnabled: some && state.canForget),
            .init(.previousGroup, title: "Previous Group", keys: "⌘←", label: "group", spoken: "previous group",
                  scope: .panel, isEnabled: some),
            .init(.nextGroup, title: "Next Group", keys: "⌘→", label: "group", spoken: "next group",
                  scope: .panel, isEnabled: some),
            .init(.close, title: "Close", keys: "esc", label: "close", role: .exit, scope: .panel),
        ]
    }

    // MARK: Lingva

    public struct LingvaState: Equatable, Sendable {
        /// The selected row has text to copy or paste.
        public var hasText: Bool
        /// A layout fix or a correction for ⇥, and its word.
        public var suggestion: String?
        public var learnEnabled: Bool
        public var canLearn: Bool
        public var canLookUp: Bool
        public var detailsShown: Bool

        public init(hasText: Bool = false, suggestion: String? = nil, learnEnabled: Bool = false,
                    canLearn: Bool = false, canLookUp: Bool = false, detailsShown: Bool = true) {
            self.hasText = hasText
            self.suggestion = suggestion
            self.learnEnabled = learnEnabled
            self.canLearn = canLearn
            self.canLookUp = canLookUp
            self.detailsShown = detailsShown
        }
    }

    public static func lingva(_ state: LingvaState) -> [PanelAction] {
        // ↩ pastes and ⌘↩ copies, as in the other panels. Copy, learn and the dictionary show in the footer too.
        var list = [PanelAction(.paste, title: "Paste", keys: "↩", label: "paste", role: .primary, isEnabled: state.hasText),
                    PanelAction(.copy, title: "Copy", keys: "⌘↩", label: "copy", role: .primary, isEnabled: state.hasText)]
        if let suggestion = state.suggestion {
            list.append(.init(.takeSuggestion, title: "Take \(suggestion)", keys: "⇥", label: "take",
                              spoken: "take the \(suggestion)", role: .primary))
        }
        if state.learnEnabled {
            list.append(.init(.learn, title: "Learn", keys: "⌘L", label: "learn", spoken: "add to or remove from the learn list",
                              role: .primary, isEnabled: state.canLearn))
        }
        list += [
            .init(.lookUp, title: "Look Up in Dictionary", keys: "⌘O", label: "dictionary", role: .primary,
                  isEnabled: state.canLookUp),
            .init(.translateAsTyped, title: "Translate as Typed", keys: "⌥↩", label: "as typed",
                  spoken: "translate as typed, without fixes", scope: .panel),
            .init(.toggleDetails, title: state.detailsShown ? "Hide Details" : "Show Details", keys: "⌘D", label: "details",
                  scope: .panel),
            .init(.scrollDetailsUp, title: "Scroll Details Up", keys: "⌘↑", label: "scroll", spoken: "scroll details up",
                  scope: .panel, isEnabled: state.detailsShown),
            .init(.scrollDetailsDown, title: "Scroll Details Down", keys: "⌘↓", label: "scroll", spoken: "scroll details down",
                  scope: .panel, isEnabled: state.detailsShown),
            .init(.close, title: "Close", keys: "esc", label: "close", role: .exit, scope: .panel),
        ]
        return list
    }

    // MARK: Switch Window

    public struct WindowSwitchState: Equatable, Sendable {
        public var hasSelection: Bool
        public var rowCount: Int

        public init(hasSelection: Bool = false, rowCount: Int = 0) {
            self.hasSelection = hasSelection
            self.rowCount = rowCount
        }
    }

    public static func windowSwitch(_ state: WindowSwitchState) -> [PanelAction] {
        [.init(.switchWindow, title: "Switch to Window", keys: "↩", label: "switch", role: .primary, isEnabled: state.hasSelection),
         .init(.previousRow, title: "Previous Window", keys: "↑", label: "previous", scope: .panel, isEnabled: state.rowCount > 0),
         .init(.nextRow, title: "Next Window", keys: "↓", label: "next", scope: .panel, isEnabled: state.rowCount > 0),
         .init(.close, title: "Close", keys: "esc", label: "close", role: .exit, scope: .panel)]
    }
}
