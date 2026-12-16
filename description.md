Release Ting 0.7.35 (Quicklinks)

Prepare the Ting 0.7.35 release in main. qlinkfix#02 (merge 363f57d, fix 33ac4c1) is already in main, so the release notes describe its behaviour. Do not change app code, Vendor/BobukKit or Scripts/release. Never run release_next.sh, release.sh, publish.sh, install.sh or cm deploy: the person presses «Выложить» of ting after landing.

Criteria:
- version.env: MARKETING_VERSION=0.7.35 and BUILD_NUMBER=50 (was 49); Sources/TingCore/TingVersion.swift: marketing = "0.7.35". The test sourceVersionMatchesVersionEnv (Tests/TingCoreTests/AgentPromptTests.swift) passes.
- New docs/releases/v0.7.35.md in English, shaped like docs/releases/v0.7.34.md (`# Ting 0.7.35`, `## New`). Item **Quicklinks**: named links (a web URL, a deep link such as slack://open, a file or folder path; a host without a scheme opens as https://) that launcha finds by name or alias, with an optional «Open with» app (openWith) and an optional global hotkey; edit them in Settings › Quicklinks or in `quicklinks` of config.json. Hotkey conflict rules as written in docs/CONFIGURING.md (micro-app and window hotkeys win over a quicklink, a quicklink wins over appHotkeys). Mark it (#110, Pavel Alay). Our follow-ups in the same item or a separate line: each entry has its own hotkey, ⌘⇧K on a launcha row sets the hotkey of that very quicklink, and the hotkey of a removed quicklink does not touch the app hotkey with the same key. Then `Thanks to Pavel Alay.` and a line starting with `BobukKit 0.17.3` (the value of Vendor/BobukKit/VERSION) plus a compatibility sentence. Decide that sentence from the code of tag v0.7.34 (`git show v0.7.34:Sources/...` for the config load/save code): if 0.7.34 does not keep an unknown `quicklinks` key when it saves settings, say plainly that Ting 0.7.34 drops quicklinks when it saves settings. Nothing about spruce or other service commits (only the Quicklinks commits c5c3c07, ca153ad, ad088cc, 33ac4c1 and CONTRIBUTORS are user-facing since v0.7.34).
- README.md, section Use: a new **Quicklinks** item (what it is, Settings › Quicklinks, ⌘⇧K in launcha, link to docs/CONFIGURING.md#quicklinks); the Settings item's sidebar list adds Quicklinks after Bindings, the order of Sources/TingCore/SettingsCatalog.swift.
- CONTRIBUTORS.md: the Pavel Alay row ends with `Quicklinks (#110)`.
- Scripts/release/doctor.sh (read-only) prints no FAIL line for the version file or docs/releases; other FAIL lines from Keychain or GitHub access on the Worker machine go to the Report, they are not this Ticket's problem.
- Commit: `release: Ting 0.7.35`.

## Files

- `version.env`
- `Sources/TingCore/TingVersion.swift`
- `docs/releases/v0.7.35.md`
- `README.md`
- `CONTRIBUTORS.md`