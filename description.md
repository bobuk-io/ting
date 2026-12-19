Center Ting settings forms

First run `git merge gh/pr-120` on the Worker branch. Keep the original PR commit in the branch history. Read `Vendor/BobukKit/README.md`, `AGENTS.md`, and `COOKBOOK.md` before editing. In `SettingsRoot`, center the General, Activation, Windows, Schedule, Clipbawd, Chatta, Emojja, Micro-apps, and Advanced form column and retain the 780 pt cap to keep labels close to their controls. Keep Bindings and Quicklinks full width.

- Verify that the original PR commit is an ancestor of the branch. Credit @Disconnecter for #120 in the existing contributor entry and in the next release notes. Report that the Ting landing page and guide need no change because they do not describe form width or alignment.
- Update the PR regression in `SettingsLayoutTests` with temporary configuration and a hidden settings window. At `SettingsWindow.minimumContentSize.width`, the Windows form reaches both edges of the detail pane within 1 pt. At a body width of 1740 pt, the form is at most 780 pt wide and the two margins differ by at most 1 pt. Measure from the sidebar divider to the trailing edge of the body.
- At 1740 pt, also assert that the Bindings and Quicklinks tables fill the detail pane within 1 pt.
- After each resize, use a short, bounded polling loop with `layoutSubtreeIfNeeded()` to wait for geometry for the new size. Identify the Windows form scroll view by a form-specific marker or by its relationship to the form content. Fail with a diagnostic if the match is missing or ambiguous. Verify the polling and lookup in the diff.

## Files

- `Sources/Ting/Settings/SettingsRoot.swift`
- `Sources/Ting/Settings/WindowSettings.swift`
- `Tests/TingServiceTests/SettingsLayoutTests.swift`
- `CONTRIBUTORS.md`
- `docs/releases/unreleased.md`