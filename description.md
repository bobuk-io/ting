feat(lingva): translator panel

Adds Lingva, a translator panel next to launcha, Clipbawd, Chatta and Emojja. Type, and after a short pause each of your other languages gets a row with the translation.

Off by default: nothing changes until **Settings › Lingva › Use Lingva** turns it on.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/pavel-alay/ting/pr-images/lingva/lingva-panel-dark.png">
  <img src="https://raw.githubusercontent.com/pavel-alay/ting/pr-images/lingva/lingva-panel-light.png" width="900" alt="Lingva: 'recieve' corrected to 'receive', its Polish and Russian rows with synonyms, and the Polish dictionary entry">
</picture>

## What it does

On each pause in typing, before anything leaves the Mac:

1. **Wrong keyboard layout.** `ghbdtn` becomes `привет`: words the spell checker doesn't know are typed again on the other enabled layouts, same keys, and the first known word wins.
2. **Source language.** The script of the letters (Cyrillic, Greek, Han…), then letters only one of your languages uses (Polish `ł`, German `ß`, Ukrainian `ї`), then `NLLanguageRecognizer` among them. When unsure, the first language.
3. **Spelling.** The macOS spell checker corrects the text; the panel shows what changed. When the guessed language has no fix, another of your languages with the same script can supply it (`preciesldy` reads as Polish, English knows `precisely`).
4. **The engine translates** into the other languages. When it detects another of your languages as the source, the rows follow it.
5. **Dictionaries and synonyms.** A single word gets its entry from the macOS dictionary chosen for its language, in the details pane. With English among the languages, up to six synonyms from the English thesaurus, translated for the other rows.

Opens from launcha (`lingva` / `translate`), a selecta binding `{"open": "lingva"}` or an optional hotkey (no default).

| Key | Action |
|---|---|
| `↑` `↓` | Select a row |
| `↩` / `⌘↩` | Paste the row into the app in front / copy it (as in Emojja and Clipbawd) |
| `⇥` | Put the layout fix or the correction into the field |
| `⌥↩` | Translate what you typed, without the layout fix or the correction |
| `⌘L` | Add the entry to the Anki CSV, or remove it (only with Learn on) |
| `⌘O` | Look the word up in Dictionary.app |
| `⌘D`, `⌘↑` `⌘↓` | Show or hide the details pane, scroll it |
| `⌘K` | Actions menu, as in the other panels |
| `Esc` | Close |

## Engine: DeepL by default

| | DeepL (default) | Apple | Google |
|---|---|---|---|
| macOS | 14+ | 26+ only | 14+ |
| Key | Free plan (500k characters a month) after signing up at deepl.com; a card may be asked for verification | None | Cloud Translation API key, billing account required |
| Network | Text goes to DeepL | On the Mac, once each language is downloaded in System Settings › General › Language & Region › Translation Languages | Text goes to Google |

DeepL is the default because it works on every macOS Ting supports (14+); Apple needs no key and keeps the text on the Mac, but needs macOS 26. Keys live in the Keychain (`io.bobuk.ting.lingva`), never in `config.json`.

## Settings › Lingva

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/pavel-alay/ting/pr-images/lingva/lingva-settings-page-dark.png">
  <img src="https://raw.githubusercontent.com/pavel-alay/ting/pr-images/lingva/lingva-settings-page-light.png" width="600" alt="Settings › Lingva">
</picture>

- **Lingva:** *Use Lingva*. Off: launcha doesn't list it, its hotkey and bindings do nothing; the other sections hide.
- **Engine:** the hotkey; *Translate with* DeepL, Google or Apple (Apple is greyed out below macOS 26); the API key, saved to the Keychain, with its status.
- **Languages:** follow Preferred Languages in System Settings (as they change), or your own list: add, reorder, remove. One row each; the first is the default source when unsure.
- **Panel:** forget the text after N minutes closed; show the details pane; use the macOS proxy settings (on by default, PAC included; off connects directly, like curl).
- **Pause after typing:** how long to wait before translating, for short and long text, and where long starts.
- **Dictionaries:** the macOS dictionary for each language's one-word entry; synonyms on or off.
- **Learn:** opt-in. Save words to an Anki CSV with `⌘L`; the card front is what you typed (or English); the file (default `lingva-anki.csv` next to `config.json`), Change… and Reveal in Finder. Anki imports it with File › Import.

Every setting is also in `config.json` under `lingva` (documented in `docs/CONFIGURING.md`).

## Notes

- Pure logic (language guess, layout fix, corrections, DeepL and Google requests and error parsing, Anki CSV, settings decoding) is in `TingCore` with tests; `Sources/Ting/Lingva` holds the panel, the engines and the Keychain store.
- `Translation.framework` is weak-linked, so Ting still launches on macOS 14.
- A Keychain read can show the password prompt; the key is read before the panel shows, so the prompt doesn't close it.
- `swift test`: all pass.