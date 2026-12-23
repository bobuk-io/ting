feat(launcha): keep the search for a while after closing

Related: #79 (step 2; step 1 was `keepPanelsFor`, #131 fixes its toggle).

## What

New setting `launcha.keepSearchFor` (seconds, 0...180, default 0 = current behaviour). Settings › launcha › **Keep search after closing**, a stepper with 5 s steps.

Like Raycast's "Pop to Root Search": when launcha loses focus and comes back within that time, the query is back and selected, so you either go on with it or type a new search. The selected row is selected again; a file row once Spotlight lists it.

## When the search is kept

Only on a focus loss (`DismissReason.resignedKey`):

- a click elsewhere
- launcha's own hotkey or the leader
- another panel taking focus

## When it starts empty

- Esc, ⌘W, the Close action
- opening a result
- the time ran out

## Close order fix

Hiding the panel fires its own `resignedKey` dismiss. Before, `LaunchaController.close()` hid the panel first, so Esc or opening a result could be followed by a focus-loss close that kept the search. Now the model closes (and decides whether to keep) before the panel hides, and `activateSelection` closes the model before `onRequestClose`.

## Changes

- `LaunchaSettings.keepSearchFor` (`Config.swift`): clamped decode, encode, range `keepSearchForRange`
- `LaunchaModel`: `keepSearchFor`, injectable `now`, `KeptSearch` (query, selection id, `followsFiles`, close time); `open()` restores it within time; `close(keepSearch:)`; `restoringSelectionID` reselects the row once it shows up, dropped on any selection move or query change
- `LaunchaController`: `close(keepSearch:)` keyed on the dismiss reason
- `SettingsRoot`: stepper row with caption
- Tests: `LaunchaModelTests.testKeptSearchComesBackWithinTimeAndOnlyAfterAFocusLoss`; `ConfigTests` `keepSearchForClamping`, `keepSearchForDefaultsToOff`
- `docs/CONFIGURING.md`, `docs/releases/unreleased.md`

## Testing

`swift test --filter LaunchaModelTests`: 21 passed. `ConfigTests` keepSearchFor tests passed.

Independent of #131; the two share only `docs/releases/unreleased.md`.

## Notes

### Lingva has a similar setting

Lingva's **Forget the text after** (`lingva.forgetAfterMinutes`) does the same for its panel, on another scale and with the opposite zero:

| | launcha `keepSearchFor` | Lingva `forgetAfterMinutes` |
|---|---|---|
| unit | seconds | minutes |
| range | 0...180, stepper by 5 | picker 5, 15, 30, 60, Never |
| `0` | forget at once (default) | never forget |
| default | 0 | 15 |

Lingva's 5 min...Never was probably a mistake: it should be the same 0...180 s stepper, with `0` = forget at once, as here. Could you please say whether you want them unified that way?