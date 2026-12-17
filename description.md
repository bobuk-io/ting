Ting: search and switch open windows (launcha block and Switch Window panel)

Add search and switching of open windows to Ting, with public macOS APIs only: Accessibility, plus CGWindowListCopyWindowInfo read without window titles. No private APIs (SkyLight/CGS), no Screen Recording permission. Issue #112 (saved window layouts) is out of scope, but the window collection must be reusable by it.

Core (`Sources/TingCore/WindowSwitch.swift`, no AppKit):
- `OpenWindow`: pid, bundle id, app name, title, index of the window in its app, `isMinimized`, `isOnOtherSpace`, an id that is stable within one collection.
- List order: windows of apps in CGWindowList front-to-back order. Inside one app, AX order (front window first). Then apps with no window on screen. Then minimized windows. Then one row per app whose only windows are on another Space or in full screen (CGWindowList `.optionAll`, layer 0, no AX window), shown as "<App> — on another Space". A window with an empty title shows the app name.
- Filter and rank with BobukKit `FuzzyMatcher` (Vendor/BobukKit/Sources/BobukCore/FuzzyMatcher.swift) on the title and on the app name, taking the better match. On equal quality a title match beats an app-name match, then list order holds. Typos and wrong keyboard layout work as in launcha.
- Initial selection: the second row on an empty query (the previous window), the first row while typing.
- Tests `Tests/TingCoreTests/WindowSwitchTests.swift` (class `WindowSwitchTests`): order, filter, ranking, empty titles, minimized windows, other Space, initial selection. Synthetic data only.

Service (Ting target), behind a protocol (e.g. `OpenWindowsSource`) so tests use a fake, and an injectable Accessibility check so tests use a fake too:
- AX calls to other apps run off the main thread with a per-app messaging timeout, like `WindowAccessibilityWorker.messagingTimeout` in Sources/Ting/Services/WindowManager.swift. The panel opens at once and rows arrive as apps answer; a hung app gives an empty result and slows nothing.
- Take windows with role AXWindow and subrole AXStandardWindow or AXDialog with a non-zero size; skip Ting's own process.
- Switch: kAXMinimizedAttribute=false for a minimized window, kAXMainAttribute=true, kAXRaiseAction, then activate the app. For an "on another Space" row, activate the app. If the window vanished between collection and Return, activate the app; nothing crashes.
- Window titles stay in memory only: never written to disk, never in the launcha history.

launcha (Sources/Ting/Launcha/LaunchaModel.swift `recompute`):
- Windows show only for a non-empty query, as one block of at most 5 best matches, after apps, quicklinks, micro-apps and the other launcha rows and before files. Calculator and converter stay first; the best app stays selected.
- Row: app icon, window title, app name on the second line. Return switches to the window. Window rows never go into the launch history and never change app ranking.
- Setting `launcha.windows` ("Open windows" in Settings › Keys & Launch › launcha), on by default. Without Accessibility there is no block, launcha does not call the window source and never opens the permission window.
- Tests in `Tests/TingServiceTests/LaunchaWindowsTests.swift`, class `LaunchaWindowsTests` (fake source, fake Accessibility check): block position after apps and before files, at most 5, absent on an empty query and with `launcha.windows: false`, best app stays selected, history unchanged; with Accessibility denied the fake source gets no call and no permission window is requested.

Switch Window mode:
- New `TingPanel.windows` case (Sources/TingCore/Config.swift) for the binding `"open": "windows"`; it appears in Settings › Bindings › + › Open by itself (it iterates `TingPanel.allCases`). An older Ting keeps such a binding as unsupported.
- Global hotkey `windowSwitch.hotkey` in config.json, no default, set in a "Switch Window" section of Settings › Windows (Sources/Ting/Settings/WindowSettings.swift). Add it to `LauncherHotkey` (Sources/TingCore/HotkeyAssignments.swift) so conflicts with leader, launcha, Clipbawd, Emojja, window commands, quicklinks and app/micro hotkeys are found as for Emojja. Settings search finds the section by "switch window" (SettingsCatalog).
- Ting menu item "Switch Window" (with the hotkey in its title when set, like "Open Emojja" in StatusItemController), a "Switch Window" row in launcha (like Emojja), and an entry in the gear menu where panels are listed.
- Panel: a `BobukPanel` shown on the active Space via Ting's `BobukPanel.onActiveSpace` (Sources/Ting/UI/PanelSpace.swift), launcha style: `PickerSearchField`, `PickerRow` with app icon, title and app name, `ShortcutFooter`, ⌘+/⌘− text size. Shows all windows at once; typing only filters. ↑↓ move, Return switches and closes, Esc, ⌘W and focus loss close.
- Without Accessibility the panel shows "Ting needs Accessibility to list and switch windows" and a button that opens the existing `AccessibilityWindowController` (Sources/Ting/Setup/AccessibilityWindow.swift); once granted, the open panel loads the list without a restart.
- Service tests `Tests/TingServiceTests/WindowSwitchServiceTests.swift`, class `WindowSwitchServiceTests` (fake source, fake Accessibility check): without Accessibility the explanation shows and the source is not called; when the fake check turns to granted, the already open panel calls the source and shows the rows; Return calls switch for the selected window and closes the panel; the second row is selected on an empty query; the hotkey conflicts with Emojja's; `"open": "windows"` survives a config save and load.

Docs (English):
- README: a feature item that names "Switch Window" and window search in launcha (the words "open windows"); the privacy paragraph says Accessibility is also used to list and switch windows and contains the sentence fragment "window titles are read only while the list is open and are never stored".
- docs/CONFIGURING.md: the binding `"open": "windows"` (in the list of Ting windows), a `windowSwitch` (`{"hotkey": null}`; …) entry in the settings list written like the `emojja` one, and `"windows": true` in the `launcha` defaults object.

