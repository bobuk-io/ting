Finish PR #110: quicklink hotkey target by index, doc comment fix

Work in ting. First step: `git merge gh/pr-110` in the Ticket branch (it merges cleanly with main), so the author's commits c5c3c07 and 81e73f5 stay in history; resolve any conflict keeping both sides. Then fix the two review points of PR #110 (@pavel-alay, quicklinks).

Criteria:
- `LaunchaShortcutTarget.quicklink` holds an `Int`: the index in `Config.quicklinks`, the same way `QuicklinkRules` and `HotkeyService.Slot.quicklink(index)` address quicklinks. `LaunchaShortcuts.all`, `problem` and `assign` work by that index (`problem` skips only the entry at the target's own index; `assign` sets only that entry and does nothing for an index out of range). No `case quicklink(String)` and no `.quicklink(link.link)` remain in `Sources`.
- A launcha quicklink row carries the index of its entry: `LaunchaEntry.quicklink` and `LaunchaRow.Kind.quicklink` get the index with the Quicklink, and `LaunchaRow.shortcutTarget` returns `.quicklink(index)`. Editing the link of an entry in the table does not change which entry the target points to.
- `Quicklink.candidate.id` is `quicklink:<link>`, plus `|<openWith>` when openWith is set. Two entries with the same link and different openWith are two launcha rows, each showing and setting its own hotkey. Two fully equal entries (same link, same openWith) stay one row (the first). Update the doc comment of `candidate` to say what the id is.
- In `Sources/Ting/Model/AppModel.swift` the line `/// The one hotkey of a micro-app, set in Settings; nil removes it.` sits right above `func setMicroHotkey`; `addQuicklink` keeps only its own doc comment.
- Remove the extra last line `- @pavel-alay` that the PR adds to `CONTRIBUTORS.md` (the author is already in the table and in `Sources/TingCore/Contributors.swift`).
- New tests in `Tests/TingCoreTests/LaunchaShortcutTests.swift`: two quicklinks with the same link, different openWith and different hotkeys: `all` gives `.quicklink(0)` and `.quicklink(1)` their own keys; `assign` to `.quicklink(1)` changes only the second entry; `problem` does not report an entry's own key as a conflict and does report the other entry's key; after the link of entry 0 changes, `.quicklink(0)` still finds its hotkey.
- New test in `Tests/TingServiceTests/LaunchaModelTests.swift`: both entries are visible as two rows with different ids and with shortcut targets `.quicklink(0)` and `.quicklink(1)`. Keep the existing `testQuicklinksMatchNameAndAliasAndOpen` passing (adapt it to the new `Kind.quicklink` shape).
- Do not touch the rest of the PR (editor, Settings, ActionRunner, HotkeyService) beyond what the target change needs. Do not touch `Vendor/BobukKit` or `Scripts/release`. No release, no push, no GitHub comment; land through the Merge train. The landing site needs no change (no release).
- `swift build` and the full `swift test` pass with no new warnings.

## Files

- `Sources/TingCore/LaunchaShortcut.swift`
- `Sources/TingCore/Quicklink.swift`
- `Sources/Ting/Launcha/LaunchaModel.swift`
- `Sources/Ting/Launcha/LaunchaView.swift`
- `Sources/Ting/Launcha/LaunchaPanel.swift`
- `Sources/Ting/Model/AppModel.swift`
- `CONTRIBUTORS.md`
- `Tests/TingCoreTests/LaunchaShortcutTests.swift`
- `Tests/TingServiceTests/LaunchaModelTests.swift`