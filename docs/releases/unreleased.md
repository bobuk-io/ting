# Unreleased

Notes for the next Ting release. The release Ticket moves them into `docs/releases/v<version>.md`.

## New

- **Scratchpad: lists from the keyboard.** In a list with dashes or numbers, `↩` starts the next item, `⇥` and `⇧⇥` move items in and out, and `↩` or `⌫` on an empty item clears it. On other text `↩` keeps the indent. `⌥⇥` still types a tab and `⌥↩` a plain new line. Numbers you typed stay; only a single item you move, whose number just counted on, takes the number of its new place. See [Scratchpad](../CONFIGURING.md#scratchpad).
- **Scratchpad: Indent wrapped lines in lists**, off by default, starts wrapped lines below the text of their item. It is in **Settings › Scratchpad**.
- **Widga: audio devices and volume.** The new built-in source `system: audio` shows the names of the default output and input devices, the output volume and whether the output is muted. Changes appear at once. It needs no micro-app and no microphone permission: Ting reads names and settings only and never records sound. Some outputs, such as many HDMI displays, have no volume control; a block can hide the percentage for them. See [Audio devices](../widgets/WIDGETS.md#audio-devices).

Thanks to [@quetz](https://github.com/quetz) (#157) for the audio source of Widga.

- **Micro-apps in JavaScript.** A micro-app can now be one `.js` file next to the YAML files, for loops, conditions and error handling. It can ask, offer a list, show a result, read and write the clipboard, notify and translate with Lingva, and only with the permissions its file lists. Ting shows the whole file before the first run and asks again after any change of the file or, for a script that translates, of the translation engine. Each run gets a separate helper process with the bundled QuickJS-NG engine, 5 seconds of processor time, a 64 MiB JavaScript heap, a 1 MiB stack and an independent time limit; `Esc` stops even an endless loop. The helper is not a sandbox, so approve only scripts you trust. When a YAML file has the same id, the YAML file wins. See [JavaScript micro-apps](../micro-apps/JAVASCRIPT.md).

Thanks to [@quetz](https://github.com/quetz) (#158) for JavaScript micro-apps.

## Changed

- **Scratchpad: quotes and dashes stay as typed**, so commands and code are not changed.

Thanks to [@pavel-alay](https://github.com/pavel-alay) (#156) for these Scratchpad changes.

## Fixed

- **Micro-apps: rows of a `choose` list stay in place when you move through them.** The checkmark of the selected row took room from its text, so a subtitle that just fit on one line, such as a long URL, wrapped and pushed the rows below down. The checkmark now always has its place on the line of the title, and the subtitle has the whole width of the row.

Thanks to [@pavel-alay](https://github.com/pavel-alay) (#155) for this fix.
