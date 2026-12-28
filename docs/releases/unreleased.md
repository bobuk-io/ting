# Unreleased

Notes for the next Ting release. The release Ticket moves them into `docs/releases/v<version>.md`.

## New

- **My Schedule: Day and Week scroll through the whole day.** They open with 9:00 to midnight, and an hour keeps its height and place from week to week. **Settings › My Schedule › Day and Week** sets the first hour and how many hours show at a time. `T` also brings these hours back.
- **My Schedule: marks for events out of view.** In Day and Week `↑ 2` or `↓ 1` at the top or bottom edge of a day counts its events that are wholly out of view there, also under the all-day events. A click scrolls to the nearest one and opens nothing. The marks show only a direction and a count, also with titles hidden.
- **My Schedule: the right pane can be resized.** Drag the line beside it; a double-click on the line brings its own width back.
- **My Schedule: the right pane of Day and Week lists the selected day** when no event is selected.

## Changed

- **My Schedule: a double-click opens the event in Calendar**, no longer the details; `Space` still shows those. **Settings › My Schedule › Double-click on an event** can make it join the meeting instead. While titles are hidden with `H`, a double-click set to Calendar does nothing, just like `⌘O`.
- **My Schedule: nothing moves when you hide titles.** A crossed-out eye beside the title replaces the line "Titles hidden · H to show", and each "Busy" takes the lines of its event.
- **My Schedule: messages are toasts**, as in the other tools, and name neither the event nor the meeting service.
- **My Schedule: at most two rows of all-day events** in Day and Week, with "+2 more" under them. A click on it, there or in Month, lists the day in the right pane.
- **My Schedule: free time looks like an event**, all in green, with its start and length. With it turned off, the box at the top still says whether you are free.
- **My Schedule: with no more events today**, the box at the top names the next one.
- **My Schedule: `⌘↑` and `⌘↓` in the day's list of Month and Year** go to its first and last event, as in Day and Week.
- **My Schedule: the small month marks the day the list is scrolled to**, and the other views open on it. Today is amber in the list, and tinted in the small month also as a day of the month beside.

## Fixed

- **My Schedule: Month beside the right pane has a dot for each event of a day**, on as many lines as fit. It showed four at most.
- **My Schedule: `⌘↓` from an all-day event** goes to the first timed event, not past it to the last one.
- **My Schedule: Year lists all-day events.** A holiday read "No events".
- **My Schedule: scrolling the list redraws less.** Only the small month follows each day, and the title each month.

Thanks to [@pavel-alay](https://github.com/pavel-alay) (#146) for the changes to My Schedule.
