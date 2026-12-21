Merge Ting PR #129 and fix Lingva result freshness, help and privacy disclosures

First run `git merge gh/pr-129` in the Ticket branch. Preserve the author's commits and both sides of conflicts. Read the PR discussion in the Handoff and the merged diff. Keep Lingva off by default and preserve the PR's features. Extend Pavel Alay's existing entry in CONTRIBUTORS.md and Sources/TingCore/Contributors.swift with Lingva (#129). The PR head must be an ancestor of HEAD. CM handles landing.

In LingvaModel.textChanged(), immediately mark previous rows loading on a nonempty edit before waiting for the typing pause. Keep the empty-input clear path. Make selectedText and learnEntry unavailable for stale results. Guard menu availability and execution of Copy, Paste and Learn, including commands from an already open menu. An old cancelled response must not restore stale results. Return and Command-Return before readiness must translate the current input immediately without delivering old text. Once ready, Return pastes into the previously active app and Command-Return copies. Learn uses the current entry when enabled.

Add LingvaFreshnessTests in TingServiceTests with a controlled mock translator and isolated delivery and learning effects. Complete A, type B, exercise each Return variant before the pause expires and assert an immediate request for B with no delivery of A. Cover menu availability and execution, late completion of A, clearing input, normal delivery and learning of B, and default-disabled behavior. Use deterministic synchronization, temporary TING_CONFIG, memory keys and test doubles. No real translator calls, global hotkeys or synthetic system input.

Correct LingvaInputField accessibility help and the LingvaController header and target comments. Update README Use > Settings sidebar list and Privacy and permissions. In that privacy section and beside Translate with in LingvaSettingsView, explain automatic transmission to the selected DeepL or Google service after each typing pause, extra requests for synonyms, on-device Apple translation and Keychain storage of API keys. Reuse existing engine notes. Add LingvaDocumentationTests to check these disclosures in their proper locations, the sidebar entry, the key descriptions and both contributor entries. Keep documentation in English.

Run focused checks during work. The build and full suite must pass. No release or deploy. Record that the landing page needs no change until the release and carry the author's credit into the release handoff.

## Files

- `Sources/Ting/Lingva/LingvaModel.swift`
- `Sources/Ting/Lingva/LingvaController.swift`
- `Sources/Ting/Lingva/LingvaInputField.swift`
- `Sources/Ting/Settings/LingvaSettingsView.swift`
- `Sources/TingCore/LingvaSettings.swift`
- `Sources/TingCore/PanelActions.swift`
- `Sources/TingCore/Contributors.swift`
- `Tests/TingCoreTests/LingvaTests.swift`
- `Tests/TingCoreTests/PanelActionsTests.swift`
- `Tests/TingServiceTests/LingvaFreshnessTests.swift`
- `Tests/TingServiceTests/LingvaDocumentationTests.swift`
- `README.md`
- `CONTRIBUTORS.md`