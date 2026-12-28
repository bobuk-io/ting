import Foundation
import Testing
@testable import TingCore

@Suite struct ScheduleKeysTests {
    private func action(_ keyCode: UInt16, _ modifiers: ScheduleKeyModifiers = [], latin: String? = nil,
                        mode: ScheduleViewMode = .month, pane: Bool = false, focused: Bool = false,
                        shown: Bool = false, days: Int = 1, composing: Bool = false) -> ScheduleKeyAction? {
        ScheduleKeys.action(keyCode: keyCode, latin: latin, modifiers: modifiers, composing: composing,
                            mode: mode, dayCount: days, paneShown: shown, paneFocused: pane, hasFocusedEvent: focused)
    }

    private let letterKey: UInt16 = 2 // any non-special key code; the letter comes from `latin`

    @Test func lettersSwitchModesAndGoToToday() {
        #expect(action(letterKey, latin: "s") == .switchMode(.schedule))
        #expect(action(letterKey, latin: "d") == .switchMode(.day))
        #expect(action(letterKey, latin: "w") == .switchMode(.week))
        #expect(action(letterKey, latin: "M") == .switchMode(.month))
        #expect(action(letterKey, latin: "y") == .switchMode(.year))
        #expect(action(letterKey, latin: "t") == .today)
        #expect(action(letterKey, latin: "h") == .toggleHidden)
        #expect(action(letterKey, latin: "a", mode: .week) == nil)
        #expect(action(letterKey, latin: "x") == nil)
        #expect(action(letterKey, latin: nil) == nil)
    }

    @Test func lettersWithModifiersPassThrough() {
        #expect(action(letterKey, .command, latin: "r") == nil)
        #expect(action(letterKey, .command, latin: "d") == nil)
        #expect(action(letterKey, .command, latin: "k") == nil)
        #expect(action(letterKey, .shift, latin: "y") == nil)
        #expect(action(letterKey, .control, latin: "t") == nil)
    }

    @Test func commandLettersFollowCalendarApp() {
        #expect(action(letterKey, .command, latin: "t") == .today)
        #expect(action(letterKey, .command, latin: "o") == .openEvent)
        #expect(action(letterKey, .command, latin: "1") == .switchMode(.day))
        #expect(action(letterKey, .command, latin: "2") == .switchMode(.week))
        #expect(action(letterKey, .command, latin: "3") == .switchMode(.month))
        #expect(action(letterKey, .command, latin: "4") == .switchMode(.year))
        #expect(action(letterKey, .command, latin: "5") == .switchMode(.schedule))
        #expect(action(letterKey, .command, latin: "6") == nil)
    }

    @Test func commandArrowsMoveByTheViewsPeriod() {
        #expect(action(VirtualKey.left, [.command], mode: .day) == .move(.day(-1)))
        #expect(action(VirtualKey.right, [.command], mode: .day, days: 5) == .move(.day(5)))
        #expect(action(VirtualKey.right, [.command], mode: .week) == .move(.week(1)))
        #expect(action(VirtualKey.left, [.command], mode: .month) == .move(.week(-4)))
        #expect(action(VirtualKey.right, [.command], mode: .year) == .move(.year(1)))
        #expect(action(VirtualKey.right, [.command], mode: .schedule) == .move(.day(1)))
    }

    @Test func commandUpAndDownJumpInTheDay() {
        for mode in [ScheduleViewMode.day, .week] {
            #expect(action(VirtualKey.up, .command, mode: mode) == .jumpInDay(-1))
            #expect(action(VirtualKey.down, .command, mode: mode) == .jumpInDay(1))
        }
    }

    @Test func escapeDoesNotStopAtTheEventThePanelOpenedOn() {
        func key(_ code: UInt16, picked: Bool) -> ScheduleKeyAction? {
            ScheduleKeys.action(keyCode: code, latin: nil, modifiers: [], composing: false, mode: .week,
                                hasFocusedEvent: true, eventIsPicked: picked)
        }
        #expect(key(VirtualKey.escape, picked: false) == nil && key(VirtualKey.escape, picked: true) == .stepBack)
        #expect(key(VirtualKey.left, picked: false) == .moveEventDay(-1))
    }

    @Test func plainHorizontalArrowsMoveADayOrInScheduleAnEvent() {
        for mode in ScheduleViewMode.allCases {
            #expect(action(VirtualKey.left, mode: mode) == (mode == .schedule ? .focusEvent(-1) : .move(.day(-1))))
            #expect(action(VirtualKey.right, mode: mode) == (mode == .schedule ? .focusEvent(1) : .move(.day(1))))
            #expect(action(VirtualKey.left, [.option], mode: mode) == nil)
            #expect(action(VirtualKey.right, [.option], mode: mode) == nil)
            #expect(action(VirtualKey.left, [.shift], mode: mode) == nil)
            #expect(action(VirtualKey.right, [.shift], mode: mode) == nil)
            #expect(action(VirtualKey.right, [.command, .shift], mode: mode) == nil)
            #expect(action(VirtualKey.right, [.option, .shift], mode: mode) == nil)
        }
    }

    @Test func verticalArrowsMoveEventsInDayAndWeekAndWeeksInGrids() {
        #expect(action(VirtualKey.up, mode: .day) == .moveEvent(-1))
        #expect(action(VirtualKey.down, mode: .week) == .moveEvent(1))
        #expect(action(VirtualKey.up, mode: .month) == .move(.week(-1)))
        #expect(action(VirtualKey.down, mode: .year) == .move(.week(1)))
        for mode in [ScheduleViewMode.schedule, .month, .year] {
            #expect(action(VirtualKey.up, [.command], mode: mode) == action(VirtualKey.left, [.command], mode: mode))
            #expect(action(VirtualKey.down, [.command], mode: mode) == action(VirtualKey.right, [.command], mode: mode))
        }
    }

