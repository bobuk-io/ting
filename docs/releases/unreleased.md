# Unreleased

Notes for the next Ting release. The release Ticket moves them into `docs/releases/v<version>.md`.

## Fixed

- **Paste and keys work again with Choose Apps.** From macOS 27.3 you can let Ting control only chosen apps, in **System Settings › Privacy & Security › System & App Protection Override**. macOS then dropped the keys Ting pressed, without an error: `↩` in Lingva, Emojja and Clipbawd, the `paste` and `keys` steps of micro-apps and the `⌘C` that reads a selection did nothing. Now Ting sends them directly to the app you started from. That app must be on the list: keys for an app you did not choose still do not arrive, and macOS does not tell Ting about it (#160).

Thanks to [@bakurin](https://github.com/bakurin) (#161) for finding the cause and for this fix.
