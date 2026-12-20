Approve Widga widget sources from Launcha

Implement Ting #123 in one Ticket. Read cm luau guide and the vendored BobukKit README.md, AGENTS.md and COOKBOOK.md before UI work. Use BobukPanel. Keep pure tree selection in the existing AppKit-free widget logic. Route Launcha's onToggleWidget through approval before the existing visibility action. Keep other callers of toggleWidget unchanged.

Add LaunchaWidgetApprovalTests using temporary configuration, micro-apps, widgets and approvals, with presentation and resident test doubles. Cover these criteria automatically:
- Activating a widget presents exactly one review panel for unapproved source.micro entries from its own content and recursively enabled descendants in WidgetLayout and WidgetCatalog. Include hidden descendants and descendants without Launcha entries. Deduplicate repeated sources and exclude disabled branches, unrelated widgets, system sources and approved versions.
- Each listed source exposes its file name and reviewable code. Use the same AppModel.approvalWarning(forMicroAppID:) and warning text as launch and Settings Review. Cover Widga enabled and a referencing block with Widga disabled in the shared warning tests.
- One confirmation revalidates the reviewed source set and content hashes including libraries, merges the complete batch through MicroAppApprovalFile.merge without losing unrelated grants, updates AppModel.microApprovals and refreshes ting-widgets through WidgaController. Settings and the resident recognize the same grants. Settings revocation requires review again.
- Successful approval shows the selected widget without a second activation, including when its own visibility was already on. Preserve global and ancestor visibility constraints and disabled branches.
- Cancel, dismissal, stale source membership, changed code or libraries during review, and failed persistence leave visibility and grants unchanged. Report stale or failed approval. Edits after approval require fresh review.
- An empty review list preserves normal Launcha toggling. Selecta and micro-app visibility actions never present this panel.
- Run focused tests during development. CM build and full tests pass without warnings. Keep tests away from real user data and global hotkeys. Report that the landing copy needs no change because its Widga warning remains accurate.

## Files

- `Sources/Ting/Model/AppModel.swift`
- `Sources/Ting/Launcha/WidgetApprovalPanel.swift`
- `Sources/Ting/Micro/MicroAppFlowView.swift`
- `Sources/TingWidga/WidgetLayout.swift`
- `Tests/TingServiceTests/LaunchaWidgetApprovalTests.swift`
- `Tests/TingServiceTests/WidgaApprovalWarningTests.swift`
- `Tests/TingWidgetsTests/WidgetApprovalTests.swift`