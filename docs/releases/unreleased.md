# Unreleased

Notes for the next Ting release. The release Ticket moves them into `docs/releases/v<version>.md`.

## New

- **Scratchpad: lists from the keyboard.** In a list with dashes or numbers, `↩` starts the next item, `⇥` and `⇧⇥` move items in and out, and `↩` or `⌫` on an empty item ends the list. Numbers you typed stay as they are.
- **Scratchpad: Indent wrapped lines in lists**, off by default, starts wrapped lines below the text of their item. It is in **Settings › Scratchpad**.

## Changed

- **Scratchpad: quotes and dashes stay as typed**, so commands and code are not changed.

## Fixed

- **Micro-apps: rows of a `choose` list stay in place when you move through them.** The checkmark of the selected row took room from its text, so a subtitle that just fit on one line, such as a long URL, wrapped and pushed the rows below down. The checkmark now always has its place on the line of the title, and the subtitle has the whole width of the row.

Thanks to [@pavel-alay](https://github.com/pavel-alay) (#155) for this fix.
