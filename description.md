Add Reminder: минимальная версия Ting 0.7.29 в каталоге

docs/micro-apps/gallery/catalog.json:73 gives the add-reminder listing minimumTingVersion "0.7.28". But docs/micro-apps/gallery/add-reminder.yaml:5 has the top-level `icon` key, which Ting 0.7.28 rejects as an unknown key. The key came in 0.7.29 (commit 9f00429, first tag v0.7.29). Fix: set the add-reminder minimumTingVersion to "0.7.29", the same as toggle-macos-theme. Leave sha256 as it is: it hashes the yaml, not the catalog. Add a test to Tests/TingServiceTests/MicroAppGalleryTests.swift: for every listing whose gallery yaml has a top-level `icon:` key, minimumTingVersion must be at least 0.7.29. That test must fail on the old 0.7.28 value. Narrow check: swift test --filter MicroAppGalleryTests.

A Finding of the review after main of r249#01.

Severity: low
Place: docs/micro-apps/gallery/catalog.json:73

The add-reminder catalog entry declares minimumTingVersion "0.7.28", but docs/micro-apps/gallery/add-reminder.yaml:5 uses the top-level `icon` key, which was added in Ting 0.7.29 (commit 9f00429) and is rejected as an unknown key by Ting 0.7.28. Should be "0.7.29" to match toggle-macos-theme and docs/micro-apps/gallery/README.md; low impact because the in-app gallery fetches from the running release tag (0.7.36+) and this came from PR #111 outside r249#01's merge-only scope.