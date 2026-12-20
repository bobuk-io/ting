Merge Ting PR #126 and finish the Launcha Spotlight startup fix

First run `git merge gh/pr-126` in the Ticket branch. Preserve the author's commits and resolve any conflicts keeping both sides. Read the PR discussion in the Handoff and review the merged changes. The PR head must be an ancestor of HEAD.
Keep Spotlight startup on the PR's serial background queue. State and deadline stay on MainActor. Preserve search scopes, folder consent, filtering, sorting and inspection limits. Keep the blocked-start regression test in LaunchaServiceTests and extend coverage where needed. With a controlled startMetadataQuery hook and temporary folders, prove startup runs off the main thread, MainActor remains responsive, cancellation and timeout work before unblocking, and late results or failures cannot overwrite a newer search. Release blocked calls safely in test cleanup.
Restore the four English comments near the relevant logic in LaunchaSpotlight.swift explaining punctuation-only layout variants, the whole-Mac consequence of empty scopes, newest-first sorting under the inspection limit, and the cost of reading FSName instead of using the path. Document the startMetadataQuery test hook and explain that blocked startup can delay cleanup and later searches on the same serial queue. Review the diff for these six explanations.
Extend the existing lmn451 entries in CONTRIBUTORS.md and Sources/TingCore/Contributors.swift without duplicating the contributor. Credit lmn451 for Launcha Spotlight responsiveness in PR #126 in CONTRIBUTORS.md and docs/releases/unreleased.md. Keep documentation in English. Confirm in the Report that the landing page needs no change because search features and settings are unchanged. No version bump or publication.
Run focused tests during development. The build and full Swift suite must pass without warnings.

## Files

- `Sources/Ting/Services/LaunchaSpotlight.swift`
- `Tests/TingServiceTests/LaunchaServiceTests.swift`
- `CONTRIBUTORS.md`
- `Sources/TingCore/Contributors.swift`
- `docs/releases/unreleased.md`