Finish Ting PR #128 and preserve the author's commits

First run `git merge gh/pr-128` in your branch. Keep the author's commits, resolve conflicts preserving current main and the PR's intent, and address the supplied review discussion. Read Vendor/BobukKit/README.md, AGENTS.md and COOKBOOK.md before UI work.

- Keep the PR's real gear marker for launcha, selecta, Clipbawd, Emojja and My Schedule. Test that ⌘K anchors at the actual gear center, mouse opening uses the pointer, and the marker-free fallback remains intact for Chatta and the window switcher.
- Keep the live GlyphButton mounted throughout menu tracking. Draw the lit appearance in a separate non-intercepting layer. Verify that tracking lights the gear for either opening route, closing clears forced lighting and a stationary pointer retains hover. Preserve the existing offscreen preview behavior.
- Defer LaunchaController's frame change beyond onGeometryChange, coalesce pending measurements, skip unchanged frames and avoid stale updates after closing or reopening. Keep the existing screen-derived list limit. Add LaunchaWindowFitTests exercising the production fit path with a test panel. Cover growth, shrinkage, stable top edge, screen-height cap and latest measurement winning a rapid sequence. Verify no synchronous resize inside the geometry callback.
- Extend PanelActionMenuTests and PanelFooterTests with hosted UI fixtures using larger text and the open 'Search Desktop, Documents and Downloads?' explanation, including both together. Exercise keyboard and click presentation, gear placement, hover retention and footer visibility using isolated fixtures and injected menu presentation. Check rapid changes for AppKit layout warnings and report the result.
- «you check» [open: app] [check: agent] Inspect launcha during rapid query growth and deletion with demo results, larger text and the explanation open. Confirm no visible flicker or clipped footer and no AppKit layout warning. Use temporary TING_CONFIG and isolated demo data, no real folder access, real global hotkeys or synthetic system keypresses.
- Verify gh/pr-128 is an ancestor of HEAD. Credit @pavel-alay for #128 in the existing CONTRIBUTORS.md and Sources/TingCore/Contributors.swift entries and docs/releases/unreleased.md in English. Report that landing needs no change because existing copy does not specify this geometry. Leave Vendor/BobukKit, permissions, menu contents and release versions unchanged. Do not publish.
- Focused tests, build and full Swift tests pass without warnings.

## Files

- `Sources/Ting/UI/PanelFooter.swift`
- `Sources/Ting/MenuBar/PanelActionMenu.swift`
- `Sources/Ting/MenuBar/StatusItemController.swift`
- `Sources/Ting/Launcha/LaunchaPanel.swift`
- `Sources/Ting/Launcha/LaunchaView.swift`
- `Tests/TingServiceTests/PanelActionMenuTests.swift`
- `Tests/TingServiceTests/PanelFooterTests.swift`
- `Tests/TingServiceTests/LaunchaWindowFitTests.swift`
- `CONTRIBUTORS.md`
- `Sources/TingCore/Contributors.swift`
- `docs/releases/unreleased.md`