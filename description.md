Finish Ting Poppa PR #122

First run `git merge --no-ff gh/pr-122` on the Ticket branch and preserve Pavel Alay’s commits. Before editing the overlay, read `Vendor/BobukKit/README.md`, `Vendor/BobukKit/AGENTS.md` and `Vendor/BobukKit/COOKBOOK.md`. Keep the name Poppa and verify `poppa` and `confetti` search, menu, launcha, selecta binding and global hotkey dispatch, pause, hotkey reservation and config round trips.
- Replace the 120 Hz timer and `PoppaBurst.step` with one Core Animation group per particle and bounded keyframes prepared once per burst. Keep the two cannons, flight, rotation, drawn shapes, emoji and 1000-per-cannon limit. Test setup for three synthetic screens at the maximum (6000 particles), animation installation and cleanup on completion, stop and retrigger, including stale completion callbacks. Inspect the diff for recurring main-thread layer work and record maximum-burst setup time on the test Mac in the Report.
- Use `BobukPanel(contentRect:kind: .hud)` with `.screenSaver`. Test the overlay without ordering windows onscreen for transparency, mouse pass-through, no key or main focus, window level, `canJoinAllSpaces` and `fullScreenAuxiliary`. Test `all` with the display list and `current` with the pointer display. If AppKit proves HUD incompatible, document the reproducible failure in `PoppaShow` and make the same overlay tests pass against the fallback.
- Keep one skin-tone picker in Settings › Emojja & Poppa. Normal firing, Preview, automatic previews and emoji-set labels use `emojja.skinTone`. Test that the Emojja value wins when both config keys are present and saving omits `poppa.skinTone`. Verify the second picker is removed in the diff. Inject Reduce Motion in the service tests and verify normal firing and previews use up to 12 stationary pieces per display with a 0.5-second fade. Make `PoppaPieces.layer(_:color:)` exhaustive with explicit `.emoji` and its paper fallback. Use temporary config and fake hotkeys in tests.
- Document the shared tone and Reduce Motion in English in the README and `docs/CONFIGURING.md`. Credit Poppa (#122) to Pavel Alay in the existing contributor entries and in a note for the next release at `docs/releases/unreleased-poppa.md`. Keep the version and published release notes intact. The current landing pages cover shipped releases. Record that their Poppa update belongs with the release that ships it. Run the full `swift test` through Ting’s existing CM repository check.

## Files

- `Sources/Ting/Poppa/PoppaShow.swift`
- `Sources/Ting/Poppa/PoppaPieces.swift`
- `Sources/Ting/Model/AppModel.swift`
- `Sources/Ting/Settings/EmojjaSettingsView.swift`
- `Sources/Ting/Settings/PoppaSettingsSections.swift`
- `Sources/TingCore/PoppaSettings.swift`
- `Sources/TingCore/Contributors.swift`
- `Tests/TingCoreTests/PoppaTests.swift`
- `Tests/TingServiceTests/PoppaServiceTests.swift`
- `README.md`
- `docs/CONFIGURING.md`
- `CONTRIBUTORS.md`
- `docs/releases/unreleased-poppa.md`