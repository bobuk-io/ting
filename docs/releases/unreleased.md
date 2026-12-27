# Unreleased

Notes for the next Ting release. The release Ticket moves them into `docs/releases/v<version>.md`.

## New

- **My Schedule: a new look and a Schedule view.** Five views share one date, each with a key: Schedule (`S`), a list of days without an end, Day (`D`), now an hour grid of one to five days with the place on each event that has room, Week (`W`), Month (`M`) with the events in its days, and Year (`Y`). The panel opens in Schedule the first time and then in the view you used last, also after a restart. Thanks to [@pavel-alay](https://github.com/pavel-alay) (#145).
- **My Schedule: event details.** `Space` or a double-click shows the place, your reply, the people invited and the notes beside the view, with a button to join. **Settings › My Schedule › Event details** can leave the names out. People and notes are read only for the event whose details are open, and are not kept.
- **My Schedule: open in Calendar.** `⌘O` opens the selected event in Calendar.
- **Selecta: where an event opens.** The footer of a calendar row now names the place, My Schedule or Calendar (**Settings › My Schedule › Open event in**), and My Schedule opens with the event's details.
- **My Schedule: free time.** **Settings › My Schedule › Schedule view** turns free time off or sets the shortest gap that counts, 5 minutes by default.

## Changed

- **My Schedule: four habits to change.**
  - **A double-click opens the details** of an event. It used to join the meeting; `Return` or the button in the details joins.
  - **`D` is the hour grid and `S` is the list.** The list of a day that `D` used to show is now Schedule.
  - **The Back, Today, Forward, Titles and Refresh buttons are gone.** Use `⌘←` for Back, `T` for Today, `⌘→` for Forward, `H` for Titles and `⌘R` for Refresh. Today and Titles are also in the footer, and Back (**Previous**), Forward (**Next**) and Refresh in the `⌘K` list.
  - **Year no longer marks the days with events.** `Space` or `Return` on a day lists its timed events.
- **My Schedule: hidden titles hide more and stay hidden.** `H` now leaves only a grey "Busy" and the time of each event, also after a restart, until you press it again. Every view then says "Titles hidden · H to show", also without events and with details open.
- **My Schedule: `Return` works while titles are hidden.** It joins the meeting of the selected event as usual, and if that fails, the message names neither the event nor the meeting service. `⌘O` does nothing then, since Calendar would show the event.
- **My Schedule: all-day events no longer make you busy**, and an unanswered invitation says "Not answered" instead of "Pending".
- **My Schedule keeps its day and event** for the time set in **Settings › General › Keep search after closing**. `Esc`, `⌘W` and **Close** start on today.

## Fixed

- **My Schedule says when it cannot read further days.** In Day and Week, `←` and `→` look for the next event past the days already read. When Calendar could not be read there, nothing happened; now the usual error with **Try Again** shows.
- **My Schedule no longer crashes in a window resize loop** that could happen on macOS 27.3. Thanks to [@pavel-alay](https://github.com/pavel-alay) (#145).
- **Chatta stays out of Split View.** When Chatta floated over a full-screen app and you added a second window in Split View, macOS could give Chatta the tile of that app. Chatta still floats over full-screen apps, but it is no longer a tile, and it no longer goes full screen itself. Thanks to [@kdimtriCP](https://github.com/kdimtriCP) (#143, #144).
