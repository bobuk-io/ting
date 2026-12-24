Fix clipping in long Selecta menus

## Summary
- Scroll only the rows when Selecta exceeds the available panel height; keep the header and shortcut footer visible.
- Reveal the selected row on arrow navigation and section jumps while preserving compact sizing for short menus.
- Cover constrained layouts with calendar rows at either end in offscreen regression tests.

## Verification
- `swift test --filter LeaderMenuLayoutTests` — 2 passed. Build reported a duplicate rpath linker warning.
- Live macOS smoke test passed, confirmed by the author using a temporary 82-binding menu and a compact submenu.