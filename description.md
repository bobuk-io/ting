fix(panels): the actions menu toggles, closes at once and stays on the screen

Related: #99.

## Problems

- `⌘K` opened the actions menu but didn't close it. In Chatta every extra `⌘K` was queued, and each menu then needed its own Esc.
- A system menu fades for about 250 ms before it reports a click or Esc, so everything felt late.
- The first click outside only closed the menu; the panel needed a second one.
- After a wake with the menu open, launcha closed under it. The menu stayed on the screen and took no keys, and macOS held back every hotkey until it was gone.
- With the gear low on a small screen, the menu was squeezed and had to scroll.

All of these come from `NSMenu` tracking. I tried to work around it from outside and it could freeze the menu. `NSPopover` has no tracking, but always draws an arrow.

## Fix

The actions are now a list in a small window at the gear (`PanelActionsWindow`), with the same items in the same order. It never takes the keyboard from the panel.

- `⌘K`, the gear and Esc close it and leave the panel open. A click on a row or `↩` runs it at once.
- One click outside, or a switch to another app or Space, closes it. A panel that closes when it loses focus closes with it.
- It opens below the gear, or above it when there is no room, and is always whole on the screen. A list taller than the screen scrolls.
- **Tools** and **Needs Attention** open in place: `↩`, `→` or a click opens, `←` goes back.
- The panel's own shortcuts still work with the list open. Other keys don't reach the panel.
- VoiceOver gets an announcement for the list and the selected row.

No menu tracks over the panels any more, so `beginMenuTracking`/`endMenuTracking` and `suspendKeys`/`resumeKeys` in every controller are gone. The gear no longer lights up while the list is open.

## Testing

Full `swift test` passes. New tests cover the toggle in every panel, the keys, placement on the screen, focus loss and Space changes. Not checked by hand: VoiceOver, and tooltips on cut-off **Needs Attention** texts.