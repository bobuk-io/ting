Merge Ting PR #127 and rank exact Launcha names and aliases first

Start your branch with `git merge gh/pr-127`. Preserve Pavel Alay's commits and resolve any conflicts against current Ting. The PR head must be an ancestor of HEAD.

- In LaunchaSearch.ranksBefore compare whether quality is .exact before comparing tiers. Update the ranking documentation in Launcha.swift. Keep the existing name and searchNames matcher, including normalization and keyboard layout handling.
- Preserve the existing comparator order when both matches are exact or neither is exact. Leave settings, usage history and empty-query behavior unchanged.
- Add regression tests in LaunchaSearchTests proving that Desktop with quicklink alias `dt` beats a more frequently used initials match for `dt`. Cover two exact matches, non-exact matches and an empty query with their previous ordering rules.
- Update running-order tests so `safari` ranks Safari above 1Password for Safari with the extension running and .higher, and with Safari running and .lower. Verify that `sfr` still respects both running-order settings.
- Update README.md in English to explain that an exact name or alias ranks first, ahead of running status and usage. Credit Pavel Alay (@pavel-alay) for #127 in his existing CONTRIBUTORS.md row and in docs/releases/unreleased.md, preserving previous credits.
- Run the focused suite, build and full Ting tests without warnings using temporary configuration. Report that the landing page needs no change because its Quicklinks description does not specify ranking. Do not release or deploy.
- «you check» [open: file Tests/TingCoreTests/LaunchaTests.swift] [check: person, 1Password access risk] Confirm that 1Password for Safari is only a simulated search candidate and the change requires no access to 1Password or its credentials.

## Files

- `Sources/TingCore/Launcha.swift`
- `Tests/TingCoreTests/LaunchaTests.swift`
- `README.md`
- `CONTRIBUTORS.md`
- `docs/releases/unreleased.md`