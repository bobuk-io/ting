fix(panels): ⌘K opens the actions menu at the gear; launcha's window hugs its card

The ⌘K actions menu (#99) opened away from the gear, most visibly in launcha.

1. A click on the gear opens the menu under the pointer, with the gear lit. ⌘K opened it at a fixed offset from the window's lower right corner, with the gear unlit. In a panel whose window is taller than its card, that put the menu far from the gear.
2. launcha's window was a fixed see-through frame up to 640pt tall, with the card at its top. A window screenshot captured the empty area below the card, and the ⌘K menu opened far below it.

Changes:

- `PanelFooterGear` puts a `PanelActionsGearView` behind the gear. `PanelActionMenu.anchor` opens the ⌘K menu at its center, as a click would. This covers the panels with `PanelFooter`: launcha, selecta, clipbawd, emojja and My Schedule.
- `popUpActions` lights the gear while the menu tracks, so ⌘K looks like a click.
- `LaunchaController` fits the window to the card's height (`onGeometryChange` on the card), keeping its top in place. The list's height limit still comes from the screen, as before.

Chatta and the window switcher draw their gear in BobukUI's `ShortcutFooter`, which has no marker; they keep the old corner offset.

Test: `PanelActionMenuTests.testKeyboardAnchorIsTheGear`.

Related: #99 (the actions menu and its gear)