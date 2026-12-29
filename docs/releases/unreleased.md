# Unreleased

Notes for the next Ting release. The release Ticket moves them into `docs/releases/v<version>.md`.

## Fixed

- **Scratchpad: the caret on an empty line** is as tall as on a line with text.
- **Scratchpad: the page is locked while its file cannot be read.** Text typed then was not saved.
- **Scratchpad: a file that starts with a byte order mark** no longer counts as edited. The next edit in another program was moved to an "other version" file.
- **Scratchpad: a save that keeps failing** makes one "other version" file, not one for each try.
- **My Schedule: a repeating event opens in Calendar on its own date**, not on the first one (macOS 27 and newer).

Thanks to [@pavel-alay](https://github.com/pavel-alay) (#149, #150, #151) for these fixes.
