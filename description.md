Finish Ting PR #117 and preserve the author's commits

- `kitsession#02` is Done in CM, but [BobukKit PR #5](https://github.com/bobuk-io/BobukKit/pull/5) is still open. Hold the work until GitHub confirms the PR merged into BobukKit `main` and its head is in that branch's history. Then run `git merge gh/pr-117` as the first change to the Ting work branch. Record the PR head and confirm it is an ancestor of HEAD. Credit @Dimentium in `CONTRIBUTORS.md` and the linked About Ting credits.
- Record the accepted BobukKit merge SHA from `main` and pass it to `Scripts/update_bobukkit.sh`. The generated snapshot matches that SHA and replaces the `eaa235e` candidate. `WidgetResidentTests` proves both the streaming and finite child process are gone before the replacement resident starts. Keep the first-enable folder creation and Launcha search and toggle regressions green.
- Read the three BobukKit guides before editing the UI. Use a single warning decision for the shared `ApprovalBody` in the launch flow and in Settings → Micro-apps → Review…. Show the existing Widga sentence when Widga is enabled or a configured widget block names this exact micro-app ID as its source. Read block definitions even with Widga disabled and Settings closed. Otherwise show the previous wording. Add tests for both entry points and all four switch and reference combinations, plus an unrelated ID and a built-in source with Widga off.
- In the Worker run, build the local release package with `Scripts/package_app.sh release`, a temporary `APP_OUTPUT_DIR`, and the release Developer ID. Verify that `Ting.app/Contents/MacOS/ting-widgets` is executable, that strict code-signature verification passes for both the app and helper, and that both have the same Developer ID signing certificate. Run `swift Scripts/check_bundle.swift` and `swift Scripts/release/check_privacy.swift` against the package. In a separate macOS session, run the signed app against temporary `TING_CONFIG` profiles using `docs/widgets/examples/minimal`. Automatically check that the exact bundled helper runs as Ting's child with argument `resident` when Widga is on and is absent after startup completes when Widga is off. Scope process checks and cleanup to the test app and the PIDs it starts. Record the source SHA and command results in the Report. Leave publishing, installation, landing copy and release notes to the eventual release.
- Open or reuse two distinct Ting issues, one for approval from Launcha and one for live widget data inside Selecta and Launcha. Link both in a single comment on [Ting PR #117](https://github.com/bobuk-io/ting/pull/117). Verify the issue numbers and comment via GitHub and record the URLs in the Report.
- Before queueing, raise the landing blocker with the Foreman. CM's current Spruce path squashes both ordinary and direct landings. Require a CM-approved landing path that retains the PR head as an ancestor of `main`, and hold the Ticket at landing until that path is available. After landing, verify ancestry on Ting `main` again and record the result.

## Files

- `Sources/Ting/Micro/MicroAppFlowView.swift`
- `Sources/Ting/Settings/MicroAppAccess.swift`
- `Sources/Ting/Services/WidgaStore.swift`
- `Tests/TingServiceTests/WidgaApprovalWarningTests.swift`
- `CONTRIBUTORS.md`
- `Sources/TingCore/Contributors.swift`
- `Vendor/BobukKit`