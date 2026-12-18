Finish Ting PR #115 for OpenAI-compatible Chatta

First merge PR #115 into the Ting Worker branch with `git merge --no-ff gh/pr-115`. If that ref is absent, fetch `pull/115/head` and merge `FETCH_HEAD` with `--no-ff`. Keep both original commits by @lost-illusion in branch history. [Ting PR #115](https://github.com/bobuk-io/ting/pull/115)

Read the vendored BobukKit README, AGENTS and COOKBOOK. Import the landed kit with `Scripts/update_bobukkit.sh`. Use its shared reply component for streaming and completed assistant turns in OpenAIChatView. Wire ↑ and ↓ in OpenAIChatView to the shared history through OpenAIChatSession and restore the footer hint in ChattaView. Match ACP recall, including leaving a nonempty draft alone when starting recall and restoring the saved draft after the newest entry.

Extend the existing `isLocalAddress` validator to accept `.local` hosts, including `http://studio.local:11434/v1`, IPv4 `169.254.0.0/16`, and IPv6 `fe80::/10` through the existing IPv6 literal parser. Test the range boundaries, keep HTTPS required for external hosts, and verify redirects are blocked.

Fix the existing Save Connection flow, which currently saves config before writing the Keychain item. Compare normalized `completionsURL` values. A successful endpoint change removes the old item and uses only credentials scoped to the new endpoint, both with a new key and with a blank key field. Saving the same endpoint with a blank key keeps its key. A failed config write, key write, or old-item deletion leaves the prior connection and credential usable and preserves any existing destination key. Show the `URLError` diagnostic in the transcript for local-network permission denial, connection refusal, and timeout.

Extend OpenAIChattaTests and the Chatta controller test to exercise the production reply and composer paths with a mock provider, a temporary config, and an injected credential store. Assert formatted Markdown for streamed and completed replies, exact raw copy through double-click and Copy Markdown using an isolated pasteboard, history navigation, credential rollback, and the three distinct error messages. Keep Configure Ting and `chatta:` micro-apps on ACP.

Credit @lost-illusion in the existing contributor entries and in an unreleased note for the first Ting release that ships this work. Record in the Report that the current landing copy describes published versions and that the direct provider announcement belongs with its release. `swift build` and the full `swift test` must pass without warnings. Confirm both results in the Worker Report.

## Files

- `Sources/Ting/Chatta/ChattaView.swift`
- `Sources/Ting/Chatta/OpenAIChatView.swift`
- `Sources/Ting/Chatta/OpenAIChatSession.swift`
- `Sources/Ting/Chatta/OpenAIChatClient.swift`
- `Sources/Ting/Settings/OpenAIChatSettings.swift`
- `Sources/Ting/Model/AppModel.swift`
- `Tests/TingServiceTests/OpenAIChattaTests.swift`
- `Tests/TingServiceTests/ChattaServiceTests.swift`
- `Vendor/BobukKit/MANIFEST.sha256`
- `Vendor/BobukKit/VERSION`
- `CONTRIBUTORS.md`
- `Sources/TingCore/Contributors.swift`
- `docs/releases/unreleased.md`