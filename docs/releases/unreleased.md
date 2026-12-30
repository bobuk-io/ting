# Unreleased

Notes for the next Ting release. The release Ticket moves them into `docs/releases/v<version>.md`.

## New

- **Micro-apps can translate text with Lingva.** A `call: lingva:translate` step translates into one language, or into all of Lingva's at once, and `call: lingva:languages` lists them. Both use the languages, engine and key of **Settings › Lingva**, which must be on. The approval names the engine that gets the text, and Ting asks again when you choose another one. Widgets and `ting-micro run` refuse these calls.
- **Micro-apps: a `json` step can make the options of `choose`.** `entries: true` turns an object into a list, and `map` picks what each item of a list becomes.

Thanks to [@quetz](https://github.com/quetz) (#152) for these additions.
