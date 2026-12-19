Use BobukKit for Ting’s running capsule

- First run `git merge --no-ff gh/pr-119` in the working branch to retain the PR history and create a merge commit under the Project rule. Verify both required commits are ancestors of `HEAD`. Keep the PR’s YAML handling, flow transitions, documentation, and tests. Add `clickable micro-app running toast (#119)` to Pavel Alay’s existing `CONTRIBUTORS.md` entry and `clickable micro-app running toast` to his plain-English About Ting description. [PR #119](https://github.com/bobuk-io/ting/pull/119)
- Read `Vendor/BobukKit/README.md`, `Vendor/BobukKit/AGENTS.md`, and `Vendor/BobukKit/COOKBOOK.md`. Use `Scripts/update_bobukkit.sh` to take the landed kit. Run `Scripts/update_bobukkit.sh --check` against the same revision and record it in the Run report.
- Connect `MicroAppFlowController.onStatus` and `openStatus()` to the shared `ToastController`. Remove `MicroAppStatusPanel.swift` and keep `MicroAppStatus` with the flow that emits it. Keep `running_panel: panel` as the default. With `toast`, show the name and spinner without opening Running. A click opens Running with live output and Esc cancellation. Questions, errors, and results keep their PR transitions. Success with no output replaces the spinner in place with a click-through ✓ for three seconds.
- Route the ordinary toast calls in `AppModel.swift`, including `microFlow.onToast`, through one guarded path. Add `MicroAppToastIntegrationTests` that drive the production path with a test presenter. Verify that the capsule replaces a visible ordinary toast, notifications are dropped while the spinner or ✓ is visible, the next notification appears after the capsule hides, and an ordinary result toast appears when the flow clears the capsule before emitting the result. Verify that toast mode uses the non-key HUD and opens Running only when requested. Extend the flow tests for live output, Esc, questions, errors, and results. Use temporary configuration and keep the tests off screen.
- Record the landing decision in the Run report. The Ting page describes shipped releases, so the announcement and release-note credit belong to the release that ships PR #119.
- «you check» [open: app /Applications/Ting.app] [check: person, a finger must touch the Mac’s physical Touch ID sensor] When the installed build contains the change, run a demo micro-app with `running_panel: toast` and `sudo /usr/bin/true` using a temporary `TING_CONFIG`. While the capsule is visible, authenticate by touching the sensor without clicking the system prompt first.

## Files

- `Sources/Ting/Micro/MicroAppFlowController.swift`
- `Sources/Ting/Micro/MicroAppStatusPanel.swift`
- `Sources/Ting/Model/AppModel.swift`
- `Sources/TingCore/MicroApp.swift`
- `Sources/TingCore/MicroAppLibrary.swift`
- `Sources/TingCore/Contributors.swift`
- `CONTRIBUTORS.md`
- `docs/micro-apps/FORMAT.md`
- `Tests/TingCoreTests/MicroAppTests.swift`
- `Tests/TingServiceTests/MicroAppInteractionFlowTests.swift`
- `Tests/TingServiceTests/MicroAppToastIntegrationTests.swift`
- `Vendor/BobukKit`

## Plan check notes

A check of the plan found these problems before it was applied. Fix each one in your work: add the test a check filter points to, fix a check line, close the gap it names. In your Report add `## Plan check notes`: one line per note, what you did with it.

- Ticket 1's test filter check passes even if the new integration test suite is omitted.
- Ticket 1 (Use BobukKit for Ting’s running capsule): `swift test --filter 'MicroAppModelTests|MicroAppInteractionFlowTests|MicroAppToastIntegrationTests|ContributorsTests|AboutCreditsTests'` ORs the new `MicroAppToastIntegrationTests` suite with four pre-existing suites, so the check exits 0 even if `Tests/TingServiceTests/MicroAppToastIntegrationTests.swift` is never created; split `MicroAppToastIntegrationTests` into its own check that also verifies the file/suite exists (e.g. `test -s Tests/TingServiceTests/MicroAppToastIntegrationTests.swift && swift test --list-tests | grep -q MicroAppToastIntegrationTests && swift test --filter MicroAppToastIntegrationTests`).
- Ticket 1 (Use BobukKit for Ting’s running capsule): the «you check» line «When the installed build contains the change, run a demo micro-app with `running_panel: toast` and `sudo /usr/bin/true` using a temporary `TING_CONFIG`. While the capsule is visible, authenticate by touching the sensor without clicking the system prompt first.» is left to the person, but a command, its output or reading a text decides it: mark it `[check: agent]`, or `[check: agent_account]` when it needs a real account read-only.