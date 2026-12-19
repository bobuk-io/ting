Use shared toasts and notify on late micro-app completion

Before editing or syncing, run cm ticket list --request 276. Start only after the r276 work Tickets have landed and the fresh Ting base contains its clickable running capsule for running_panel: toast. If the list is empty or any prerequisite has yet to land, report Needs: r276 (tingtoast) landed in main and stop before changing files. This start check preserves the prerequisite while CM cannot link r276 to a Ticket. Take the landed kit with Scripts/update_bobukkit.sh and read the vendored README.md, AGENTS.md and COOKBOOK.md. Trace direct and callback toast.show calls in AppModel.swift. Copy, Accessibility granted and Clipbawd exclusion are confirmations. Launch, paste, calendar, window-command, layout, configuration and micro-app failures and warnings get the long kind. Pass the kind explicitly from MicroAppFlowController. Keep `Not pasted. The result is on the clipboard.` as a long toast and preserve the clipboard result. Move the final ✓ for running_panel: toast to the shared controller. For ✓, Copied and No output, show a confirmation toast through 3 s of execution. Above 3 s, deliver the micro-app name and short status through the system sender used by explicit notify. Exclude form and question response waits so the cutoff measures execution independently of the Running panel setting. Fall back to the same toast when notifications are off or permission is pending, without requesting it. Deliver one completion confirmation and none for cancellation. Preserve output and detailed error panels, cancellation, the clickable running capsule, explicit notify, and layout and catalog warning toasts. Cover timing, routing, fallback, cancellation and clipboard preservation in the focused flow suites, along with the existing panels, capsule and explicit notify. Use fake clocks and senders, temporary settings and an isolated test clipboard. Document completion behavior in the English README.

## Files

- `Vendor/BobukKit`
- `Sources/Ting/Model/AppModel.swift`
- `Sources/Ting/Micro/MicroAppFlowController.swift`
- `Sources/TingRuntime/MicroAppServices.swift`
- `Tests/TingServiceTests/MicroAppInteractionFlowTests.swift`
- `Tests/TingServiceTests/MicroAppFlowTests.swift`
- `README.md`