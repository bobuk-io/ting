Влить готовую ветку reminder#01 (PR #111 Add Reminder) с исправленной проверкой каталога

Ticket reminder#01 (PR #111 Add Reminder by Serhiy Zabolotnyy) is done in branch `cm/reminder-01` (head commit 491aa97 on top of the PR merge 8cf01c7). The Merge train returned it twice only because one check line was wrong: it read `['apps']` from docs/micro-apps/gallery/catalog.json, but the catalog is `{version, listings}`. This Ticket lands that same work with the corrected check.

1. The only step: `git merge --no-ff cm/reminder-01` (if the ref is gone, merge commit 491aa97). It merges cleanly with main. Do not squash or rewrite commits, and do not redo the work.
2. Change nothing else, unless a check below is red. In that case fix only what that check names.

Criteria:
- The author's PR head gh/pr-111 is an ancestor of the branch.
- The add-reminder entry in `listings` has requirements with "macOS osascript" and without "No additional tools".
- AddReminderTests (with the trim test), MicroAppGalleryTests, ContributorsTests and AboutCreditsTests pass.
- CONTRIBUTORS.md has no "- @Disconnecter" line, and Serhiy Zabolotnyy's row names #111.
- swift build passes.

No release, no version bump, no landing change: the "Release Ting 0.7.36" Ticket announces it and credits the author.