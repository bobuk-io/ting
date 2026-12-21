fix(micro): a hotkey of a micro-app with no file stays off and shows in Settings

Deleting a micro-app file left its `microHotkeys` entry registered. The key did nothing but stayed taken, and Settings had no row for it, so there was no way to remove it short of editing `config.json`.

Changes:
- `HotkeyAssignments` takes the loaded micro-apps catalog and skips hotkeys whose id no file has (`missingMicros`). A broken file still counts, so its hotkey shows the error. Before the first load, or when the folder cannot be read, every hotkey counts.
- `AppModel` rebuilds the assignments when the catalog changes, so the hotkey goes off when the file goes and comes back with it.
- Settings › Micro-apps lists these hotkeys as "missing", with the ✕ to remove them. The entry stays in the config until removed.

Not changed: the hotkey editors (apps, quicklinks, window commands, layouts, schedule, launcha, micro-apps) still treat the entry as the key's owner and say "⌘F9 already starts confetti". Freeing the key there needs the catalog in 7 places, and when the file comes back the micro-app would win the key over whatever took it. The message names the micro-app, and Settings now has the row to remove it.

Test: `swift test --filter MicroShortcutTests`.