Release Ting 0.7.37: version, release notes and README for Switch Window and window layouts

Release Ticket for Ting 0.7.37. No app code changes. Do not touch Vendor/BobukKit or Scripts/release. Never run release_next.sh, release.sh, publish.sh or install.sh.

Criteria:
- `version.env`: MARKETING_VERSION=0.7.37, BUILD_NUMBER=52. Keep the comment line.
- `Sources/TingCore/TingVersion.swift`: `marketing = "0.7.37"`. `AgentPromptTests.sourceVersionMatchesVersionEnv` stays green.
- New `docs/releases/v0.7.37.md`, in English, in the format of v0.7.35.md and v0.7.36.md. Take the facts from the commit messages b6ef834, 2f830e5, 84d252c, 4ab7ee3, cbb738f and 3aa4404 and from `docs/CONFIGURING.md` (sections «Switch Window» and «Window layouts»). The New section covers:
  • Switch Window: a list of the open windows of every app. It opens from the Ting menu, from launcha, from a selecta binding ("open": "windows") or from a hotkey in Settings › Windows. Typing filters it, and Return raises the window, even a minimized one.
  • launcha finds up to 5 open windows by title (Settings › Keys & Launch › launcha › Open windows, on by default).
  • An app whose windows are all on another Space or in full screen shows as one row.
  • It needs Accessibility, not Screen Recording. Window titles stay in memory only while the list is open.
  • Window layouts (#112, requested by Serhiy Zabolotnyy): Settings › Windows › Layouts › Save Current Windows…. A `layout` binding or a hotkey restores a layout. Ting waits up to 10 s for apps it launches and shows one toast that lists what failed.
  Last lines: BobukKit 0.17.3. Settings are compatible with 0.7.36, but on save 0.7.36 drops `windowManagement.layouts`, `windowSwitch` and `launcha.windows`. It keeps the "windows" and `layout` bindings but does not run them. So do not go back to 0.7.36 if you want to keep your layouts. Check each fact against the code or CONFIGURING.md. Use the wording in the code when it differs from this list.
- README.md: add one sentence to the «Window management» bullet. It says that Settings › Windows › Layouts saves the current windows as a layout and that a binding or a hotkey restores it, and it links to `docs/CONFIGURING.md#window-layouts`.
- Commit: `Release Ting 0.7.37`.

## Files

- `version.env`
- `Sources/TingCore/TingVersion.swift`
- `docs/releases/v0.7.37.md`
- `README.md`