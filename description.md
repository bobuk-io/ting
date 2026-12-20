Keep one Ting micro-app panel after focus loss

Implement Ting #79 step 1. Read Vendor/BobukKit/README.md, AGENTS.md and COOKBOOK.md in that directory before UI work. Keep the existing BobukKit panel and flow controller.
- Add microApps.keepPanelsFor to MicroAppsSettings and Settings → Micro-apps. Use integer seconds, default 0, range 0–180, clamped on decode like runningPanelDelay. Test missing, zero, intermediate, 180, both out-of-range values, encode/decode and the Settings binding.
- At 0 preserve dismiss(.resignedKey) behavior. Results, forms and questions close. A working run continues and presents its result as before. Approval always closes with refusal on focus loss.
- At a positive value hide the working, result, form or interaction panel on focus loss and retain one in-memory session. Preserve output, form values, typed answer and selected choice. Hidden output, questions and completion update the session without presenting a window or taking focus. The micro-app timeout still stops execution and leaves a timeout note with partial output.
- Restore the retained session on the same micro-app hotkey or invocation of launcha, including its hotkey, double tap and open action. Do not restart the run or open launcha over it. Cancel expiry on return and start a fresh interval on the next focus loss.
- On expiry or another micro-app start, discard the old session, cancel unfinished work and release pending answers exactly once. Guard against stale timers, late answers and cancelled run updates affecting a newer session. Preserve explicit Esc, ⌘W and close-button behavior without retaining a closed session.
- Leave launcha query and selection, Running reveal delay, running_panel: toast and existing result delivery unchanged. Do not persist sessions.
- Add MicroAppRetentionTests with controllable time and fake execution covering these transitions, both restore routes, single execution, hidden updates without presentation, timeout output, repeated hiding, replacement, expiry and stale callbacks. Test explicit close, approval refusal and zero behavior. Use temporary TING_CONFIG and its micro-app folder, no real hotkeys, synthetic input or personal data.
- Document the key, units, limits, default, restore, timeout and reset behavior in English in docs/CONFIGURING.md. No release or publishing.

## Files

- `Sources/TingCore/Config.swift`
- `Sources/Ting/Settings/SettingsRoot.swift`
- `Sources/Ting/Micro/MicroAppFlowController.swift`
- `Sources/Ting/Model/AppModel.swift`
- `Tests/TingCoreTests/ConfigTests.swift`
- `Tests/TingServiceTests/MicroAppLivePanelTests.swift`
- `Tests/TingServiceTests/MicroAppInteractionFlowTests.swift`
- `Tests/TingServiceTests/MicroAppRetentionTests.swift`
- `docs/CONFIGURING.md`