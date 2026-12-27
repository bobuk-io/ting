# Unreleased

Notes for the next Ting release. The release Ticket moves them into `docs/releases/v<version>.md`.

## Fixed

- **My Schedule no longer crashes in a window resize loop** that could happen on macOS 27.3. Thanks to [@pavel-alay](https://github.com/pavel-alay) (#145).
- **Chatta stays out of Split View.** When Chatta floated over a full-screen app and you added a second window in Split View, macOS could give Chatta the tile of that app. Chatta still floats over full-screen apps, but it is no longer a tile, and it no longer goes full screen itself. Thanks to [@kdimtriCP](https://github.com/kdimtriCP) (#143, #144).