Bounds: no closing, moving or resizing windows from the list; no BobukKit or Vendor/BobukKit change; no landing change (the Ting page lists features only as release announcements, so the «Release Ting <version>» Ticket writes it); no release, `version.env` and release notes unchanged. Tests never register real hotkeys, never touch ~/.config/ting and never read the user's windows.

Criteria:
- `swift test list` shows `WindowSwitchTests`, `WindowSwitchServiceTests` and `LaunchaWindowsTests`.
- `swift test --filter 'WindowSwitch'` passes with the Core and service tests above.
- `swift test --filter 'LaunchaModelTests|LaunchaWindows'` passes with the launcha tests above.
- `swift test --filter 'EmojjaServiceTests|ConfigStoreTests|ConfigTests|BindingsTests|SettingsCatalogTests'` still passes.
- README and docs/CONFIGURING.md hold the texts above.
- «you check» [open: app] [check: person, needs the person's real windows on several Spaces and real key presses; the project rules forbid synthetic key presses while the person works] The risk of this Request: public Accessibility sees no single window on another Space or in full screen. On the branch build with `TING_CONFIG=/tmp/ting-ws/config.json`, a Switch Window hotkey set, and Desktop & Dock › "When switching to an application, switch to a Space with open windows" on: the hotkey opens the list at once; Return raises a window of another app and restores a minimized window; Return on an "on another Space" row goes to that app's Space; in launcha part of a window title finds the window while apps stay on top.

## Files

- `Sources/TingCore/WindowSwitch.swift`
- `Sources/TingCore/Config.swift`
- `Sources/TingCore/HotkeyAssignments.swift`
- `Sources/TingCore/SettingsCatalog.swift`
- `Sources/Ting/Services/OpenWindowsSource.swift`
- `Sources/Ting/Services/WindowManager.swift`
- `Sources/Ting/WindowSwitch/WindowSwitchPanel.swift`
- `Sources/Ting/WindowSwitch/WindowSwitchView.swift`
- `Sources/Ting/Launcha/LaunchaModel.swift`
- `Sources/Ting/Launcha/LaunchaView.swift`
- `Sources/Ting/Model/AppModel.swift`
- `Sources/Ting/MenuBar/StatusItemController.swift`
- `Sources/Ting/Settings/WindowSettings.swift`
- `Sources/Ting/Settings/BindingsSettings.swift`
- `Tests/TingCoreTests/WindowSwitchTests.swift`
- `Tests/TingServiceTests/WindowSwitchServiceTests.swift`
- `Tests/TingServiceTests/LaunchaWindowsTests.swift`
- `README.md`
- `docs/CONFIGURING.md`

## Plan check notes

A check of the plan found these problems before it was applied. Fix each one in your work: add the test a check filter points to, fix a check line, close the gap it names. In your Report add `## Plan check notes`: one line per note, what you did with it.

- Ticket 0 (Ting: search and switch open windows (launcha block and Switch Window panel)): in the first `checks` line, grep for `WindowSwitchTests/`, `WindowSwitchServiceTests/` and `LaunchaWindowsTests/` instead of the same names followed by `\.`.
- Ticket 0 (Ting: search and switch open windows (launcha block and Switch Window panel)): add a criterion with a test, in `WindowSwitchTests` or `SettingsCatalogTests`, that `SettingsCatalog.search("switch window")` returns an item on the `.windows` page.
- В предоставленной папке нет checkout `ting`. Нужен checkout указанной в Spec ревизии `48c2932`, чтобы сверить существующие пути, тестовые targets, правила репозитория и текущую реализацию.
- Ticket 0 (Ting: search and switch open windows (launcha block and Switch Window panel)): проверяйте успешное завершение `swift test list` перед поиском имён тестов. Сейчас `;` отбрасывает код возврата команды, и частичный вывод с тремя именами может дать успех.
- Ticket 0 (Ting: search and switch open windows (launcha block and Switch Window panel)): добавьте проверку с подставными ответами приложений, которая подтверждает, что строки появляются до ответа зависшего приложения и что его тайм-аут даёт пустой результат. Перечисленные тесты проверяют выбор и переключение, но пропускают этот сценарий сбора.
- Ticket 0 (Ting: search and switch open windows (launcha block and Switch Window panel)): закрепите в требованиях к сервису и проверьте с фейковым источником, что заголовки читаются только при открытом списке. Сейчас ограничение сформулировано только как текст для README.
- Ticket 0 (Ting: search and switch open windows (launcha block and Switch Window panel)): проверяйте документацию в контексте нужных разделов. Текущие `grep` пропустят README без объяснения, что Accessibility нужен для списка и переключения окон, и `docs/CONFIGURING.md` с `"windows": true` вне объекта `launcha`.
- antigravity dropped out of the council: the check gave no PASS or FAIL line
- Ticket 0 (Ting: search and switch open windows (launcha block and Switch Window panel)): the «you check» line «The risk of this Request: public Accessibility sees no single window on another Space or in full screen. On the branch build with `TING_CONFIG=/tmp/ting-ws/config.json`, a Switch Window hotkey set, and Desktop & Dock › "When switching to an application, switch to a Space with open windows" on: the hotkey opens the list at once; Return raises a window of another app and restores a minimized window; Return on an "on another Space" row goes to that app's Space; in launcha part of a window title finds the window while apps stay on top.» is left to the person, but a command, its output or reading a text decides it: mark it `[check: agent]`, or `[check: agent_account]` when it needs a real account read-only.