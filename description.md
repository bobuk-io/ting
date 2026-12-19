Make Ting settings forms fill the detail pane

Review and integrate bobuk-io/ting PR #120 for issue #114 through the Ting Merge train. Read the BobukKit README, AGENTS and Cookbook under Vendor/BobukKit before editing. In SettingsRoot, remove the shared 780 pt page width cap so pages use the available detail width, as Bindings and Quicklinks already do. Keep the 216 pt sidebar, the minimum window size, row and section spacing, settings and search behavior. The current Ting landing page does not describe form widths.

Acceptance criteria:
- SettingsLayoutTests uses temporary config and measures the rendered Windows form after resizing the window body from 900 to 1740 pt. At both widths the form begins just after the 216 pt sidebar and divider and reaches the right edge of the detail pane. Confirm the regression fails at 1740 pt on the old code.
- Ting builds and the full test suite passes.
- Credit issue #114 in Serhiy Zabolotnyy's existing CONTRIBUTORS.md entry and carry the credit into the next release notes.

## Files

- `Sources/Ting/Settings/SettingsRoot.swift`
- `Tests/TingServiceTests/SettingsLayoutTests.swift`
- `CONTRIBUTORS.md`