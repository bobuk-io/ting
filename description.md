Keep Ting panels open under a contextual actions menu

Implement Ting #99 in one Ticket. Read the vendored BobukKit README, AGENTS and COOKBOOK before UI work. Reuse StatusItemController.popUp and AppModel.beginMenuTracking/endMenuTracking, extending their coverage as needed. Keep pure action and footer selection in TingCore. Create PanelActionsTests and PanelActionMenuTests and extend LauncherMenuGearTests.
- Wire both the footer gear and exact ⌘K to the same contextual menu in selecta, launcha, Clipbawd, My Schedule, Chatta and Emojja and the window switcher. Test actual entry points, menu tracking and cancellation. Preserve the open panel, input, selection and nested selecta path. Esc dismisses only the menu, restores keyboard handling and does not trigger the underlying panel's Esc action. A chosen command retains its usual window behavior.
- Test each panel's applicable panel and selected-item actions against its existing keyboard handlers, including changes of selection and unavailable actions. Show effective shortcut labels and invoke the same actions once. Include launcha ⌘↓ files and ⌘⇧K shortcut, Emojja ⌘← and ⌘→ groups and Clipbawd ⇧⌘⌫ remove. Preserve direct ⌘, Settings and launcha ⌘⇧K row shortcut recording.
- Test Settings… routing from selecta to Bindings, launcha to Keys & Launch, Clipbawd to Clipbawd, My Schedule to My Schedule, Chatta to Chatta, Emojja to Emojja & Poppa and the window switcher to Windows.
- Share the status menu's Open launcha, Open Clipbawd, Open My Schedule, Open Chatta, Open Emojja, Pause Ting, Needs Attention and Tools items below contextual actions and Settings…. Test order, targets, hotkey labels, paused state, disabled Clipbawd, problems present and absent, and Tools entries Open Config File, Configure Ting with Chatta, Copy Agent Prompt and Reload Config and Micro-apps. Preserve the original status menu.
- Test footer contents. Keep the primary Return or configured send action, Esc exit or stop, contextual selecta event open/join hints, existing informational labels and the gear with ⌘K help. Move secondary hints into the menu while preserving shortcuts. Micro-app panels remain gear-free.
- Use temporary TING_CONFIG, injected menu presentation and fake action targets. No real global hotkeys, synthetic input or live accounts. Build and tests pass on macOS without warnings. Leave vendored code and release files untouched. Report that landing requires no change because its gear references are historical release notes.

## Files

- `Sources/Ting/MenuBar/StatusItemController.swift`
- `Sources/Ting/MenuBar/PanelActionMenu.swift`
- `Sources/Ting/Model/AppModel.swift`
- `Sources/Ting/Leader/LeaderPanel.swift`
- `Sources/Ting/Leader/LeaderMenuView.swift`
- `Sources/Ting/Launcha/LaunchaPanel.swift`
- `Sources/Ting/Launcha/LaunchaView.swift`
- `Sources/Ting/Clipbawd/ClipbawdPanel.swift`
- `Sources/Ting/Clipbawd/ClipbawdView.swift`
- `Sources/Ting/Schedule/SchedulePanel.swift`
- `Sources/Ting/Schedule/ScheduleView.swift`
- `Sources/Ting/Chatta/ChattaController.swift`
- `Sources/Ting/Chatta/ChattaView.swift`
- `Sources/Ting/Emojja/EmojjaPanel.swift`
- `Sources/Ting/Emojja/EmojjaView.swift`
- `Sources/Ting/WindowSwitch/WindowSwitchPanel.swift`
- `Sources/Ting/WindowSwitch/WindowSwitchView.swift`
- `Sources/TingCore/PanelActions.swift`
- `Tests/TingCoreTests/PanelActionsTests.swift`
- `Tests/TingServiceTests/LauncherMenuGearTests.swift`
- `Tests/TingServiceTests/PanelActionMenuTests.swift`