# Widga

Widga displays desktop widgets on the primary display. It is off by default.
Start with the [configuration guide shipped with Ting](WIDGETS.md).
**Settings → Widga** offers **Configure with Chatta** and **Copy Agent Prompt**.
Both use that guide and the paths of the running installation.

## Try it

Copy the [clock example](examples/minimal/) into an empty
`~/.config/ting/widgets/` folder and enable **Use Widga**. If the folder
already has a layout, merge the clock into its existing widgets list.
With `TING_CONFIG=/tmp/example.json`, the folders are
`/tmp/example.json.widgets/` and `/tmp/example.json.micro/`.

- **Widgets** shows each tree. Use the pencil to edit ordered content.
  **Drag Widgets** moves a whole tree by any member. The root snaps to
  the nearest anchor on save. Its offset preserves the drop position.
  Hold **⌥ Option** to reveal hidden blocks with a crossed-out eye.
  A concurrent file edit cancels the save.
- **Blocks** lists all definitions, their owners and status. Select a
  micro-app name to review or revoke its approval in **Micro-apps**.
  Enabled widgets can start approved programs automatically. External
  executables invoked by a program are outside its approval hash.
- **Retry** requests a fresh result for a failed finite source. **Errors**
  controls markings across all copies of a block. Invalid layouts stop
  the resident until repaired. An invalid block leaves valid peers available.

## Example bar

The [bar](examples/bar/) uses one row of four fixed-size blocks. Merge its
[widgets](examples/bar/widgets/) into the widget folder and its two
[micro-apps](examples/bar/micro/) into the micro-app folder. Preserve any
existing layout and styles. Review both programs in Settings → Micro-apps.

