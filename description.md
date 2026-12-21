feat(launcha): rank an exact name or alias match first

Typing `dt` showed my quicklink "Desktop" (alias `dt`) second: launcha ranks usage above match quality, so a more used item that matched `dt` only loosely (initials) came first.

A query that is a whole name or a whole alias (`searchNames`) now ranks first, before running-app order and usage. Everything else keeps the current order: usage first within each match group.

- `LaunchaSearch.ranksBefore`: exact match before the tier check.
- With "Rank by apps you use" and running apps higher/lower, typing the full name `safari` now puts Safari above a running "1Password for Safari"; `sfr` still follows the running order. Test updated.
- README: one line on exact matches.

Tests: `swift test --filter LaunchaSearchTests`.