Merge Ting PR #125 and cap overlapping Poppa bursts at four

First run `git merge gh/pr-125` in the Ticket branch. Preserve the author's commits and resolve conflicts keeping both sides. Read the PR discussion in the Handoff and the BobukKit README, AGENTS and COOKBOOK before changing overlay code. The PR head must be an ancestor of HEAD.
Keep the PR's shared overlay per display and independent burst endings. Set PoppaShow.maxBursts to 4, counting whole active bursts across displays. When another burst exceeds the cap, evict the oldest active burst through remove(where:). Keep an overlay until its last user ends. Leave settings, physics and Reduce Motion unchanged.
Add testBurstLimitEvictsOldest to PoppaServiceTests using synthetic displays, no presented windows and captured scheduled endings. Assert the cap equals four, fire maxBursts + 1 times, verify the first four coexist before overflow, then verify the oldest roots are cleared on each display and the four surviving bursts retain their sublayers and shared overlay state. Invoke the dropped burst's stale ending and assert no change. End the survivors independently and verify final cleanup. Use temporary configuration and fake hotkeys.
In docs/CONFIGURING.md document the four-burst cap and oldest-first eviction next to 'Firing again adds a burst to those in the air'. Credit Pavel Alay for #125 in his existing CONTRIBUTORS.md entry and keep About Ting consistent. Note the credit for the next release in the Report and record that landing copy needs no change. Build and tests pass without warnings. No release or deploy.

## Files

- `Sources/Ting/Poppa/PoppaShow.swift`
- `Tests/TingServiceTests/PoppaServiceTests.swift`
- `docs/CONFIGURING.md`
- `CONTRIBUTORS.md`
- `Sources/TingCore/Contributors.swift`