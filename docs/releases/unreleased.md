# Unreleased

Notes for the next Ting release. The release Ticket moves them into `docs/releases/v<version>.md`.

## Fixed

- **Micro-apps: rows of a `choose` list stay in place when you move through them.** The checkmark of the selected row took room from its text, so a subtitle that just fit on one line, such as a long URL, wrapped and pushed the rows below down. The checkmark now always has its place on the line of the title, and the subtitle has the whole width of the row.

Thanks to [@pavel-alay](https://github.com/pavel-alay) (#155) for this fix.
