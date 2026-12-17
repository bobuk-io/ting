Saved window layouts (first version, #112)

Add named window layouts to Ting. They are built on the existing window commands: WindowCommand and WindowGeometry in Sources/TingCore/WindowManagement.swift, WindowManager and its WindowAccessibilityWorker in Sources/Ting/Services/WindowManager.swift, and OpenWindowsSource in Sources/Ting/Services/OpenWindowsSource.swift.

Config format:
- `windowManagement.layouts` holds a list of `{"name", "hotkey", "windows": [...]}`.
- Each window has `app` (bundle ID), `title`, `index` (position among the app's windows in the Accessibility list), `display {uuid, name, width, height}` and `frame {x, y, width, height}`. The frame is stored as fractions 0…1 of that display's visible area, with y measured from the top.
- A name is non-empty and unique without regard to case. A duplicate name in a hand-written config gives a ConfigIssue, and the second layout is ignored.
- The key is written only when the list is not empty. Old configs read as before.

New action `Item.Action.layout(name)`, in JSON `{"key", "label", "layout": "<name>"}`:
- It appears in the binding editor as Window → Layout, with a pick of the name.
- A binding to an unknown layout gives ConfigIssue `No layout named …` and a toast at launch.
- Renaming a layout in Settings updates the leader bindings that use it.
- An older Ting keeps a `layout` binding as unsupported.

Save, in a new Layouts section of Settings › Windows (Sources/Ting/Settings/WindowSettings.swift):
- «Save Current Windows…» asks for a name. Saving under an existing name needs a confirmation.
- Each row has the name (renamed in place), a hotkey field, «Update» and delete.
- Capture takes every standard window (AXWindow/AXStandardWindow) of every regular app, except Ting itself and hidden apps. It skips minimized and full-screen windows and windows on other Spaces.
- Capture reads windows off the main thread with a deadline, the same way OpenWindowsSource does. A hung app is left out.
- A window's display is the one with the largest overlap. Today that rule lives in the private `WindowAccessibilityWorker.displayIndex(containing:among:)` in Sources/Ting/Services/WindowManager.swift. Move it into a pure TingCore function that both the worker and layouts use. Do not copy it.

Restore, by the leader action or the layout's hotkey:
- Ting matches windows separately for each bundle ID, as a pure TingCore function. Pass 1 matches an exact non-empty title; each live window is used once, and equal titles are paired in index order. Pass 2 pairs the remaining saved windows with the remaining live windows, both in ascending index order.
- Ting un-minimizes matched windows and unhides hidden apps. It does not change focus and does not activate apps. It leaves windows that are not in the layout alone.
- Apps that are not running start in parallel through NSWorkspace, without activation. Ting polls for their windows for up to 10 s from the start of the restore and places each window as it appears. Windows of apps that already run are placed at once.
- Display choice is a pure TingCore function: UUID first, then name plus size, then the main display. The frame is the display's visible area × the fractions. Gap and Stage Manager do not apply.
- When an app rejects the size, Ting keeps the position and clamps the window inside the display with WindowGeometry.fittedOrigin.
- When something fails, one toast reports all of it, for example «work-laptop: Xcode is not installed; Google Chrome opened 1 of 3 windows». A full success shows no toast.
- Without the Accessibility permission, Ting shows the same hint as the window commands.

Hotkeys:
- WindowShortcutRules and HotkeyAssignments learn about layouts. A conflict reads «This key already restores layout <name>».
- In a hand-written config, a window command beats a layout on the same key, and the layout gets a ConfigIssue.
- Pause and hotkey recording suspend layout hotkeys too.

The SettingsCatalog entry `windows` gets the keywords layout, profile, save, restore.

docs/CONFIGURING.md gets a section «Window layouts» under «Window management». It has a JSON example and a binding example, and explains matching, display choice, the launch wait and what is out of scope. Its keys match the code.

Out of scope: URLs, files and launch arguments, browser tabs, editing frames in Settings, other Spaces and full-screen windows, creating missing windows, closing windows outside the layout. BobukKit is not changed. No release in this Ticket.

Criteria:
- `swift test --filter WindowLayout` passes. TingCore tests in a new Tests/TingCoreTests/WindowLayoutTests.swift cover:
  - fractions ↔ frame both ways, including a visible area with an offset origin and fractions outside 0…1;
  - matching: exact title, repeated titles, empty title, the index fallback for 3 Chrome windows whose titles changed, and fewer live windows than saved;
  - display choice: UUID, then name + size, then main;
  - the largest-overlap display rule;
  - config round-trip, an old config without layouts, a duplicate name → ConfigIssue, a binding to an unknown layout → ConfigIssue, and an unsupported `layout` binding kept as is;
  - hotkey conflicts with window commands and launchers.
- A new Tests/TingServiceTests/WindowLayoutServiceTests.swift works on fakes only: no real apps, hotkeys or Accessibility. It checks that:
  - an app that is not running gets launched and its windows are placed when they appear;
  - the wait stops at its limit (injected clock);
  - an app that is not installed plus a missing window give one toast that names both;
  - with no Accessibility permission, the hint is shown;
  - renaming a layout rewrites its bindings.
- Tests use a temporary TING_CONFIG.
- The existing window, config and settings-catalog suites still pass (WindowGeometryTests, WindowManagementConfigTests, ConfigCodecTests, ConfigValidatorTests, SettingsCatalogTests, WindowManagerTests).
- The full `swift test` passes. The build output has no new warnings from the changed files; the Report says so.
- docs/CONFIGURING.md has the «Window layouts» section, and its JSON keys match the code.
- «you check» [open: app /Applications/Ting.app] [check: person, нужны реальные мониторы и настоящие окна приложений на Mac пользователя] [cost: 15 min, moves real windows and launches apps on the person's Mac] Save a layout from Settings on a multi-monitor Mac. Scatter the windows, quit one app, and restore with the hotkey: the windows return to their places and the closed app launches. Unplug one monitor and restore again: its windows land on the main display at the same fractions.

## Files

- `Sources/TingCore/WindowLayout.swift`
- `Sources/TingCore/WindowManagement.swift`
- `Sources/TingCore/Config.swift`
- `Sources/TingCore/HotkeyAssignments.swift`
- `Sources/TingCore/SettingsCatalog.swift`
- `Sources/Ting/Services/WindowLayoutService.swift`
- `Sources/Ting/Services/WindowManager.swift`
- `Sources/Ting/Services/HotkeyService.swift`
- `Sources/Ting/Services/ActionRunner.swift`
- `Sources/Ting/Model/AppModel.swift`
- `Sources/Ting/Settings/WindowSettings.swift`
- `Sources/Ting/Settings/BindingsSettings.swift`
- `Sources/Ting/Setup/LeaderField.swift`
- `Sources/Ting/Leader/LeaderMenuView.swift`
- `Tests/TingCoreTests/WindowLayoutTests.swift`
- `Tests/TingServiceTests/WindowLayoutServiceTests.swift`
- `docs/CONFIGURING.md`

## Plan check notes

A check of the plan found these problems before it was applied. Fix each one in your work: add the test a check filter points to, fix a check line, close the gap it names. In your Report add `## Plan check notes`: one line per note, what you did with it.

- Ticket 0 has a contradictory `unsupported` `layout` test criterion and misses the other existing hotkey-conflict checkers and precedence order.
- Ticket 0 (Saved window layouts (first version, #112)): Replace the criterion "and an unsupported `layout` binding kept as is" — once `Item.Action.layout` is added in [Config.swift](file:///Users/bobuk/GitHub/bobuk-io/ting/Sources/TingCore/Config.swift#L77-L135), `"layout"` is a known key and decodes as `.layout(name)`, never `.unsupported`; instead require checking that `.layout` encodes as `key`, `label`, and a single string field `"layout"` (the JSON shape `Item.unknownAction` in an older Ting keeps as `.unsupported`).
- Ticket 0 (Saved window layouts (first version, #112)): Window-command hotkey conflicts (`config.windowManagement.shortcuts`) are already checked not only in `WindowShortcutRules` and `HotkeyAssignments`, but also in `AppShortcutRules.problem` ([AppShortcut.swift](file:///Users/bobuk/GitHub/bobuk-io/ting/Sources/TingCore/AppShortcut.swift#L52)), `QuicklinkRules.problem` ([Quicklink.swift](file:///Users/bobuk/GitHub/bobuk-io/ting/Sources/TingCore/Quicklink.swift#L99)), `MicroShortcutRules.problem` ([MicroShortcut.swift](file:///Users/bobuk/GitHub/bobuk-io/ting/Sources/TingCore/MicroShortcut.swift#L29)), `LaunchaShortcuts.problem` ([LaunchaShortcut.swift](file:///Users/bobuk/GitHub/bobuk-io/ting/Sources/TingCore/LaunchaShortcut.swift#L54)), and `ScheduleShortcutRules.problem` ([Config.swift](file:///Users/bobuk/GitHub/bobuk-io/ting/Sources/TingCore/Config.swift#L497)); update the Ticket and its `files` list to cover those conflict checks and state where layout hotkeys sit in [HotkeyAssignments.swift](file:///Users/bobuk/GitHub/bobuk-io/ting/Sources/TingCore/HotkeyAssignments.swift#L105-L167) precedence relative to `quicklinks` and `appHotkeys`.