# Ting

**A keyboard launcher for macOS.** Hold a leader key, then press a key or a short sequence to open an app, a link or a small tool. Search with **launcha** when you do not remember a shortcut.

![Ting selecta: a keyboard-first menu of apps, links and groups](docs/images/selecta.webp)

[![Latest release](https://img.shields.io/github/v/release/bobuk-io/ting)](https://github.com/bobuk-io/ting/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-222)
[![License: 0BSD](https://img.shields.io/badge/license-0BSD-blue)](LICENSE)

Ting lives in the menu bar. Choose any non-modifier key as your leader; there is no default. For example, press `Home`, then `Space` to open an app, or type a short sequence to follow a group of shortcuts. No search field, Dock or mouse required.

```text
Home  space      →  WezTerm
Home  t  r       →  raycast://extensions/raycast/ai/to-russian
Home  w  d  s    →  https://developer.apple.com/documentation/swiftui
```

Ting is Jamaican patois and London slang for “thing”. Its interface borrows a little from grime and sound-system culture: amber keycaps on graphite, `esc pull up`, `⌫ rewind`.

## Screenshots

| Selecta | Launcha | Bindings |
|:--:|:--:|:--:|
| ![Selecta menu](docs/images/selecta.webp) | ![Launcha app search](docs/images/launcha.webp) | ![Shortcut bindings](docs/images/bindings.webp) |

## Install

Ting requires **macOS 14 or later** and runs natively on Apple Silicon and Intel.

### Homebrew

```sh
brew install --cask bobuk-io/tap/ting
open /Applications/Ting.app
```

If Homebrew asks you to trust the cask, run `brew trust --cask bobuk-io/tap/ting`, then repeat the install command.

### Download

Download the universal ZIP from [GitHub Releases](https://github.com/bobuk-io/ting/releases/latest), unzip it, move `Ting.app` to `/Applications`, and open it. Official releases are signed with Developer ID, notarized by Apple and include a stapled ticket.

On first launch, choose a non-modifier key to use as your leader. If you switch keyboards, record another key in **Settings › Keys & Launch › Second leader**. Either key opens the same selecta bindings. When double tap is enabled, either key also opens launcha with two taps.

## Use

- **Selecta:** press the leader, then a key or short sequence. Groups can be nested. Open apps, URLs, app links such as `raycast://`, run window commands, or start [micro-apps](docs/micro-apps/FORMAT.md).
- **Launcha:** press the leader twice at the top level, set its optional global hotkey in Settings, or choose **Open launcha** from Ting's menu. Type part of an app or micro-app name and press `Return`. The selected result shows what `Return` will do before you press it: `↩ Open` for an app, a file or a link, `↩ Run` for a shortcut or a micro-app, `↩ Switch to` for an open window, `↩ Copy` for a calculation, `↩ Toggle` for a widget, `↩ Show error` for a micro-app file that does not work. The footer, the `⌘K` list and VoiceOver name the same action. With **Shortcuts** on in Settings › Keys & Launch, launcha also finds shortcuts of the Shortcuts app by name (type `shortcut` to list them all) and runs them in the background, as `shortcuts run` does. Files from Spotlight appear below the apps; `⌘↓` jumps to the first file, and the selection stays on files while you keep typing.
- **Clipbawd:** search for **Clipbawd**, `clipboard` or `pasteboard` in launcha and press Return, set its optional hotkey in Settings › Clipbawd, bind it in selecta, or choose **Open Clipbawd** from Ting's menu. It lists your clipboard history, newest first, with a preview and details: the source app, the type, the size of an image, the length of a text, the size of files, and when it was copied. Copying the same thing again moves it up instead of adding it twice. `Return` pastes, `⇧Return` pastes as plain text (no fonts, colors or links), `⌘Return` copies, `⇧⌘⌫` removes. **Paste as plain text** in Settings › Clipbawd swaps `Return` and `⇧Return`. Turn **Use Clipbawd** off in Settings if you do not want it: Ting then never reads the clipboard.
- **My Schedule:** search for **My Schedule** in launcha, add it as a selecta binding, choose it from Ting's menu, or set its hotkey in **Settings › My Schedule**. The read-only EventKit panel shows your events in five views of one date, each with a key:
  - **Schedule** (`S`), the first view, is a list of days without an end: scroll or press `↑` and `↓` into the past and the future. It shows what you are in now, how long you are free, and the free time between events. **Day** (`D`) has an hour grid of one to five days (`+` and `−`), **Week** (`W`) seven day columns, both with all-day events above. They open with the hours from 9:00 to midnight, scroll to the rest of the day, and take other hours in **Settings › My Schedule**. A mark at the top or bottom edge of a day, such as `↑ 2` or `↓ 1`, counts its events that are wholly out of view there; a click scrolls to the nearest one. **Month** (`M`) shows events in the days, and **Year** (`Y`) all 12 months, without marks on days with events. Weeks start as in your macOS settings.
  - `←` and `→` move by a day (from event to event in Schedule, and in Day and Week once an event is selected), `⌘←` and `⌘→` by the view's period, `T` goes to today and `⌘R` refreshes. Changing the view keeps the date. The panel opens on today in the view you used last, also after a restart; with no more timed events today nothing is selected, and `↓` goes to the next event, `↑` to the last one. With [Keep search after closing](docs/CONFIGURING.md#keep-search-after-closing) on it also keeps the day and the event for that time.
  - **Details:** `Space` shows the place, your reply, the people invited and the notes beside the view; with a day selected instead of an event, the events of the day. In Month and Year `Return` goes to the events of the day. `Return` on an event joins recognized Google Meet, Zoom, Microsoft Teams, Webex, Jitsi, TrueConf, Whereby, Slack and other meeting links. Ting looks in the event URL, location and notes, retains only the detected link in memory, and opens it with macOS. `⌘O` or a double-click opens the selected event in Calendar; a double-click used to open the details, which is now only `Space`. **Settings › My Schedule › Double-click on an event** can make it join the meeting instead.
  - **Hide event titles:** press `H` in the panel, on any keyboard layout. Every event is then a grey "Busy" with its time: no title, place, calendar, reply, people, notes or meeting link, in details (`Space`) and also in tooltips, VoiceOver labels, messages and errors. Titles stay hidden, also after a restart, until you press `H` again; every view says so with a crossed-out eye beside its title, also when it has no events. `Return` still joins the selected event's meeting, and a message about it names neither the event nor the service (the test `returnJoinsTheSelectedEventWithTitlesHidden` checks this in all five views); `⌘O` does nothing, and neither does a double-click set to Calendar, since Calendar would show the event. It works only inside My Schedule: selecta has its own **Hide event titles in Selecta** setting, Calendar and meeting apps still show names, and Ting does not detect screen sharing.
  - **Your status:** an event you are invited to is **Accepted**, **Tentative**, **Not answered** or **Declined** when Calendar reports it for you. An event you declined is struck through and leaves your time free, and so does an all-day event.
  - Choose included calendars, free time, invited people and optional custom meeting server hosts in **Settings › My Schedule**. Ting asks for full Calendar access because macOS does not offer read-only EventKit access; it never creates, edits or deletes events. Drag the header to move the panel (a double-click on it brings the panel back to its own place), its edges and corners to resize it, and the line beside the right pane to make the pane wider or narrower (a double-click brings its own width back); Ting remembers all three. While the panel is open, a direct window hotkey (**Settings › Windows**) moves the panel instead of the window behind it, without Accessibility permission. **Restore** brings back the size and place from before the first window command, also after you close the panel or restart Ting; when you drag or resize the panel or double-click its header, the next window command starts from there.
- **Chatta:** open a chat window from Ting's menu, **launcha** (`chatta`), a **selecta** binding, or an optional hotkey in **Settings › Chatta**. Use **Chat** with a local ACP agent or an OpenAI-compatible API, or choose **Configure Ting** to let the agent edit bindings and create/check micro-apps in your Ting folder inside a Seatbelt sandbox. For direct API chat, set the base URL, model ID and optional Keychain API key in **Settings › Chatta**. When a base CLI (`codex`, `claude`, `pi`) is installed without its `-acp` adapter, Chatta offers one-click installation. Chat mode saves your conversations on this Mac: the sidebar (`⌃⌘S`) lists them, searches titles, questions and answers, and opens, renames or deletes a chat, and `⌘N` starts a new one without losing the last. **Chatta Without History** is a separate window, with its own launcha row, selecta binding and optional hotkey, for a chat that Ting never saves; see [Chatta Without History](docs/CONFIGURING.md#chatta-without-history). Chatta sends only the chat you continue, and asks before it sends an earlier conversation to another agent or API address; see [Chatta history](docs/CONFIGURING.md#chatta-history). `⌘+`, `⌘−` and `⌘0` change the chat text size (also in **Settings › Chatta**, which can make `Return` send instead of `⌘Return`).
- **Emojja:** a grid of emoji and symbols (arrows, math, currency, Mac keys) from Ting's menu, **launcha** (`emojja`), a **selecta** binding, or an optional hotkey in **Settings › Emojja & Poppa**. Search by name, keyword or group; `↩` pastes into the app in front, `⌥↩` pastes and keeps Emojja open, `⌘↩` copies. Recently used come first, the skin tone is a setting (Poppa's emoji use the same one), and emoji the Mac's fonts cannot draw are hidden.
- **Lingva:** a translator, off until **Settings › Lingva** turns it on, from **launcha** (`lingva` or `translate`), a **selecta** binding, or an optional hotkey in **Settings › Lingva**. Type, and each pause translates into your other languages (DeepL by default, Google, or Apple on the Mac), one row each: words typed on the wrong keyboard layout are fixed, the spelling is corrected, a single word gets its dictionary entry and synonyms. `↩` pastes a row into the app in front, `⌘↩` copies it. API keys stay in the Keychain.
- **Scratchpad:** one page for quick notes in a window of its own, with large type, wide margins and nothing else on it. Open it from Ting's menu, **launcha** (`scratchpad` or `notes`), a **selecta** binding, or an optional hotkey in **Settings › Scratchpad** that shows and hides it. `Esc` and `⌘W` hide it too, and the app you came from gets the keyboard back. Text is saved while you type to one plain text file, `~/.config/ting/scratchpad.md`; changes another editor makes to it show in the window. `⌘+`, `⌘−` and `⌘0` change the text size, `⌘F` finds. The font, size and Night, Day, Reverse or Auto look are in **Settings › Scratchpad**. See [Scratchpad](docs/CONFIGURING.md#scratchpad).
- **Poppa:** confetti over all screens or the current one, from Ting's menu, **launcha** (`poppa` or `confetti`), a **selecta** binding, or an optional hotkey in **Settings › Emojja & Poppa**. Clicks and typing go through to your apps. Settings tunes the burst, shapes, colors and emoji sets (Party, Halloween, Christmas and more, or your own); people and hands in a set take Emojja's skin tone. With **Reduce Motion** on (System Settings › Accessibility › Display), Poppa shows up to 12 still pieces on each screen that fade out after a moment instead of flying.
- **Switch Window:** search and switch open windows. Ting's menu, launcha, a **selecta** binding or an optional hotkey in **Settings › Windows** lists the open windows of every app; type part of a title or an app name and press `↩` to raise the window, including a minimized one. launcha also finds open windows by title below the apps (**Settings › Keys & Launch › launcha › Open windows**). Apps whose windows are all on another Space or in full screen show as one row that goes to the app. Requires Accessibility permission.
- **Window management:** move or resize the focused window into halves, quarters, thirds or two thirds; maximize or center it; restore its previous frame; or move it to another display. Add a leader binding from **Settings › Bindings › + › Window**, or record direct hotkeys and choose the gap in **Settings › Windows**. Window commands require Accessibility permission. **Settings › Windows › Layouts** saves the current windows as a layout, and a binding or a hotkey restores it; see [Window layouts](docs/CONFIGURING.md#window-layouts).
- **Quicklinks:** named links that launcha finds by name or alias: a web URL, a deep link such as `slack://open`, or a file or folder path (a host without a scheme opens as `https://`). Each can have an «Open with» app and its own global hotkey. Add and edit them in **Settings › Quicklinks**; in launcha, `⌘⇧K` on a quicklink sets its hotkey. See [Quicklinks](docs/CONFIGURING.md#quicklinks).
- **Actions menu:** the gear at the end of each panel's footer, or `⌘K`, opens a list of actions over selecta, launcha, Clipbawd, My Schedule, Chatta, Emojja, Lingva and Switch Window. The panel stays open with its text, selection and selecta group. The list shows what the panel and its selected row can do, each with its key (launcha's `⌘↩` reveal, `⌘⇧K` shortcut and `⌘↓` files, Clipbawd's `⇧↩`, `⌘↩` and `⇧⌘⌫`, Emojja's groups, and so on), then **Settings…** for the panel's own page, then the items of Ting's menu: open the panels, **Pause Ting**, **Needs Attention** and **Tools**. `⌘K`, the gear or Esc closes only the list. One click outside dismisses it, and so does a switch to another app or Space; a panel that closes when it loses focus closes with it, while Chatta stays open. The footer keeps the main key (`↩`, or Chatta's send key, and selecta's event keys) and Esc; My Schedule's has its five main commands, and its list only what the panel does not show. Micro-app panels have no gear.
- **Settings:** press `⌘,` in any panel for its own page (selecta: Bindings, launcha: Keys & Launch, Switch Window: Windows), or choose **Settings…** from Ting's menu or a panel's actions menu. One BobukKit window (`ChromeWindow`) with a permanent sidebar for General, Keys & Launch, Bindings, Quicklinks, Windows, My Schedule, Clipbawd, Chatta, Emojja & Poppa, Lingva, Scratchpad, Micro-apps, Widga and Advanced. The sidebar cannot be hidden or collapsed; up/down arrows navigate its focused rows. The window has a thin amber accent line and a control strip; the strip's close button and `⌘W` close Settings, including while search is focused. There is no titlebar with traffic-light buttons and no close button inside the content. Drag the strip to move the window; resize at its edges. Search finds individual settings, including sound, retention and permissions. Ting's menu keeps quick actions on top; config/reload/agent commands are under **Tools**, and updates/About under **Ting**.
- **App shortcuts:** in launcha, select an app, a micro-app, Clipbawd, Chatta, Emojja or Poppa and press `⌘⇧K`, or use its context menu to record a global shortcut. launcha shows the assigned key on each row. A new shortcut replaces the old one. Ting asks before taking a shortcut from another app. Launcher, micro-app and window-command hotkeys are reserved.
- **Fast sequences:** selecta shows the menu immediately by default. To keep it hidden while typing a familiar sequence, increase **Settings › Keys & Launch › Show menu after**.
- **Keyboard layouts:** bindings use physical keys and keep working across layouts. Launcha also understands text typed with the wrong layout.
- **Calculator and converter:** launcha can calculate expressions and convert units, number bases, dates, Unix time, currencies and 12 cryptocurrencies (BTC, ETH, USDT, USDC, BNB, SOL, XRP, TON, DOGE, ADA, TRX, LTC). `500 usd in uah`, `0.05 btc in usd` or `100 usdt to uah` shows the amount, with the rate, each source and its date below; `Return` copies the number. Money has two decimal places, a coin up to eight significant digits. Currency rates are daily reference rates from [Frankfurter](https://frankfurter.dev) and coin prices are market prices: data provided by [CoinLore](https://www.coinlore.com/). Neither is the buy or sell rate of a bank or an exchange. See [Currencies](docs/CONFIGURING.md#currencies).
- **Fuzzy search and ranking:** launcha finds names by scattered letters and forgives a typo (`1pwd` and `1pvd` find 1Password) and highlights the matched letters. An exact name or alias ranks first, ahead of running status and usage (`dt` finds the quicklink with alias `dt`). Then come names that contain the query as typed; within a group, apps you launch more often rank higher. Opt in to **Settings › Keys & Launch › Rank by apps you use** to also count apps you switch to outside launcha, and choose whether running apps go higher or lower.
- **Shared BobukKit UI:** selecta, launcha, Clipbawd, My Schedule and micro-app flows are BobukKit panels (`BobukPanel`): Esc, `⌘W` and focus loss close them, `⌘C`/`⌘V`/`⌘X`/`⌘A`/`⌘Z` reach the text field on any keyboard layout, and other `⌘` shortcuts (`⌘Q`) are swallowed. They use the kit's consistent rows, rounded panel frame and wrapping shortcut hints. Settings, Welcome and the Accessibility window are kit `ChromeWindow`s; Settings reuses the navigation rows and native search input while keeping native form controls, and all menu and reopen actions use that one window. Global hotkeys, the toast, launch at login and Homebrew updates also come from the kit. Each app keeps its own colors and commands. The kit is the public Swift package [BobukKit](https://github.com/bobuk-io/BobukKit), pinned to one revision (see [Development](#development)).
- **lowkey sites:** when lowkey is installed, Settings › Bindings › + › lowkey lists its saved sites with **Open** and **Toggle** commands for selecta. Launcha finds the same sites by title, alias or host and opens them in their lowkey profiles. Existing site bindings keep their URLs in settings. Ting runs the installed `lowkey.app/Contents/Helpers/lowkeyctl` directly for single-site open, toggle and hide; these commands require a lowkey build with the helper. Single-site `rewind` also uses the helper and reloads the configured start page. Other lowkey URLs still go to lowkey. To inspect controls, wait, click, fill, select or attach a file, use a native [lowkey micro-app step](docs/micro-apps/FORMAT.md#lowkey-steps). Starting with Ting 0.7.16 and lowkey 0.1.2, `action: save-pdf` with a templated `file:` path exports a complete page to PDF without overwriting an existing file. Agents configuring hotkeys should start with [lowkey sites](docs/CONFIGURING.md#lowkey-sites). Ting reads only `~/.config/lowkey/config.json`, not cookies or website data. Changes appear on the next open and refresh while the list is open.

![Launcha searches apps as you type](docs/images/launcha.webp)

## Widga

[Widga](docs/widgets/README.md) displays desktop widgets on the primary display
and, on request, their short status in the menu bar. It is off by default.
To try it with just the built-in clock, copy the
[clock example](docs/widgets/examples/minimal/) into an empty
`~/.config/ting/widgets/` folder and turn on **Settings › Widga › Use Widga**.

Check existing widgets before enabling Widga. They can start previously
approved micro-apps automatically, even while hidden. **Toggle Widget** in
Selecta changes visibility. Disable a widget in Settings to stop its
subscriptions. Other widgets can still use the same source.

## Micro-apps

Micro-apps are small, user-approved tools defined as YAML files. A tool can ask for input, read the clipboard or current context, run shell, Python or experimental Swift code, make HTTP, AI or local ACP (`chatta:`) requests, and show or paste its result. The folder starts empty; Ting installs no scripts automatically and has no built-in editor. Type `App Gallery` in launcha, or open **Settings › Micro-apps › Browse Gallery**, to install a [curated micro-app](docs/micro-apps/gallery/) and optionally record a hotkey. Installing never runs or approves it: Ting shows the code on the first run and asks. **Settings › Micro-apps** also lets you adjust the maximum timeout, result panel width, result text size, and the delay before the Running panel shows.

An approved micro-app can read a snapshot of Clipbawd history with `${clipboard[-1]}` (newest), `${clipboard[-2]}` (previous), and so on. Text, links and colors return text; files return newline-separated paths. Images, videos, missing entries, disabled history and headless runs fail explicitly. The snapshot stays fixed for the run. Use `env:` for shell commands, never interpolate history into shell code:

```yaml
format: ting.microapp/2
description: Show the newest clipboard history item
input: none
steps:
  - text: ${clipboard[-1]}
output:
  to: [panel]
```

**When a run finishes.** With `running_panel: toast`, a spinner toast shows while the micro-app works. Ting's other short notifications are held back only while that spinner is on screen. A successful run ends the same way however long it worked: with a **Copied** toast when the result went to the clipboard, **No output** when there was nothing to copy or paste, or a ✓ with `running_panel: toast` and no `output`. Warnings and errors can show next to this final toast, and those already on screen stay when a run finishes. With the default Running panel, a run without `output` ends silently, and a cancelled run confirms nothing. Results and errors that need a panel still open in one.

**Settings › Micro-apps › Keep final toast on screen** sets how long the final toast stays: 0–30 seconds, 3 by default. The time starts at your next pointer movement, click or key press, so you do not miss a toast while you are away. **Off** (0) shows no final toast; the spinner, warnings and errors still show. A copy you make by hand in a micro-app panel always shows an ordinary **Copied** toast. Warnings and errors stay 6 seconds after your next input, for example **Not pasted. The result is on the clipboard.**

Ting sends a banner notification only for a `notify` step. To get one at the end of a long run, make `notify` the last step.

See the [micro-app format and examples](docs/micro-apps/FORMAT.md). A micro-app can also be [one JavaScript file](docs/micro-apps/JAVASCRIPT.md) that lists the permissions it needs. Each run of a script gets a separate helper process with 5 seconds of processor time, a 64 MiB JavaScript heap, a 1 MiB stack and an independent time limit; it is not a sandbox. Review a file before approving it: its commands run with your user permissions and may access the network.

## Updates

A downloaded copy checks for updates with [Sparkle](https://sparkle-project.org); choose **Ting › Check for Updates…** in Ting's menu to check now. A Homebrew-installed copy updates only when you choose **Ting › Update Ting via Homebrew…** from the menu or Settings. Both update methods keep your settings and shortcuts.

When something else replaces Ting while it runs, such as `brew upgrade` in a terminal, macOS stops answering the Accessibility requests of the running copy. Ting then asks once to restart. With **Later** it goes on, but window commands, layouts, Switch Window, pasting and key presses report that Ting needs to restart; choose **Restart Ting** in Ting's menu at any time. You do not need to allow Accessibility again.

To uninstall a Homebrew copy, turn off launch at login, quit Ting, then run:

```sh
brew uninstall --cask bobuk-io/tap/ting
```

This keeps your data. Add `--zap` only if you also want to delete settings, micro-apps, approvals and history.

## Privacy and permissions

Ting has no accounts, analytics or backend. It does not ask for Input Monitoring permission, unless you turn on Extended key capture to use keys macOS ignores (Stop, Again, F21…), and does not read keystrokes outside its own panels; Accessibility is needed to move or resize windows, to list and switch windows (window titles are read only while the list is open and are never stored; the order of apps comes from the macOS window list without titles, so no Screen Recording permission), paste into another app, read selection/window context, or inspect Firefox private-window titles. My Schedule reads selected calendars directly from macOS through EventKit only while loading its panel or settings. Event notes are inspected to detect known meeting links, and read together with the people invited for the event whose details you open; Ting retains the detected URL in memory and stores no event contents. Launcha searches your installed apps and, when allowed, selected folders, and with **Shortcuts** on, the names of your shortcuts in the Shortcuts app. It keeps usage counts locally. Micro-apps run only after approval.

The first currency conversion in launcha, such as `500 usd in uah`, downloads the table of reference rates from `api.frankfurter.dev`. Ting calculates the amount on your Mac: what you type, the amount and the chosen currencies are never sent, and the request is the same for everyone. Ting keeps the table on your Mac and asks again only with a currency query after 12 hours.

A conversion with a coin, such as `0.05 btc in usd`, downloads the prices of all 12 coins from `api.coinlore.net` ([CoinLore](https://www.coinlore.com/)), again with the same request for everyone: no account, no key, no cookies, and nothing of what you typed. Ting keeps these prices too and asks at most once in 5 minutes, only with such a query. A coin in another currency than the US dollar also needs the table of Frankfurter.

Without a currency or coin query, or with **Convert in launcha** off, nothing is requested. Other conversions and the calculator never use the network.

### Accessibility for chosen apps only (macOS 27.3)

From macOS 27.3, apps that control other apps are listed in **System Settings › Privacy & Security › System & App Protection Override**. With **Choose Apps** there, Ting may reach only the apps you choose. Settings then shows Accessibility as **Limited**, and **How to Allow an App…** beside it opens the steps.

- **Choose the destination:** click ⓘ next to Ting and add each app that should get pasted text or keys, for example the editor where you use Lingva, Emojja, Clipbawd or a micro-app. With **At Any Time** macOS does not ask again; with **Ask First** it asks you before Ting may control the app, and that first paste or key may be lost.
- **What Ting does:** it checks whether macOS lets it send keys to any app. If not, paste, copy and key steps go directly to the app you started from instead of the keyboard focus. Text for Ting's own Scratchpad goes in directly and needs no permission.
- **What Ting cannot tell:** macOS does not report whether a key arrived, and its answer about one app is the same for an app you did not choose and for one set to **Ask First**. So Ting does not name a blocked app or stop in advance: when a paste does nothing, check that the app is on the list. Ting never asks for access to all apps by itself.
- **Other limits:** window commands, Switch Window and context from an app that is not on the list can fail too. macOS may keep an old answer while Ting runs, so restart Ting if a change of the list has no effect.

Clipbawd keeps history in memory by default. Enable **Settings › Clipbawd › Keep history between launches** to save it locally in `~/Library/Application Support/Ting/Clipbawd/`. The archive is restricted to your user and excluded from backups, but has no additional encryption. Turning persistence off deletes the stored archive; the current session remains in memory. **Clear History** or turning **Use Clipbawd** off deletes both. File deletion is not a secure erase of filesystem snapshots or existing backups.

**Retention limits** defaults to 100 entries, 50 MiB and 30 days; all three are configurable and 0 days means no age limit. Limits apply to session history too. Oldest copies are removed when count/size limits are exceeded; age cleanup runs hourly and on restore/config changes. Reusing an entry does not reset its age; copying it again does. The disk bound also includes archive metadata. Settings show both payload usage and the actual archive size. Existing explicitly configured limits are kept.

Clipbawd supports PNG, JPEG and TIFF images, basic Markdown syntax coloring without loading embedded images, and one local MP4/MOV/M4V video per copy (up to 30 seconds and 32 MiB including other retained representations). Video previews show a thumbnail and duration, with no playback. Unsupported or longer movies are skipped. Movie bytes are owned by the history, so the source can be deleted; other files remain path references, not file backups. Copying a video creates one private temporary file for apps that accept file URLs; the next video replaces it, and clearing/disabling history removes it.

Clipbawd skips copies made while Secure Keyboard Entry is on, copies that password managers mark as secret, copies from private browser windows it can recognise (Firefox and its forks; Chrome, Brave, Edge and Vivaldi when you allow it), copies from apps you exclude, or text that starts with a prefix you list. It loads nothing from copied links unless you turn on **Fetch link titles, icons and images**.

Chatta saves the conversations of Chat mode, without attachments, reasoning, tool calls or API keys, in `~/Library/Application Support/Ting/chatta-history/`. Only your user can read the folder; the text has no additional encryption and is part of your backups. **Delete…** on a chat removes its file. The agent or API provider you chat with receives what you send and may keep its own copy.

Scratchpad keeps its text in `~/.config/ting/scratchpad.md` on this Mac and sends it nowhere. Only your user can read a file Ting creates; the text has no additional encryption and is part of your backups.

Lingva is off until you turn on **Settings › Lingva › Use Lingva**. With **DeepL** (the default) or **Google** under **Translate with**, Lingva automatically sends the text in its field to the selected service after each pause in typing, without waiting for `Return`; the layout fix and the spelling correction happen on this Mac first. When the service finds another source language than Lingva guessed, the text is sent once more. Synonyms of a single word send extra requests: the English synonyms and, to DeepL, a short dictionary definition of the word as context. Turn **Synonyms of one word** off in **Settings › Lingva** to stop those. **Apple** (macOS 26 or later) translates on this Mac, and the text is not sent to a translation service. Micro-apps you approve can translate with the same service; their approval names it, and Ting asks again when you change it. API keys are stored in the Keychain, never in `config.json`, and go only to their own service.

Read the [security policy](SECURITY.md) for the security model and private vulnerability reporting.

## Documentation

- [Configuration and key bindings](docs/CONFIGURING.md)
- [Widga configuration and examples](docs/widgets/README.md)
- [Micro-app format and examples](docs/micro-apps/FORMAT.md)
- [JavaScript micro-apps](docs/micro-apps/JAVASCRIPT.md)
- [Release notes](docs/releases/)
- [Ting on bobuk.io](https://bobuk.io/apps/ting/)

## Development

Build and test on macOS with Swift 6.2 or later:

```sh
swift build
swift test
./Scripts/run.sh
```

Use `TING_CONFIG=/tmp/ting-test.json` to keep your personal configuration untouched. See [contributing and release scripts](Scripts/) and the [release notes for 0.7.5](docs/releases/v0.7.5.md).

A release is prepared with `Scripts/release/prepare.sh` (version and `docs/releases/v<version>.md`), lands through the train, and the Deploy publishes the GitHub release with `appcast.xml`; the landing site then takes the feed from that release.

### BobukKit

Ting takes its shared UI, system services and release scripts from the public [BobukKit](https://github.com/bobuk-io/BobukKit). `Package.resolved` holds one revision for both the Swift package and the managed scripts: `Scripts/release/` and the entry points listed in `Scripts/release/ENTRIES`. No GitHub account is needed.

```sh
Scripts/check.sh --locked                  # build, all tests and the kit's tests at the committed revision
Scripts/check.sh                           # a new cycle: pin the current BobukKit main, copy its scripts, then the same checks
Scripts/update_bobukkit.sh --check         # read-only: compare the lock, the checkout and the managed scripts
Scripts/release/test_spm_consumer.sh       # the dependency contract, offline, under a minute
Scripts/release/verify_spm_build.sh        # clean isolated builds, all tests and a universal ad hoc bundle, several minutes
```

- Use `--locked` to repeat checks. Only `Scripts/check.sh` without arguments moves to a newer kit; review, landing, packaging and releases stay at the locked revision.
- After a new cycle passes, commit `Package.resolved` and `Scripts/` together. If it fails, fix Ting or restore both from git.
- Before you add a window, panel, control, hotkey, file store or process, read the documents of the pinned kit: the catalog in `.build/checkouts/BobukKit/README.md`, the rules in `AGENTS.md` and the recipes in `COOKBOOK.md` next to it. They appear after `swift package resolve` or `Scripts/check.sh --locked`.
- Never edit the checkout or the managed scripts here; change them in BobukKit. [The release kit's README](Scripts/release/README.md) explains the checks and how to recover from a failed one.

## License

Original Ting code is licensed under [0BSD](LICENSE). Adapted build and release scripts retain their MIT attribution; Sparkle is distributed under its own license. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
