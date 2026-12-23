fix(micro): launcha's hotkey and double tap toggle a kept micro-app panel

Related: #79 (`keepPanelsFor`, step 1).

## The flow

With `microApps.keepPanelsFor` above 0, a micro-app panel that loses focus hides and its flow is kept: the run goes on and its result arrives quietly. The launcha hotkey, a leader double tap and **Open launcha** bring a kept flow back instead of opening launcha (`AppModel.restoreMicroFlow`, which only looks at `microFlow.isRetained`).

## Where it breaks

Take a micro-app with a panel result (e.g. a long `sleep`), its panel hidden by a click elsewhere:

1. **launcha hotkey**: the 1st press restores the panel. The 2nd press finds a flow that is on screen but not retained, so `restoreMicroFlow` returns false and launcha opens over the panel. launcha takes focus, the panel hides and is kept again. The hotkey cycles panel → launcha → panel instead of panel ↔ hidden.
2. **Leader double tap**: the 1st tap opens selecta (after `showDelay`), then it depends on timing:
   - selecta shows before the 2nd tap: selecta takes focus, the panel hides and is retained, the 2nd tap restores it. The panel blinks and stays.
   - the 2nd tap comes before selecta shows: the panel is still on screen and not retained, so launcha opens.

   The same gesture on the same shown panel gives either the panel or launcha.

## Fix

The hotkey and the double tap now toggle a live flow:

- panel on screen: hide it and keep the flow (`MicroAppFlowController.hide()`, the same path as a focus loss, so an approval still closes with refusal)
- flow kept: restore it
- no flow (Esc, expiry, result delivered to clipboard/app): launcha opens as before

launcha never opens while a flow is alive. Esc on the panel ends the flow, and the next press opens launcha.

The double tap goes by the panel's state at the first tap (`microOnScreenAtLeaderTap`, recorded when the leader goes down with selecta closed), since selecta may have hidden the panel by the 2nd tap.

`keepPanelsFor: 0` is unchanged. **Open launcha** from the menu bar or a selecta binding still only restores a kept flow: that click already took focus from the panel.

## Changes

- `MicroAppFlowController`: `isOnScreen` (set on show, cleared on every order-out) and `hide()`
- `AppModel`: `toggleMicroFlow(wasOnScreen:)` for the launcha hotkey and `leader.onDoubleTap`; `microOnScreenAtLeaderTap` recorded on a leader press with selecta closed
- `MicroAppRetentionTests.testLaunchaHotkeyAndDoubleTapToggleARunningFlowWithoutLauncha`: hotkey, quick and slow double tap; each hides then shows the panel, launcha stays closed, one run; after Esc launcha opens
- `docs/CONFIGURING.md`, `docs/releases/unreleased.md`

## Testing

`swift test --filter MicroAppRetentionTests`: 13 passed.