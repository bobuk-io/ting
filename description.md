Unify clickable footers across Ting panels

Resolve Ting #98 in one Ticket. Capture baseline screenshots before editing. Read Vendor/BobukKit/README.md, AGENTS.md and COOKBOOK.md. Extract the clickable hint behavior from MicroAppFlowView (#91) into one Ting PanelFooter. Replace the static ShortcutFooter uses in launcha, Clipbawd, Emojja, My Schedule and the leader menu. Use BobukKit palette, metrics, text scale and GlyphButton. Leave Vendor, Chatta and WindowSwitch unchanged.
- All six panel types use the same footer height at equal scale, monospaced font, primary key color and muted lowercase action text. Preserve shortcut notation. Clipbawd displays “this session only” as muted noninteractive text in the same font without MonoLabel capitalization.
- Each key/action pair is one clickable target with the gear's hover plate. Reuse keyboard command handlers with current selection, availability and settings. Execute once without taking keyboard focus or synthesizing keys. Give Emojja group directions separate targets. Preserve settings actions and special arrow shortcuts without restoring ordinary arrow navigation hints.
- Add PanelFooterTests in TingServiceTests covering displayed command bindings and invocation across the six panel types, including conditional launcha commands, leader schedule and submenu states, Clipbawd paste modes, both Emojja group directions, My Schedule and micro-app approval, form, interaction, working, result and pending-link states. Exercise focus, hover styling and layout at normal and enlarged text scale with rendered views or measured geometry. Assert equal footer heights, no clipped labels or overlapping hit targets and accessible gears. Use isolated fixtures and spy callbacks, no real hotkeys or user data.
- Attach matching before/after screenshots of all six panel types to the Report, including each listed micro-app state and examples of hint and gear hover. Use temporary TING_CONFIG and demo data. Inspect the images for the stated visual criteria. Keep comparison artifacts out of shipping sources. Note that the landing copy needs no change.
- Build and full tests pass without warnings.

## Files

- `Sources/Ting/UI/PanelFooter.swift`
- `Sources/Ting/Launcha/LaunchaView.swift`
- `Sources/Ting/Launcha/LaunchaPanel.swift`
- `Sources/Ting/Clipbawd/ClipbawdView.swift`
- `Sources/Ting/Clipbawd/ClipbawdPanel.swift`
- `Sources/Ting/Emojja/EmojjaView.swift`
- `Sources/Ting/Emojja/EmojjaPanel.swift`
- `Sources/Ting/Schedule/ScheduleView.swift`
- `Sources/Ting/Schedule/SchedulePanel.swift`
- `Sources/Ting/Leader/LeaderMenuView.swift`
- `Sources/Ting/Leader/LeaderPanel.swift`
- `Sources/Ting/Micro/MicroAppFlowView.swift`
- `Tests/TingServiceTests/PanelFooterTests.swift`