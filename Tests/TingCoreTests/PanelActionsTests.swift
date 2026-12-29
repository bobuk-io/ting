import Testing
@testable import TingCore

/// The actions of each panel (#99): which show in the footer and which in the menu, their keys and
/// whether they can act now.
@Suite struct PanelActionsTests {
    private func keys(_ actions: [PanelAction]) -> [String] { actions.map { "\($0.keys) \($0.label)" } }
    private func ids(_ actions: [PanelAction]) -> [PanelActionID] { actions.map(\.id) }
    private func enabled(_ actions: [PanelAction]) -> [PanelActionID] { actions.filter(\.isEnabled).map(\.id) }

    @Test func everyPanelOpensItsOwnSettingsPage() {
        let pages = Dictionary(uniqueKeysWithValues: PanelKind.allCases.map { ($0, $0.settingsPage) })
        #expect(pages == [.selecta: .bindings, .launcha: .activation, .clipbawd: .clipbawd, .schedule: .schedule,
                          .chatta: .chatta, .emojja: .emojja, .lingva: .lingva, .windowSwitch: .windows])
        #expect(PanelKind.selecta.settingsPage.title == "Bindings")
        #expect(PanelKind.launcha.settingsPage.title == "Keys & Launch")
        #expect(PanelKind.emojja.settingsPage.title == "Emojja & Poppa")
        #expect(PanelKind.windowSwitch.settingsPage.title == "Windows")
    }

    @Test func onlyExactCommandKOpensTheMenu() {
        #expect(PanelActions.isMenuShortcut(latin: "k", command: true, shift: false, option: false, control: false))
        // ⇧⌘K stays launcha's row shortcut; other modifiers and keys are not the menu.
        #expect(!PanelActions.isMenuShortcut(latin: "k", command: true, shift: true, option: false, control: false))
        #expect(!PanelActions.isMenuShortcut(latin: "k", command: true, shift: false, option: true, control: false))
        #expect(!PanelActions.isMenuShortcut(latin: "k", command: true, shift: false, option: false, control: true))
        #expect(!PanelActions.isMenuShortcut(latin: "k", command: false, shift: false, option: false, control: false))
        #expect(!PanelActions.isMenuShortcut(latin: ",", command: true, shift: false, option: false, control: false))
        #expect(!PanelActions.isMenuShortcut(latin: nil, command: true, shift: false, option: false, control: false))
        #expect(PanelActions.gearHelp == "Actions · ⌘K")
        #expect(PanelActions.settingsTitle == "Settings…" && PanelActions.settingsKeys == "⌘,")
    }

    @Test func theFooterKeepsTheMainKeyAndEscAndTheMenuTheRestSelectionFirst() {
        let actions = PanelActions.launcha(.init(returnAction: .init(.open, "the app"), canReveal: true, canJumpToFiles: true, canEditShortcut: true))
        #expect(keys(PanelActions.footer(actions)) == ["↩ open", "esc pull up"])
        #expect(ids(PanelActions.menu(actions)) == [.open, .reveal, .editShortcut, .jumpToFiles])
        #expect(!PanelActions.menu(actions).contains { $0.keys == "esc" }, "Esc closes the menu, not the panel")
        for kind in PanelKind.allCases {
            let all = Self.sample(kind)
            // My Schedule has more than fits beside it: Close is in its menu.
            #expect(PanelActions.footer(all).contains { $0.role == .exit } || kind == .schedule, "\(kind): a way out")
            #expect(PanelActions.footer(all).allSatisfy { $0.role != .secondary }, "\(kind)")
            #expect(PanelActions.menu(all).allSatisfy { $0.role != .exit }, "\(kind)")
            #expect(Set(PanelActions.footer(all).map(\.id)).union(PanelActions.menu(all).map(\.id)) == Set(all.map(\.id)),
                    "\(kind): every action is in the footer or the menu")
            let menu = PanelActions.menu(all)
            if let firstPanel = menu.firstIndex(where: { $0.scope == .panel }) {
                #expect(menu[firstPanel...].allSatisfy { $0.scope == .panel }, "\(kind): selected-item actions come first")
            }
            #expect(Set(all.map(\.id)).count == all.count, "\(kind): one entry per action")
            #expect(all.allSatisfy { $0.label == $0.label.lowercased() && !$0.keys.isEmpty && !$0.title.isEmpty })
        }
    }

    /// Every action of a panel with everything available.
    private static func sample(_ kind: PanelKind) -> [PanelAction] {
        switch kind {
        case .selecta: PanelActions.selecta(.init(selected: .binding, section: "calendar", inGroup: false))
        case .launcha: PanelActions.launcha(.init(returnAction: .init(.open, "the app"), canReveal: true, canJumpToFiles: true, canEditShortcut: true))
        case .clipbawd: PanelActions.clipbawd(.init(hasSelection: true))
        case .schedule: PanelActions.schedule(.init(canJoin: true))
        case .chatta: PanelActions.chatta(.init(canSend: true, hasHistory: true))
        case .emojja: PanelActions.emojja(.init(hasSelection: true, canForget: true))
        case .lingva: PanelActions.lingva(.init(hasText: true, suggestion: "correction", learnEnabled: true, canLearn: true,
                                                canLookUp: true))
        case .windowSwitch: PanelActions.windowSwitch(.init(hasSelection: true, rowCount: 3))
        }
    }

    // MARK: selecta

    @Test func selectaOffersTheSelectedRowsKeysAndTheJumps() {
        let binding = PanelActions.selecta(.init(selected: .binding))
        #expect(keys(binding) == ["↩ open", "esc close"])
        #expect(enabled(binding) == [.open, .close])
        // Nothing selected: ↩ does nothing unless the menu binds Return itself.
        #expect(enabled(PanelActions.selecta(.init(selected: .none))) == [.close])
        #expect(enabled(PanelActions.selecta(.init(selected: .none, hasReturnBinding: true))) == [.open, .close])

        let group = PanelActions.selecta(.init(selected: .binding, inGroup: true))
        #expect(keys(PanelActions.footer(group)) == ["↩ open", "esc close"])
        #expect(keys(PanelActions.menu(group)) == ["↩ open", "← back"])

        let bottom = PanelActions.selecta(.init(selected: .binding, section: "calendar", sectionAtTop: false))
        #expect(keys(PanelActions.menu(bottom)) == ["↩ open", "⌘↑ bindings", "⌘↓ calendar"])
        #expect(PanelActions.menu(bottom).map(\.title) == ["Open", "Jump to Bindings", "Jump to Calendar"])
        let top = PanelActions.selecta(.init(selected: .binding, section: "widgets", sectionAtTop: true))
        #expect(keys(PanelActions.menu(top)) == ["↩ open", "⌘↑ widgets", "⌘↓ bindings"])
        // Without bindings only the jump to the section that is not first stays.
        let empty = PanelActions.selecta(.init(selected: .none, section: "calendar", sectionAtTop: false, hasBindings: false))
        #expect(keys(PanelActions.menu(empty)) == ["↩ open", "⌘↓ calendar"])
    }

    @Test func selectaEventsKeepTheirConfiguredOpenAndJoinKeysInTheFooter() {
        let joinable = PanelActions.selecta(.init(selected: .event(canJoin: true), joinKeys: "⌘J", openEventKeys: "⌘O",
                                                  section: "calendar"))
        #expect(keys(PanelActions.footer(joinable)) == ["⌘J join", "⌘O my schedule", "esc close"])
        #expect(PanelActions.menu(joinable).map(\.title) == ["Join Meeting", "Open in My Schedule", "Jump to Bindings", "Jump to Calendar"])
        let later = PanelActions.selecta(.init(selected: .event(canJoin: false), joinKeys: "⌘J", openEventKeys: "↩", openEventTarget: .calendar))
        #expect(keys(PanelActions.footer(later)) == ["↩ calendar", "esc close"], "no join before the meeting can be joined")
        let widget = PanelActions.selecta(.init(selected: .widget("approve")))
        #expect(keys(PanelActions.footer(widget)) == ["↩ approve", "esc close"])
        #expect(widget.first?.title == "Approve Widget")
    }

    // MARK: launcha

    @Test func launchaDimsWhatTheSelectedRowCannotDo() {
        #expect(enabled(PanelActions.launcha(.init())) == [.close])
        let file = PanelActions.launcha(.init(returnAction: .init(.open, "the app"), canReveal: true, canJumpToFiles: true))
        #expect(enabled(file) == [.open, .reveal, .jumpToFiles, .close])
        let app = PanelActions.launcha(.init(returnAction: .init(.open, "the app"), canJumpToFiles: false, canEditShortcut: true))
        #expect(enabled(app) == [.open, .editShortcut, .close])
        #expect(keys(PanelActions.menu(file)) == ["↩ open", "⌘↩ reveal", "⌘⇧K shortcut", "⌘↓ files"])
        #expect(PanelActions.menu(file).map(\.title) == ["Open", "Show in Finder", "Set Global Shortcut…", "Jump to Files"])
        #expect(keys(PanelActions.footer(file)) == ["↩ open", "esc pull up"])
    }

    @Test func launchaNamesWhatReturnDoesOnceAndNothingWithoutAResult() {
        let words = LaunchaReturnAction.Verb.allCases.map { verb -> [String] in
            let action = LaunchaReturnAction(verb, "the demo")
            let open = PanelActions.launcha(.init(returnAction: action)).first { $0.id == .open }
            #expect(open?.keys == "↩" && open?.role == .primary && open?.isEnabled == true)
            #expect(open?.title == action.title && open?.label == action.label && open?.spoken == action.spoken)
            return [action.title, action.spoken, action.statement]
        }
        #expect(words == [["Open", "open the demo", "Opens the demo"], ["Run", "run the demo", "Runs the demo"],
                          ["Switch to", "switch to the demo", "Switches to the demo"], ["Copy", "copy the demo", "Copies the demo"],
                          ["Toggle", "toggle the demo", "Toggles the demo"], ["Show error", "show the demo", "Shows the demo"],
                          ["Fire", "fire the demo", "Fires the demo"]])
        let none = PanelActions.launcha(.init(canJumpToFiles: true))
        #expect(ids(none) == [.reveal, .editShortcut, .jumpToFiles, .close])
        #expect(keys(PanelActions.footer(none)) == ["esc pull up"])
        #expect(LaunchaReturnAction.searchHelp(.init(.copy, "the result"), canReveal: false)
            == "Up and down arrows choose a result. Return copies the result. Escape closes launcha.")
        #expect(LaunchaReturnAction.searchHelp(.init(.open, "the app"), canReveal: true).contains("Command-Return shows it in Finder."))
        #expect(!LaunchaReturnAction.searchHelp(nil, canReveal: false).contains("Return"))
    }

    // MARK: Clipbawd

    @Test func clipbawdNamesThePasteModesAndRemove() {
        let rich = PanelActions.clipbawd(.init(hasSelection: true, pastePlainText: false))
        #expect(keys(rich) == ["↩ paste", "⇧↩ plain", "⌘↩ copy", "⇧⌘⌫ remove", "esc close"])
        #expect(PanelActions.menu(rich).map(\.title) == ["Paste", "Paste as Plain Text", "Copy", "Remove from History"])
        let plain = PanelActions.clipbawd(.init(hasSelection: true, pastePlainText: true))
        #expect(keys(plain) == ["↩ plain", "⇧↩ rich", "⌘↩ copy", "⇧⌘⌫ remove", "esc close"])
        #expect(PanelActions.menu(plain).map(\.title) == ["Paste as Plain Text", "Paste with Formatting", "Copy as Plain Text",
                                                          "Remove from History"])
        #expect(keys(PanelActions.footer(plain)) == ["↩ plain", "esc close"])
        #expect(enabled(PanelActions.clipbawd(.init(hasSelection: false))) == [.close], "an empty history")
    }

    // MARK: My Schedule, Chatta, Emojja, Switch Window

    @Test func myScheduleFooterHasWhatActsOnTheEventAndTheDay() {
        let event = PanelActions.schedule(.init(mode: .week, canOpen: true, canJoin: true))
        #expect(keys(PanelActions.footer(event)) == ["⌘O calendar", "space details", "↩ join", "T today", "H hide titles"])
        let day = PanelActions.schedule(.init(mode: .month, canOpen: true, entersDay: true, detailsShown: true))
        #expect(keys(PanelActions.footer(day)) == ["⌘O calendar", "space hide details", "↩ events", "T today", "H hide titles"])
        let hidden = PanelActions.footer(PanelActions.schedule(.init(titlesHidden: true)))
        #expect(keys(hidden).last == "H show titles")
        #expect(enabled(hidden) == [.toggleDetails, .today, .toggleTitles])
        #expect(!enabled(PanelActions.schedule(.init(canOpen: true))).contains(.join), "no meeting link")
    }

    /// Not the footer's actions, nor the views, which have tabs.
    @Test func myScheduleMenuHasOnlyWhatThePanelDoesNotShow() {
        let week = PanelActions.schedule(.init(mode: .week, canOpen: true, canJoin: true))
        #expect(keys(PanelActions.menu(week)) == ["⌘← previous", "⌘→ next", "⌘↑ whole day", "⌘↓ first event", "⌘R refresh", "⌘W close"])
        #expect(!enabled(week).contains(.jumpUp) && !enabled(week).contains(.jumpDown))
        #expect(keys(PanelActions.menu(PanelActions.schedule(.init(mode: .month)))) == ["⌘← previous", "⌘→ next", "⌘R refresh", "⌘W close"])
        let day = PanelActions.schedule(.init(mode: .day, dayCount: 2, dayPlace: .later))
        #expect(keys(PanelActions.menu(day)) == ["⌘← previous", "⌘→ next", "⌘↑ first event", "⌘↓ last event", "+ more days", "− fewer days", "⌘R refresh", "⌘W close"])
        #expect(!enabled(PanelActions.schedule(.init(mode: .day, dayCount: 1))).contains(.fewerDays))
        #expect(!enabled(PanelActions.schedule(.init(mode: .day, dayCount: 5))).contains(.moreDays))
    }

    @Test func chattaShowsTheConfiguredSendKey() {
        let actions = PanelActions.chatta(.init(sendKeys: "↩", canSend: true, hasHistory: false))
        #expect(keys(PanelActions.footer(actions)) == ["↩ send", "esc stop"])
        #expect(keys(PanelActions.menu(actions)) == ["↩ send", "↑ history", "⌘N new chat"])
        #expect(enabled(actions) == [.send, .newChat, .stop])
        #expect(keys(PanelActions.footer(PanelActions.chatta(.init(sendKeys: "⌘↩")))) == ["⌘↩ send", "esc stop"])
    }

    @Test func emojjaListsGroupsAndForgetsOnlyARecentItem() {
        let recent = PanelActions.emojja(.init(hasSelection: true, canForget: true))
        #expect(keys(recent) == ["↩ paste", "⌥↩ paste, stay", "⌘↩ copy", "⇧⌘⌫ forget", "⌘← group", "⌘→ group", "esc close"])
        #expect(PanelActions.menu(recent).map(\.title) == ["Paste", "Paste and Keep Open", "Copy", "Forget as Recently Used",
                                                           "Previous Group", "Next Group"])
        #expect(!enabled(PanelActions.emojja(.init(hasSelection: true, canForget: false))).contains(.forget))
        #expect(keys(PanelActions.footer(recent)) == ["↩ paste", "esc close"])
    }

    @Test func lingvaPastesOnReturnLikeThePanels() {
        let copy = PanelActions.lingva(.init(hasText: true, canLookUp: true))
        #expect(keys(PanelActions.footer(copy)) == ["↩ paste", "⌘↩ copy", "⌘O dictionary", "esc close"])
        #expect(keys(PanelActions.menu(copy)).prefix(2) == ["↩ paste", "⌘↩ copy"])
        let paste = PanelActions.lingva(.init(hasText: true, suggestion: "layout fix", learnEnabled: true))
        #expect(keys(PanelActions.footer(paste)) == ["↩ paste", "⌘↩ copy", "⇥ take", "⌘L learn", "⌘O dictionary", "esc close"])
        #expect(PanelActions.menu(paste).map(\.title).contains("Take layout fix"))
        #expect(!enabled(paste).contains(.learn))
        #expect(!ids(copy).contains(.learn))
        #expect(!enabled(PanelActions.lingva(.init())).contains(.copy))
    }

    @Test func switchWindowMovesThroughTheList() {
        let actions = PanelActions.windowSwitch(.init(hasSelection: true, rowCount: 2))
        #expect(keys(actions) == ["↩ switch", "↑ previous", "↓ next", "esc close"])
        #expect(keys(PanelActions.footer(actions)) == ["↩ switch", "esc close"])
        #expect(enabled(PanelActions.windowSwitch(.init(hasSelection: false, rowCount: 0))) == [.close])
    }
}
