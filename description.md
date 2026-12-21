Finish Ting PR #130 and preserve Pavel Alay’s commits

First run `git merge gh/pr-130` in the Ticket branch. Preserve the author's commits and resolve conflicts keeping both sides. Read the PR discussion and diff. Credit @pavel-alay for #130 in his existing CONTRIBUTORS.md and Sources/TingCore/Contributors.swift entries. Note the credit for the next release in the Report.

Finish the PR with these criteria:
- HotkeyAssignments ignores missing micro-apps when checking appHotkeys through AppShortcutRules.problem. Keep the existing conflict ordering and editor behavior. Add a MicroShortcutTests regression with a hand-written config sharing one key between an app and a micro-app. The app gets the key without a .micro conflict while the file is missing. Restoring the file restores micro-app priority. The config stays intact and the editor still rejects the saved key.
- Test that missing files release their hotkeys and restoring them brings the hotkeys back. Broken files still count as present. Before the first catalog load and on folder read failure, keep the previous behavior.
- Make applyMicroApps compare missingMicros as well as micros. Test the production refresh decision with a leader collision where micros stays unchanged. Deleting and restoring the file must update missingMicroHotkeys and the relevant issue in both directions while the leader stays active.
- Settings › Micro-apps shows one missing row per id in config order. Test the production row data with two keys for one missing id. Show the first key, preserve both assignments for restoration and have ✕ remove both without affecting another id. Keep pure decisions in TingCore and cover them in MicroShortcutTests. Verify the Settings and AppModel wiring in the diff.
- In docs/CONFIGURING.md under Direct micro-app hotkeys add the sentence 'If a micro-app file is missing, its hotkey is off, stays in the config, comes back with the file, and can be removed in Settings › Micro-apps.' Qualify the existing priority statement for hand-written appHotkeys accordingly.
- Keep editors and the config format unchanged. Use temporary TING_CONFIG and its temporary micro-app folder for filesystem tests. Never register global hotkeys or send synthetic keys. Build and run focused and full Swift tests without warnings. Report that the landing copy needs no change. No release or deploy.

## Files

- `Sources/TingCore/HotkeyAssignments.swift`
- `Sources/TingCore/AppShortcut.swift`
- `Sources/Ting/Model/AppModel.swift`
- `Sources/Ting/Settings/SettingsRoot.swift`
- `Tests/TingCoreTests/MicroShortcutTests.swift`
- `docs/CONFIGURING.md`
- `CONTRIBUTORS.md`
- `Sources/TingCore/Contributors.swift`