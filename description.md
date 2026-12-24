Share Keep search after closing across four Ting panels

Read Vendor/BobukKit/README.md, Vendor/BobukKit/AGENTS.md and Vendor/BobukKit/COOKBOOK.md before changing UI or infrastructure. Extend existing launcha behavior with shared pure logic in TingCore and independent in-memory state per panel.
- Move keepSearchFor to the root of Config. Decode integer seconds, default to 0, clamp to 0–180 and encode only the root key. Accept and discard lingva.forgetAfterMinutes without conversion. Published v0.9.0 has no nested keepSearchFor. Recheck published releases before editing and record version evidence in the Report. Ignore launcha.keepSearchFor unless it has shipped since then, in which case read it only when the root key is absent.
- Move the single Keep search after closing row to Settings › General. Use a 0–180 second stepper with step 5, Off at zero and a hint naming launcha, Lingva, Emojja and Clipbawd. Remove the Lingva picker and obsolete choices.
- For each of those four panels, keep its own query from the time of focus loss, hotkey toggle, leader invocation or switch to another Ting panel. Restore only when elapsed time is strictly less than the configured duration. Replace launcha's inclusive boundary and update its existing test. Off clears hidden state immediately, including across re-enabling. Preserve launcha's selected result and query selection. Explicit opening text wins.
- Esc, ⌘W, Close and using a result discard that panel's saved search, including a result that opens another panel. Wake and unlock clear all four saved searches even after focus loss has hidden them. Clear Lingva's old translation with forgotten input and prevent stale translation completion from restoring it.
- Keep Chatta, clipboard history, recent emoji, launch history and actions designed to leave a panel open unchanged. Never persist retained queries to disk.
- Update English configuration documentation and examples. Revise the existing docs/releases/unreleased.md entry retaining #79, #132 and @pavel-alay. Explicitly describe Lingva's immediate default clearing, Esc clearing and how Keep search after closing restores retention for up to 180 seconds. Remove obsolete configuration instructions. Do not release or send messages.
- Extend ConfigCodecTests and replace obsolete Lingva tests. Cover missing, zero, 180, both out-of-range values, round trips, discarded legacy fields, release-dependent nested-key behavior and root precedence. Add KeepSearchSettingsTests for the actual settings row, its location, range, step, display, hint, absence of old controls and documentation requirements.
- Add PanelKeepSearchTests using the existing LaunchaKeepSearchTests fixture pattern, a controlled clock, temporary TING_CONFIG and fake services. Exercise actual panel close and open paths for every reason above, before, exactly at and after expiry, Off, independent queries, disabling while hidden, wake and unlock after focus loss, cross-panel result use, explicit text, Lingva translation clearing and actions that stay open. Preserve launcha selection coverage. Use no real accounts, system clipboard, global hotkeys or posted keys. Run swift build and the full swift test as final Worker validation and report results.

## Files

- `Sources/TingCore/Config.swift`
- `Sources/TingCore/LingvaSettings.swift`
- `Sources/TingCore/SearchRetention.swift`
- `Sources/Ting/Settings/SettingsRoot.swift`
- `Sources/Ting/Settings/LingvaSettingsView.swift`
- `Sources/Ting/Model/AppModel.swift`
- `Sources/Ting/Launcha/LaunchaModel.swift`
- `Sources/Ting/Launcha/LaunchaPanel.swift`
- `Sources/Ting/Lingva/LingvaController.swift`
- `Sources/Ting/Lingva/LingvaModel.swift`
- `Sources/Ting/Emojja/EmojjaPanel.swift`
- `Sources/Ting/Clipbawd/ClipbawdPanel.swift`
- `Tests/TingCoreTests/ConfigTests.swift`
- `Tests/TingCoreTests/LingvaTests.swift`
- `Tests/TingServiceTests/LaunchaKeepSearchTests.swift`
- `Tests/TingServiceTests/LaunchaModelTests.swift`
- `Tests/TingServiceTests/PanelKeepSearchTests.swift`
- `Tests/TingServiceTests/KeepSearchSettingsTests.swift`
- `docs/CONFIGURING.md`
- `docs/releases/unreleased.md`