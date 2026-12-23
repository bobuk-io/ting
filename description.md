Finish Ting PR #131 and make approval refusal consistent across launcha gestures

First run `git merge gh/pr-131` in the Ticket branch. Preserve the author's commits and resolve conflicts keeping both sides. Read the PR discussion in the Handoff and the BobukKit README, AGENTS and COOKBOOK before changing panel or hotkey handling. Finish the PR's existing toggleMicroFlow implementation.
With keepPanelsFor above zero, consume a double tap that began with a visible micro-app panel even if the flow has already closed. LeaderPanel makes selecta key immediately, including during showDelay. Refuse an approval without retaining it or opening launcha. If the run finishes on its own between taps, consume that gesture too. The next fresh gesture opens launcha.
Extend MicroAppRetentionTests using temporary configuration, simulated callbacks and controlled focus loss, without global hotkeys or synthetic keystrokes. Cover approval with the launcha hotkey and quick and slow double taps, including first-tap focus loss before delayed visibility. Assert refusal, no saved approval, no execution, no retained panel and launcha closed. Test independent completion between taps and the next gesture. Preserve the PR's Running toggle test. Verify form, question, result and Running hide and restore without lost state or a second run, and fresh gestures open launcha after Esc or expiry. Cover fallback when a live run has neither a visible nor a retained panel before runningPanelDelay, in running_panel: toast mode and after keys or paste hides it. Preserve keepPanelsFor: 0 and restore-only behavior for Open launcha from the menu or selecta binding.
In English, narrow the toggleMicroFlow comment and docs/CONFIGURING.md to visible or retained panels, explain approval refusal and live runs without a panel. Keep docs/releases/unreleased.md accurate and credit @pavel-alay there and in the existing CONTRIBUTORS.md row for #131. Keep the existing About contributor identity. Report that the landing guide already describes retained-panel restoration correctly. No release or deploy. The PR head must be an ancestor of HEAD. Build and tests pass without warnings.

## Files

- `Sources/Ting/Model/AppModel.swift`
- `Sources/Ting/Micro/MicroAppFlowController.swift`
- `Tests/TingServiceTests/MicroAppRetentionTests.swift`
- `docs/CONFIGURING.md`
- `docs/releases/unreleased.md`
- `CONTRIBUTORS.md`