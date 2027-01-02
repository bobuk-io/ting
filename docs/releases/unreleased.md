# Unreleased

Notes for the next Ting release. The release Ticket moves them into `docs/releases/v<version>.md`.

## New

- **Two microphone tools in the Micro-app Gallery.** Type `App Gallery` in launcha and search for `microphone`. **Toggle Microphone** mutes or unmutes the default macOS input once and checks the result. **Microphone Status** only reads the state: 🟢 unmuted, 🔴 muted, `?` unavailable. Install either or both.
- **An optional menu bar indicator.** The [Gallery guide](https://github.com/bobuk-io/ting/blob/main/docs/micro-apps/gallery/README.md#microphone-menu-bar-indicator) has a Widga block that shows Microphone Status. It can lag behind a change, and a click opens its menu, not the toggle.

Both tools need Xcode or Command Line Tools and an input with a writable main mute switch. They do not record, change gain or control the mute button of a meeting app. Unmuting can make you audible to apps that already use the input. They were tested with a simulated microphone only, so try them outside a call first.

Thanks to [@Disconnecter](https://github.com/Disconnecter) (#162) for both tools and the indicator.
