# How to try Ting

Ting is a menu-bar launcher for macOS 14 or later: a leader key opens a menu, then a key opens an app, a link or a micro-app.

## 1. Start it with made-up data, stop it, clean up

Make a temporary profile. Everything Ting keeps stays beside this file, as `<config>.<name>`:

```sh
D=$(mktemp -d "$TMPDIR/ting-try.XXXXXX"); export TING_CONFIG="$D/ting.json"
echo '{}' > "$TING_CONFIG"; mkdir "$TING_CONFIG.micro"
printf 'format: ting.microapp/2\ndescription: Say hi.\ninput: none\ncommand: echo hi\noutput:\n  to: [panel]\n' > "$TING_CONFIG.micro/say-hi.yaml"
```

- Build (`ran`): `swift build --force-resolved-versions`
- The console tool, no window, no hotkey (`ran`): `.build/debug/ting-micro check "$TING_CONFIG.micro/say-hi.yaml"` prints `ok`;
  `.build/debug/ting-micro run "$TING_CONFIG.micro/say-hi.yaml" </dev/null` prints `hi`. Without
  `</dev/null` it waits for input when a script or an agent starts it.
- The same for the config (`ran`): `.build/debug/ting-micro check-config` says `No leader key yet.` for `{}` and exits with 1
- Example widgets (`ran`): `.build/debug/ting-widgets check --folder docs/widgets/examples`
- The app itself (`not run`): `TING_CONFIG="$TING_CONFIG" Scripts/run.sh` builds `build/Ting.app`, ad hoc signed, and starts it.
  Quit it from its menu-bar icon.
- Clean up: `rm -rf "$D"`, and `rm -rf build` after `Scripts/run.sh`

## 2. What a person can see and do

- Press the leader (chosen in the Welcome window): selecta, the menu of bindings. Double-tap it: launcha, the search.
- In launcha, type `2*(3+4)`, `5 yd to m` or `500 usd in uah` or `0.05 btc in uah`: the value comes first, each source of the rates is below
  it with its time, and Return copies the number. `1 xmr to usd` shows a row that Return does not copy.
- Menu-bar icon: Settings, pause, tools, and the panels (Clipbawd, My Schedule, Chatta, Lingva, Emojja, Scratchpad).
- Pictures without starting the app (`ran`): tests draw panels off screen with demo data and save PNG files in the folder of a
  variable. My Schedule:
  `TING_SCHEDWEEK_DIR="$D/shots" swift test --no-parallel --filter SchedulePresentationTests/testHiddenTitlesKeepTheirLines`.
  launcha: `BOBUKKIT_PREVIEW_DIR="$D/shots" swift test --no-parallel --filter LaunchaReturnLayoutTests`.
  Settings (`ran`): `TING_SETTINGS_PREVIEW_DIR="$D/shots" swift test --no-parallel --filter SettingsLayoutTests/testSettingsPagesRenderWithoutShowingWindows`.

## 3. What to expect, and the limits

- The app registers real global hotkeys and its menu takes the keyboard. Agents do not start it while a person works at the Mac.
- `TING_CONFIG` moves files only. The clipboard, calendars, other apps' windows and the login Keychain are the real ones.
- Window commands, the selected text, and keys and paste steps need Accessibility; My Schedule needs Calendars. An ad hoc build has
  neither until a person allows it, and macOS may forget that after a rebuild.
- From macOS 27.3 a person can allow only chosen apps (Choose Apps). Settings then says Accessibility is Limited, and its button
  opens the steps. Older macOS never shows this state; `AccessibilityWindowTests` checks it with a fake permission.
- The first currency query in the app downloads the rates from `api.frankfurter.dev` and keeps them in `<config>.currency-rates.json`; the
  first query with a coin does the same with `api.coinlore.net` and `<config>.coin-rates.json`, at most once in 5 minutes. Tests use
  a fake transport.
- lowkey sites need lowkey installed. Chatta and DeepL need accounts. Updates are off in a development build.
- `TingPickerStyle` colours follow `ThemeStore.ting.appearance`, not only `NSApp.appearance`: a light picture needs both.
