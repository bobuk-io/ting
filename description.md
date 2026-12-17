Release Ting 0.7.36

Prepare the Ting 0.7.36 release (Add Reminder). Do not run release_next.sh, release.sh, publish.sh or install.sh; the person releases with Deploy ting («Выложить»).

Criteria:
- version.env: MARKETING_VERSION=0.7.36 and BUILD_NUMBER=51 (was 0.7.35 / 50).
- Sources/TingCore/TingVersion.swift: marketing = "0.7.36"; AgentPromptTests (sourceVersionMatchesVersionEnv) passes.
- New docs/releases/v0.7.36.md in English, same format as docs/releases/v0.7.35.md. Section New: **Add Reminder** micro-app in the gallery (Settings › Micro-apps › Browse Gallery): the user types a title, Ting shows it for review, and after Continue a reminder with no date goes to the default Apple Reminders list; it needs the Automation permission for Reminders. The Automation prompt text (NSAppleEventsUsageDescription in Scripts/Info.extra.plist, already in main) now mentions Reminders (#111, Serhiy Zabolotnyy). Add the line «Thanks to Serhiy Zabolotnyy.» Add any other user-visible change from `git log v0.7.35..main`; leave out internal changes. End with the BobukKit version from Vendor/BobukKit/VERSION and a line that settings, bindings, micro-apps and history are compatible with 0.7.35.
- The diff touches only version.env, Sources/TingCore/TingVersion.swift and docs/releases/v0.7.36.md. Do not change Ting code, add-reminder.yaml, catalog.json, CONTRIBUTORS.md, Vendor/BobukKit or Scripts/release.

## Files

- `version.env`
- `Sources/TingCore/TingVersion.swift`
- `docs/releases/v0.7.36.md`