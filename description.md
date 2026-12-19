Prepare Configure Ting local models for review

Prepare Ting PR #116 for separate review on fresh CM main after r271. Both r271 Tickets are Done in CM. As the first branch change, run `git merge gh/pr-116` if the updated PR ref contains only `75c7c8c` above that base. If it still includes `67a8351` and `f2c3fca`, merge `75c7c8c` directly. Keep the original commit by @lost-illusion and review the diff against the r271 base for Configure Ting, these fixes, and contributor credit. [Ting PR #116](https://github.com/bobuk-io/ting/pull/116)

Read the vendored BobukKit README, AGENTS and COOKBOOK before touching the app integration. Keep ACP as the Configure Ting default. Use the existing Local API model flow and its diff and Apply Change controls.

- In `OpenAIChatClient.toolResponse`, report refused tool calling for HTTP 400, 422 and 501 only when a bounded read of the error body gives an explicit tool-related rejection. Otherwise return the existing HTTP status error. Extend `OpenAIChattaTests` with mock responses for explicit tool rejection and ordinary errors across those statuses, including context length, bad request, empty and unrecognized bodies, and a fixture that exercises the read limit.
- In `LocalConfigureWorkspace`, surface `SafeFileError.symlink` with the offending component path in the tool reply or the Apply error. Exercise read and stage on a symlinked Ting folder or parent, and insert the symlink after the diff to check the error shown by `OpenAIChatSession.applyProposal`. Verify that a symlink on `config.json` itself still reads and applies through `ConfigStore.writeTarget`, with the link intact. Keep the existing traversal, micro-app symlink, content validation and changed-on-disk checks.
- Update the existing `stage_file` branch to replace the pending proposal only after validation succeeds. Test a valid stage followed by a failed stage in the same turn. The tool response tells the model that the earlier proposal remains under review, and Apply writes that earlier version.
- Add mock-server coverage through the existing local Configure session for `read_file` → `stage_file` → Apply Change, once for `config.json` and once for a micro-app. Check the reviewed diff, original bytes before Apply, replacement bytes after Apply, and refusal to overwrite an intervening disk edit. Use temporary fixtures through `TING_CONFIG` and its micro-app folder.
- In the Worker Run, use Qwen or another available local Chat Completions server for one pass covering both temporary files. Record the server, model, outcome for each file, and whether bytes changed only after Apply. Put the result in the PR description if editable, or supply ready-to-paste text in the Report. If the server is unavailable, say so in the Report and include the mock results. Keep this live run out of Ticket checks and the Train.
- Extend the existing credit for @lost-illusion in the contributor entries and the unreleased notes. Record that the landing copy needs no change for this review. The release that ships Local API should update the EN, RU and UK pages to explain Configure Ting and what file contents it sends to the configured server. [Current Ting page copy](https://github.com/bobuk-io/bobuk-io.github.io/blob/main/src/data/apps/ting.ts)
- Run `swift build` and the full `swift test` on macOS and report both results.

## Files

- `Sources/Ting/Chatta/ChattaController.swift`
- `Sources/Ting/Chatta/ChattaView.swift`
- `Sources/Ting/Chatta/LocalConfigureWorkspace.swift`
- `Sources/Ting/Chatta/OpenAIChatClient.swift`
- `Sources/Ting/Chatta/OpenAIChatSession.swift`
- `Sources/Ting/Chatta/OpenAIChatView.swift`
- `Sources/Ting/Model/AppModel.swift`
- `Tests/TingServiceTests/ChattaServiceTests.swift`
- `Tests/TingServiceTests/LocalConfigureWorkspaceTests.swift`
- `Tests/TingServiceTests/OpenAIChattaTests.swift`
- `docs/CONFIGURING.md`
- `CONTRIBUTORS.md`
- `Sources/TingCore/Contributors.swift`
- `docs/releases/unreleased.md`