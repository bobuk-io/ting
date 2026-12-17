Merge PR #111 Add Reminder and finish it: osascript requirement, trimmed title, contributor entry

Take PR #111 by @Disconnecter (Serhiy Zabolotnyy): a micro-app listing called Add Reminder in the Ting Micro-app Gallery. Keep the author's commits and add the small follow-ups below.

1. The first step in the Ticket branch is `git merge --no-ff gh/pr-111` (the ref exists in the ting clone). It merges cleanly with main. Do not squash or rewrite the author's commits.
2. In `docs/micro-apps/gallery/catalog.json`, the `add-reminder` entry: change `requirements` so it names macOS osascript, like the toggle-macos-theme listing does, and drop "No additional tools". Example: "macOS osascript, Apple Reminders with a default list, and Automation permission for Ting to control Reminders."
3. In the command step of `docs/micro-apps/gallery/add-reminder.yaml`, trim leading and trailing spaces, tabs and newlines from `$TING_TITLE` in POSIX sh, with no external tools (parameter expansion only). Pass the trimmed string to osascript, still as its own argv item (`osascript - "$title"`). Leave inner whitespace as it is. The review text step still shows the title as entered. Keep the -1743 and -1728 hints unchanged.
4. Recompute the `sha256` of the add-reminder entry in catalog.json from the new YAML bytes. MicroAppGalleryTests checks it.
5. In `Tests/TingServiceTests/AddReminderTests.swift` (it comes with the merge), add a test: the title "  \tDemo title \n" reaches the stub osascript as "Demo title". Also check that inner spaces survive, for example " a  b " arrives as "a  b". The author's three existing tests stay green.
6. The PR appended the line "- @Disconnecter" at the end of `CONTRIBUTORS.md`. Remove it. Instead, append "Add Reminder in the Micro-app Gallery (#111)" to Serhiy Zabolotnyy's existing table row. In `Sources/TingCore/Contributors.swift`, add "Add Reminder" to his contributions, so About Ting matches the file.
7. Keep the PR's change to NSAppleEventsUsageDescription in `Scripts/Info.extra.plist` as is. Do not change Ting logic, the micro-app format or other listings. No release, no version bump, no landing change: the "Release Ting 0.7.36" Ticket announces it and credits the author.

Criteria:
- The author's PR head is an ancestor of the branch.
- AddReminderTests pass, including the new trim test.
- MicroAppGalleryTests pass: the catalog matches the YAML and the sha256 is correct.
- ContributorsTests and AboutCreditsTests pass.
- The add-reminder requirements contain "macOS osascript" and do not contain "No additional tools".
- CONTRIBUTORS.md has no "- @Disconnecter" line, and his table row names #111.
- `swift build` passes.

## Files

- `docs/micro-apps/gallery/add-reminder.yaml`
- `docs/micro-apps/gallery/catalog.json`
- `Tests/TingServiceTests/AddReminderTests.swift`
- `CONTRIBUTORS.md`
- `Sources/TingCore/Contributors.swift`