    @Test func horizontalArrowsFollowAFocusedEventInDayAndWeek() {
        #expect(action(VirtualKey.right, mode: .day, focused: true) == .moveEventDay(1))
        #expect(action(VirtualKey.left, mode: .week, focused: true) == .moveEventDay(-1))
        #expect(action(VirtualKey.right, [.command], mode: .week, focused: true) == .move(.week(1)))
        #expect(action(VirtualKey.right, mode: .schedule, focused: true) == .focusEvent(1))
    }

    @Test func plusAndMinusChangeTheDaysInDayOnly() {
        #expect(action(letterKey, latin: "=", mode: .day) == .changeDayCount(1))
        #expect(action(letterKey, .shift, latin: "=", mode: .day) == .changeDayCount(1))
        #expect(action(letterKey, latin: "+", mode: .day) == .changeDayCount(1))
        #expect(action(letterKey, latin: "-", mode: .day) == .changeDayCount(-1))
        #expect(action(letterKey, latin: "-", mode: .month) == .ignore)
        // ⌘+ and ⌘− stay the text size.
        #expect(action(letterKey, .command, latin: "=", mode: .day) == nil)
        #expect(action(letterKey, .command, latin: "-", mode: .day) == nil)
    }

    @Test func pageKeysScrollAnOpenPaneAndElseJumpEventsInSchedule() {
        #expect(action(VirtualKey.pageDown, mode: .week, shown: true) == .scrollDetails(1))
        #expect(action(VirtualKey.pageUp, mode: .schedule, shown: true) == .scrollDetails(-1))
        #expect(action(VirtualKey.pageDown, mode: .schedule) == .moveEvent(8))
        #expect(action(VirtualKey.pageUp, mode: .schedule) == .moveEvent(-8))
        #expect(action(VirtualKey.pageDown, mode: .day) == nil)
        #expect(action(VirtualKey.pageDown, mode: .month) == nil)
    }

    @Test func tabFocusesEventsAndSpaceTogglesDetails() {
        for mode in [ScheduleViewMode.schedule, .day, .week] {
            #expect(action(VirtualKey.tab, mode: mode) == .focusEvent(1))
            #expect(action(VirtualKey.tab, [.shift], mode: mode) == .focusEvent(-1))
        }
        for mode in [ScheduleViewMode.month, .year] {
            #expect(action(VirtualKey.tab, mode: mode) == .togglePane)
            #expect(action(VirtualKey.tab, [.shift], mode: mode, pane: true) == .togglePane)
        }
        for mode in ScheduleViewMode.allCases {
            #expect(action(VirtualKey.space, mode: mode) == .toggleDetails)
        }
        #expect(action(VirtualKey.tab, [.control]) == nil)
        #expect(action(VirtualKey.space, [.shift]) == nil)
    }

    @Test func inTheDayPaneOnlyVerticalArrowsMove() {
        for mode in [ScheduleViewMode.month, .year] {
            #expect(action(VirtualKey.down, mode: mode, pane: true) == .moveEvent(1))
            #expect(action(VirtualKey.up, mode: mode, pane: true) == .moveEvent(-1))
            #expect(action(VirtualKey.left, mode: mode, pane: true) == .ignore)
            #expect(action(VirtualKey.right, [.command], mode: mode, pane: true) == .move(ScheduleKeys.period(mode: mode, sign: 1)))
            #expect(action(VirtualKey.down, [.command], mode: mode, pane: true) == .jumpInDay(1))
            #expect(action(VirtualKey.up, [.command], mode: mode, pane: true) == .jumpInDay(-1))
            #expect(action(VirtualKey.returnKey, mode: mode, pane: true) == .ignore)
            #expect(action(VirtualKey.returnKey, mode: mode, pane: true, focused: true) == .join)
        }
        // Week has no pane: a leftover flag changes nothing.
        #expect(action(VirtualKey.left, mode: .week, pane: true) == .move(.day(-1)))
    }

    @Test func returnEntersThePaneOrJoins() {
        #expect(action(VirtualKey.returnKey, mode: .day) == .join)
        #expect(action(VirtualKey.returnKey, mode: .week) == .join)
        #expect(action(VirtualKey.returnKey, mode: .month) == .enterPane)
        #expect(action(VirtualKey.returnKey, mode: .month, focused: true) == .join)
        #expect(action(VirtualKey.keypadEnter, mode: .year) == .enterPane)
        #expect(action(VirtualKey.returnKey, [.command], mode: .day) == nil)
    }

    @Test func composingPassesEverythingThrough() {
        #expect(action(VirtualKey.left, composing: true) == nil)
        #expect(action(VirtualKey.space, composing: true) == nil)
        #expect(action(letterKey, latin: "d", composing: true) == nil)
    }

    @Test func escapeStepsBackBeforeItClosesThePanel() {
        #expect(action(VirtualKey.escape) == nil)
        #expect(action(VirtualKey.escape, mode: .week, shown: true) == .stepBack)
        #expect(action(VirtualKey.escape, mode: .week, focused: true) == .stepBack)
        #expect(action(VirtualKey.escape, mode: .month, pane: true) == .stepBack)
        #expect(action(VirtualKey.escape, mode: .schedule, focused: true) == nil)
    }
}