- The clock uses the built-in system source.
- The weather micro-app requests Prague's current temperature every 15
  minutes from [Open-Meteo](https://open-meteo.com/en/docs). To change
  cities, update the coordinates in bar-weather.yaml and the label in
  weather.yaml. The request sends those coordinates to Open-Meteo.
- CPU and RAM share one Swift stream. CPU measures busy ticks since the
  previous sample. RAM estimates the percentage of physical memory used by
  nonpurgeable internal, wired and compressed pages. The first reading
  takes one second after launch. Subsequent samples run every five seconds
  and only changed values are emitted. Edit the numeric rules in cpu.yaml
  and ram.yaml to change colors without recompiling or approving new code.

## Occasional program runs

A block can run a noninteractive command, Python or Swift micro-app once
or at an interval. See the [one-minute uptime example](WIDGETS.md#choosing-between-a-finite-run-and-a-stream).
The program exits after producing one result. Widga reuses cached Swift
executables and shares a run between subscribers due at the same time.
For event subscriptions or persistent connections, use a stream instead.

## Job dashboard on demand

The [dashboard example](examples/dashboard/) displays backup and sync status
from one micro-app. It uses fixed sample data and makes no network requests.
Merge the blocks and the `jobs` widget into the active profile, install
`job-status.yaml` in the micro-app folder and review it in Settings → Micro-apps.
In Settings → Bindings, add **Toggle Widget → jobs** on a free key. Hide the
row with that binding while keeping background updates active.

For live data, replace the sample `text` step with a `url` step pointing to
your own read-only JSON status endpoint. Keep the two fields and review the
updated code. The blocks share a request when due together. The example
checks existing jobs. It does not start a backup or sync. A red value means
the job reported failure. Hatching indicates a problem fetching or rendering
the result. See [background checks](WIDGETS.md#background-checks-and-a-dashboard-on-demand)
for timing and an alternative that hides healthy results automatically.

## Status in the menu bar

The [menu bar example](examples/menu-bar/) puts the number of open jobs into the
macOS menu bar, from a [demo micro-app](examples/menu-bar/micro/demo-jobs.yaml)
with fixed data. Merge `job-count.yaml` and the `open-jobs` widget into the active
profile, install `demo-jobs.yaml` in the micro-app folder and approve it from the
item's own menu. See [Status in the menu bar](WIDGETS.md#status-in-the-menu-bar)
for the fields, the states and the difference between hiding and disabling.

### Microphone mute

The [microphone widget](examples/microphone/) adds a live menu bar indicator
for the **default macOS input**, inspired by [MicStatusAI](https://github.com/Disconnecter/MicStatusAI).
It works with or without the [Toggle Microphone](../micro-apps/gallery/README.md#toggle-microphone)
Gallery app. The first Swift build needs Xcode or Command Line Tools.

1. Copy [microphone-status.yaml](examples/microphone/micro/microphone-status.yaml)
   into your active micro-app folder. This hidden stream only reads settings.
2. Copy [mic-state.yaml](examples/microphone/widgets/mic-state.yaml) to your
   widgets folder. Merge the `microphone` entry from [layout.yaml](examples/microphone/widgets/layout.yaml)
   into the existing `widgets:` list. Use the whole file only for a new layout.
3. Enable **Use Widga** in **Settings → Widga**. Click the locked menu bar item
   and choose **Review Approval…** for `microphone-status`.
4. To control mute, install **Toggle Microphone** from **App Gallery** and
   review it. Assign an unused hotkey (for example, `⌃⌥M`) in **Settings →
   Micro-apps** or run it in Launcha. Clicking the icon opens Widga’s menu,
   not the toggle. Unmuting can make you audible to apps using that input.

🟢 means unmuted, 🔴 muted, and `?` unavailable. Hover for device and state.
Unmuted does not mean recording. A warning badge means the last reading may
be stale. The toggle reads back the change and reports failure if it cannot
verify it. Inputs without a writable main mute switch, including devices with
only per-channel controls, are unsupported. Neither micro-app records audio
or changes input gain.

One read-only Swift process listens for Core Audio mute and default input
changes. Disable the widget to stop it; hiding the menu bar item alone keeps
it running. The toggle runs only when invoked.

## Offline validation

Run from the checkout or use `Ting.app/Contents/MacOS/ting-widgets`.
The checker validates YAML and references without running micro-apps,
reading approvals or contacting external services. If Ting uses a custom
`microApps.maxTimeout`, add `--max-timeout SECONDS` after the micro-app
folder to use the same validation limit. The default is 300 seconds.

```sh
d=docs/widgets/examples
swift run ting-widgets check --folder "$d/minimal"
swift run ting-widgets check --folder "$d/audio"
swift run ting-widgets check --folder "$d/bar/widgets" --micro-dir "$d/bar/micro"
swift run ting-widgets check --folder "$d/dashboard/widgets" --micro-dir "$d/dashboard/micro"
swift run ting-widgets check --folder "$d/menu-bar" --micro-dir "$d/menu-bar/micro"
swift run ting-widgets check --folder "$d/microphone/widgets" --micro-dir "$d/microphone/micro"
swift run ting-widgets check --folder "$d/workspaces" --micro-dir "$d/micro"
swift run ting-widgets check --folder "$d/stream/widgets" --micro-dir "$d/stream/micro"
swift run ting-widgets check --micro-dir "$d/micro" "$d"/*.yaml
```

The [weather card](examples/weather-card.yaml) and [compact block](examples/weather-compact.yaml)
share a [finite micro-app](examples/micro/weather-sample.yaml).
The [workspace strip](examples/workspaces/) highlights the focused workspace from sample data.
The [badge example](examples/badges/) uses Ting’s Accessibility permission.
The [audio example](examples/audio/) shows the default output device and its volume.
The [stream example](examples/stream/) includes a Python micro-app.
See the [micro-app reference](../micro-apps/FORMAT.md) for Swift steps.

## Runtime

Ting watches the folder and parses YAML off the main thread. The settings
page, resident and CLI share [TingWidga](../../Sources/TingWidga).
The [resident](../../Sources/TingWidgets/WidgetHost.swift) owns the panels,
scheduling and source processes. One block can appear in multiple widgets.
Each instance gets a panel and shares the subscription and rendered data.

Ting sends switches, reloads, approval changes, retries, drag mode and badge replies over a
private control pipe. Approval changes signal the resident to reread the shared grants without reloading YAML. The resident reports status categories, badge
requests and panel data over stdout. Control messages are newline-delimited JSON limited
to 64 KiB. Ting checks badge requests
against the enabled layout. Ting continues receiving status updates while it
reads the Dock. A newer badge request cancels the previous read.

Source data stays in the resident, except for blocks of enabled widgets
marked `selecta: true` or `launcha: true` and the one block of an enabled widget's
`menuBar`. The resident picks those blocks from the
layout and sends their records as `{"panelData":{"id":…,"data":…,"at":…}}`
lines: only changes, at most one line per block per second (the latest
record wins). A record above 32 KiB is replaced by a size marker; the
desktop is not affected. An unchanged record of a scheduled micro-app only
refreshes its time, once per interval, or once after Retry and Refresh Now. Ting binds the records off the main
thread and keeps the last good one per block in memory, never on disk or in
the log. Selecta and Launcha read only that copy: opening them never waits
and never starts a source. They redraw only while open. Both processes draw
blocks with the shared [TingWidgaUI](../../Sources/TingWidgaUI) renderer.
After a resident restart the copy stays, dimmed, until fresh records arrive.
Turning Widga off clears it.

[Menu bar items](../../Sources/Ting/MenuBar/WidgetStatusItemController.swift) belong to
Ting, not to the resident: one per enabled widget with a `menuBar`. They bind their
own templates to the same copy. Refresh Now is the `retry` control message, which
the resident also accepts for a healthy finite source.

The [scheduler](../../Sources/TingWidgets/WidgetSchedule.swift) shares
finite runs and keeps individual deadlines. Up to three micro-apps can run
concurrently in this scheduler. The clock and Dock badges each run independently
of that limit, with one request at a time per built-in source.
[Audio](../../Sources/TingWidgets/WidgetAudio.swift) bypasses the scheduler. All its
blocks share one set of Core Audio listeners, removed with the last subscriber.
If the listeners cannot be registered, use **Reload** to try again.
Each [stream](../../Sources/TingWidgets/WidgetStreams.swift)
uses a separate stdout pipe. The latest complete record wins. The final
unsubscribe stops the process group. Streams reconnect after 1, 2, 4, 8,
16 and then 30 seconds. Missing dependencies and Swift build errors wait for manual Reload or a changed source.

Closing the control pipe or losing the parent stops the resident.
After an abnormal exit [Ting](../../Sources/Ting/Services/WidgetResident.swift)
cleans up process groups in the resident’s macOS session before recovery.
Finite programs, streams and Swift compilers each lead a separate process
group in that session. Cancelling one job leaves other groups running.
Crash cleanup requires Ting to stay alive and cannot reach programs that
explicitly create a new session. Ting retries
after 1, 2 and 4 seconds, up to three times per minute. Use **Reload** to retry.
