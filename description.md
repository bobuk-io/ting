Finish Ting PR #132 and preserve the author's commits

First run `git merge gh/pr-132` in the Ticket branch. Read the supplied discussion and merged diff. Preserve the author's commits and both sides of conflicts, including unrelated release notes. Verify PR head ancestry. No dependency on #131 or GitHub merged status.
Keep the PR's launcha.keepSearchFor setting, default 0 (off), clamped to 0...180 seconds, with a 5-second stepper and accurate caption. Test missing, zero, boundaries, out-of-range decoding and round-trip encoding. Use injectable ContinuousClock-based elapsed time that advances during sleep. Test restoration before expiry and clearing after expiry, including a simulated long sleep without real waiting. Preserve selected query text, row identity and delayed Spotlight file selection. Test cancellation of delayed selection on query edits and selection moves.
Default LaunchaController.close(keepSearch:) to false. Explicitly retain on resignedKey, own hotkey toggle, leader and alternate leader, and switches to another Ting panel. Audit direct AppModel calls. Keep model close before panel hiding and before onRequestClose on activation. Add LaunchaKeepSearchTests using the existing presentsWindow: false approach and isolated AppModel fixtures. Exercise retaining and clearing controller paths and dispatch routes. Verify plain close, Esc, ⌘W, Close, result activation, recover on wake/unlock/screen change, pause and Settings via ⌘, reopen empty. A secondary resignedKey during hide cannot override clearing. Use temporary configuration, fake services and no real global hotkeys or synthetic system input.
Leave Lingva's forgetAfterMinutes unchanged, in minutes with default 15 and zero meaning never forget. Keep English docs/CONFIGURING.md and docs/releases/unreleased.md accurate. Credit @pavel-alay for #132 in the existing CONTRIBUTORS.md row and unreleased notes. Report why landing needs no change. Build and run tests without warnings. No release or deploy.

## Files

- `Sources/Ting/Launcha/LaunchaModel.swift`
- `Sources/Ting/Launcha/LaunchaPanel.swift`
- `Sources/Ting/Model/AppModel.swift`
- `Sources/TingCore/Config.swift`
- `Sources/Ting/Settings/SettingsRoot.swift`
- `Tests/TingServiceTests/LaunchaModelTests.swift`
- `Tests/TingServiceTests/LaunchaKeepSearchTests.swift`
- `Tests/TingCoreTests/ConfigTests.swift`
- `docs/CONFIGURING.md`
- `docs/releases/unreleased.md`
- `CONTRIBUTORS.md`