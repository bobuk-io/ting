# Ting Micro-app Gallery

Type `App Gallery` in launcha: `↩` installs the selected micro-app, or runs one you already
have, and `⌘↩` opens its YAML on GitHub. Ting 0.9.0 or later.

Or open **Settings → Micro-apps → Browse Gallery** to browse or search these starter
apps. Choose **Review YAML** to see the verified source before clicking **Install**.
Then record an optional hotkey or find the app in launcha. Ting does not run it or
grant approval on install. On first run of new code, review the file before
approving it.

Search also finds authors: `disconnecter` finds the listings by `@Disconnecter`. A
listing with an author shows `by @Disconnecter`. This is attribution only, not proof
of identity, a review or an approval.

The in-app catalog and YAML come from the release tag of the running Ting version,
not `main`. Gallery changes reach the app with the next Ting release.

| Micro-app | What it does |
| --- | --- |
| [Format JSON](format-json.yaml) | Format clipboard JSON and sort object keys. |
| [Count Words](count-text.yaml) | Count words, characters, and newlines in clipboard text. |
| [Sort Selected Lines](sort-selection.yaml) | Sort text in place in the front app. |
| [Swap Keyboard Layouts](swap-layout.yaml) | [Fix selected text typed in the wrong layout](#swap-keyboard-layouts): `k.,jdm` ↔ `любовь`, `ghbdsn` ↔ `привіт`. |
| [Copy Page Link](copy-page-link.yaml) | Copy the front browser tab as a Markdown link. |
| [Finder Checksum](finder-checksum.yaml) | Show SHA-256 checksums for files selected in Finder. |
| [Change Case](change-case.yaml) | Convert clipboard text to upper, lower, or title case. |
| [About the Active App](app-info.yaml) | Show the active app and its front window details. |
| [Add Reminder](add-reminder.yaml) | Review and add an undated reminder to Apple Reminders’ default list. |
| [Toggle macOS Theme](toggle-macos-theme.yaml) | Switch macOS between light and dark appearance. |
| [Toggle Microphone](toggle-microphone.yaml) | Mute or unmute the default macOS input. |
| [Microphone Status](microphone-status.yaml) | Check the default input’s mute state. [Optional menu bar indicator](#microphone-menu-bar-indicator). |
| [Calendar capture](calendar-capture.yaml) | Review a one-off event and open it in Apple Calendar to import. |
| [Quit Apps](quit-apps.yaml) | Mark running apps by name, memory or opening time, and quit them together. |
| [Kill Process](kill-process.yaml) | Pick a running process by memory, CPU, name or start time, and stop it. |
| [Uninstall Application](uninstall-app.yaml) | [Uninstall an app with Homebrew](#uninstall-application) if Homebrew installed it, or move it to the Trash with its settings, caches and other files. |

See [`catalog.json`](catalog.json) for what each tool reads or writes, any network
use, and what permissions or tools it needs. Curated by Ting means reviewed for
listing, not automatically approved to run. Local files are never overwritten.

## Microphone tools

Search for `microphone` in **App Gallery**. Install either tool or both, then
review and run them from launcha. Both use Core Audio and require Xcode or
Command Line Tools. Neither records audio, changes gain or controls a meeting
app’s own mute button. Inspired by [MicStatusAI](https://github.com/Disconnecter/MicStatusAI).

Ting 0.16.1 and older do not list them: they come with the next release, whose tag
has these files.

Both need an input with a writable main mute switch. Many devices have none, or only
per-channel controls. The automatic checks use a simulated microphone; no physical
device is confirmed yet. Try your built-in, USB or Bluetooth input outside a call first.

- **Toggle Microphone** changes the default input’s mute switch once and waits a
  moment to verify the result. Without a usable switch it changes nothing and shows
  an error. If it reports that the change was rejected or not verified, check the
  microphone yourself. Unmuting can make you audible to apps already using that
  input. Assign a hotkey in **Settings → Micro-apps** if you want to toggle during
  a call.
- **Microphone Status** reads the current state once and exits. 🟢 means unmuted,
  🔴 muted. Unmuted does not mean recording. `?` means no input, no usable main
  mute switch, or an input that changed during the check.

### Microphone menu bar indicator

Gallery installs micro-apps, not widget layouts. For a persistent indicator,
install **Microphone Status** and add the following `mic-state.yaml` to your
[Widga folder](../../widgets/README.md#try-it). Use only the read-only status
app here: a scheduled toggle would repeatedly mute and unmute your input.

```yaml
format: ting.widga.block/1
id: mic-state
description: Default microphone mute state
source:
  micro: microphone-status
  interval: 1s
  decode: text
view:
  text: "{value}"
```

Merge the `microphone` entry into the `widgets:` list in `layout.yaml`.
Use this whole file only for a new layout:

```yaml
format: ting.widga.layer/1
widgets:
  - id: microphone
    relativeTo: visibleFrame:top
    anchor: top
    desktop: false
    content: [mic-state]
    menuBar:
      block: mic-state
      icon: mic
      text: "{value}"
      tooltip: "Default microphone: {value}"
```

Enable **Use Widga** in **Settings → Widga**. If the item shows a lock, click
it and choose **Review Approval…**. Widga runs the cached status program one
second after each reading. The indicator can lag behind a device or mute change.
Disable the widget to stop checks; hiding the icon alone keeps them running.
Clicking the icon opens Widga’s menu, not the toggle.

## Swap Keyboard Layouts

Select text in an editor and run the micro-app. It uses the unmodified and Shift keys
of two enabled macOS layouts, including the actual key for `ё` on Russian layouts.
It replaces the selection without switching your input source. The first run needs
Xcode or Command Line Tools to compile the [Swift step](../FORMAT.md#swift-experimental).

With exactly two enabled keyboard layouts, no setup is needed. With more, the first
run lists their IDs instead of guessing. Uncomment the `env` block at the end of the
installed YAML and set both IDs, for example:

```yaml
    env:
      SWAP_LAYOUT_A: com.apple.keylayout.ABC
      SWAP_LAYOUT_B: com.apple.keylayout.Russian
```

Letters unique to each layout set the direction. If none are present, the text stays
unchanged. Mixed selections swap only unambiguous letter pairs (`ghbdtn, руддщ!` →
`привет, hello!`). With letters of one layout only, every key is swapped: on
**Russian – PC**, `ghbdtn? vbh/` ↔ `привет, мир.`. So real English commas and periods
become `б` and `ю`. Running twice may not restore punctuation that only the other
layout has: `hello №` → `руддщ №` → `hello #`.

The result depends on the exact layout: `ghbdsn` gives `привіт` on **Ukrainian**
(`com.apple.keylayout.Ukrainian-PC`), but not on **Ukrainian – Legacy**.

## Uninstall Application

After you pick an app, and before anything quits or moves, the micro-app looks in
`/opt/homebrew/Caskroom` and `/usr/local/Caskroom` for a link to that very app.

- **One cask has it:** the panel shows the app, the cask and the command
  `brew uninstall --cask <token>`. **Cancel** is selected, so `↩` alone changes nothing.
  Choose **Uninstall with Homebrew** to run the `brew` of the same prefix once. Homebrew
  deletes the app instead of moving it to the Trash, and settings that the cask does not
  remove stay. If the link changed, `brew` is missing, fails or takes longer than 200
  seconds, the run ends with an error and never falls back to moving files.
- **Otherwise:** you mark the files to move to the Trash, as before. This covers another
  copy with the same name, a broken link and an app that several casks link to.

Homebrew cannot ask for a password here. If a cask needs one, run the shown command in
Terminal.

## Propose a listing

1. Open a pull request against `bobuk-io/ting`. Add a standalone `<id>.yaml` here,
   with a stable kebab-case ID. No library dependencies in this first version.
2. Add the listing to `catalog.json` and link it above. Explain what it does, what
   it reads or changes, what it sends and where, and which tools and permissions
   it needs. Set the minimum Ting version that supports the YAML, not the version
   that introduced the gallery. When the YAML has an `icon`, copy it to `icon` here. See the [format guide](../FORMAT.md).
   The same goes for `author` (see [Name the author](#name-the-author)).
3. Run `ting-micro check docs/micro-apps/gallery/<id>.yaml`. Set `sha256` from
   `shasum -a 256 docs/micro-apps/gallery/<id>.yaml`, and update it when bytes change.
   Run `swift test --filter MicroAppGallery` to check the published catalog.
4. Review the whole YAML, including scripts, data access, and external commands,
   against the listing before merging. The listing appears on GitHub after merge
   and in Ting once included in a release. Ting never updates an already installed
   file automatically.

### Name the author

`author` is optional: a display name or a handle, in the YAML and in `catalog.json`.
Quote a handle in YAML:

```yaml
author: "@Disconnecter"
```

```json
"author": "@Disconnecter",
"minimumTingVersion": "0.11.0",
```

- Both values must be exactly equal, or both absent. The gallery shows and searches
  the catalog value without downloading the YAML; `swift test --filter MicroAppGallery`
  compares them.
- `author` needs Ting 0.11.0 or later, so `minimumTingVersion` must not be lower.
  Older versions refuse the YAML because of the unknown key.
- A library has no `author`, and `inherit` never supplies one: write it in the
  micro-app itself.
- It is attribution only. Ting does not check it, and it changes nothing in the
  review of a listing or in the approval on the first run.

## Preview a local catalog

From the repo root, launch a debug build with a temporary configuration:

```sh
TING_CONFIG="$(mktemp -d)/config.json" \
TING_GALLERY_PREVIEW="$PWD/docs/micro-apps/gallery" Scripts/run.sh
```

Release builds ignore `TING_GALLERY_PREVIEW`.
