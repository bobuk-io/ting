feat(micro): keepToastsFor, and no banner notification unless a step asks

## Problem

Related to #121.

When a micro-app succeeds, Ting picks how to say so with a fixed 3 second limit: a toast up to it, a macOS banner notification after it. The limit is in neither the micro-app file nor Settings, and it contradicts what both say.

**Same file, different endings.** A micro-app that calls the network takes 2.8 s once and 3.2 s the next time. The first run ends with a `✓` toast, the second with a **Done** banner.

| Micro-app | Up to 3 s | Over 3 s | Over 3 s, notifications off |
|---|---|---|---|
| `running_panel: toast`, no `output` | `✓` in the running toast | banner **Done** | `✓` toast |
| `output` to the clipboard | **Copied** toast | banner **Copied** | **Copied** toast |
| default panel, no `output` | nothing | nothing | nothing |

**Contradictions**

1. **`running_panel: toast` ends in a banner.** The file asks for a toast. `FORMAT.md` says the run "ends with a `✓` in the same toast", with no mention of time. The README says a longer run sends a banner.
2. **Two banners.** A long run with its own `notify` step sends that one and Ting's **Done**. The file cannot turn the second one off.
3. **The only way out breaks something else.** Turning Ting's notifications off in System Settings brings the toast back, but then every `notify` step fails with an error.
4. **It is not a rule for long runs.** With the default panel and no `output`, a two-minute run ends silently.

**Hidden defaults**

| Default | Where it can be seen or changed |
|---|---|
| over 3 s of work: banner instead of toast | README only, cannot be changed |
| waits for answers do not count towards the 3 s | README only, cannot be changed |
| the final toast stays 3 s | README and `FORMAT.md`, cannot be changed |

The two 3 s values are unrelated, which makes the behavior harder to work out.

**Two fixes for one problem.** #121 was about toasts you miss while away. Two of its options landed together: a toast now waits for your next key press, click or pointer movement before its time starts, and a late one becomes a banner. The first already solves it, so the banner only adds noise.

## Change

This is about **successful** runs only. A failed run is out of scope: it always opens the error panel, which stays until `Esc` or a click elsewhere.

What shows on success now depends only on what the person wrote, not on how long the run took.

- **The toast** (`✓`, **Copied**, **No output**) shows however long the run took. As before, a run whose result opens in a panel shows no toast, and neither does the default panel with no `output`.
- **A banner notification** comes only from a `notify` step.
- **`microApps.keepToastsFor`** (0–30 seconds, default 3, **Settings › Micro-apps › Keep final toast on screen**) sets how long that toast stays. `0` shows none. The name and the meaning of `0` follow `keepPanelsFor`.
- **Warnings and errors no longer get lost around a run.** They now show next to the final `✓` instead of being dropped, which matters when it may stay for 30 seconds, and the end of a run no longer clears the ones already on screen.

Unchanged: the micro-app format, the error and result panels, and the 3 s the toast stays by default. The timing code for the limit is gone.

## Trade-off

A long run no longer leaves an entry in Notification Center by itself. A micro-app that needs one asks for it with a last step:

```yaml
steps:
  - command: ./long-job.sh
  - notify: Long job is done
```