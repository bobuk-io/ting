Release Ting 0.8.0

- Compare the Ticket base from Ting main with v0.7.37. In the Report, account for chatta115#02, tinglocal#01, poppa#01, tingtoast#02, tingwidth#01, toastidle#02, formcenter#01, micmute#01 and widga117#01. Choose 0.8.0 because direct Chatta, Poppa and Widga add user-facing features. If the comparison shows only fixes, prepare 0.7.38 and report the evidence. If it shows only tests or internal changes, close the Ticket with the comparison and leave landing without an announcement.
- Write English notes in the v0.7.37 format. Move the shipped entries out of docs/releases/unreleased.md and docs/releases/unreleased-poppa.md. For 0.8.0, use separate bullets headed Chatta, Configure Ting, Poppa and Widga, and cover the visible changes to Settings forms, running toasts and micro-app completion notifications. Include the Core Audio measurement only if it led to a user-visible change. Check credits against CONTRIBUTORS.md and the public PRs, including #114, #115, #116, #117, #119, #120 and #122. Record the first release with late completion notifications so landing uses the correct version.
- Read Scripts/release/README.md. Once the notes exist, use Scripts/release/prepare.sh with the selected version. Verify build 53, the exact marketing version and the matching Swift value. Run the focused AgentPromptTests and use the existing CM checks for the full Swift suite. Publication and installation go through the person's Deploy button after landing.

## Files

- `version.env`
- `Sources/TingCore/TingVersion.swift`
- `docs/releases/v0.8.0.md`
- `docs/releases/unreleased.md`
- `docs/releases/unreleased-poppa.md`