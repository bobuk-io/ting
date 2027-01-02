import Foundation

/// A person who contributed to Ting on GitHub, shown in About Ting.
public struct Contributor: Equatable, Sendable {
    /// The name on their GitHub profile.
    public var name: String
    public var login: String
    public var contributions: String

    public init(name: String, login: String, contributions: String) {
        self.name = name
        self.login = login
        self.contributions = contributions
    }

    public var profileURL: URL { URL(string: "https://github.com/\(login)")! }
}

/// The contributors in `CONTRIBUTORS.md`, in the same order; a test keeps the two in step.
public enum Contributors {
    public static let all: [Contributor] = [
        Contributor(name: "Grigory Bakunov", login: "bobuk", contributions: "Author and maintainer"),
        // Poppa is pull request #122, overlapping Poppa bursts #125; the clickable micro-app running toast is #119;
        // the ⌘K menu at the gear and the fitted launcha window are #128; Lingva is #129; hotkeys of missing micro-apps switched off are #130;
        // the launcha search kept after closing is #132; final micro-app toasts and notify-only banners are #136;
        // the expression as the source of a calculation is #138; the panel actions list that closes at once is #135;
        // fixed padding and the window header in Scratchpad are #140; the redesigned My Schedule is #145,
        // its steady layout and the whole day in Day and Week are #146; a repeating event on its own date in Calendar is #149,
        // the caret on an empty line in Scratchpad is #150, no lost typing and no needless "other version" files there #151,
        // `choose` rows that keep their height when selected are #155,
        // the list keys and aligned wrapped lines in Scratchpad #156, My Schedule moved with the mouse and window hotkeys #159.
        Contributor(name: "Pavel Alay", login: "pavel-alay",
                    contributions: "launcha files, folder access, iCloud Drive, ignored files, System Settings panes, micro-app hotkeys, AI effort, Emojja, terminal output, clickable footer hints, the My Schedule hotkey, resizable My Schedule, Poppa and overlapping bursts, clickable micro-app running toast, ⌘K menus at the gear, the fitted launcha window, the Lingva translator, hotkeys of missing micro-apps switched off, the launcha search kept after closing, how long final micro-app toasts stay, with banners only from notify steps, the expression as the source of a calculation in Clipbawd, the panel actions list that closes at once and stays on the screen, fixed padding and the window header in Scratchpad, My Schedule with a Schedule list, a day grid and event details, a steady My Schedule layout with the whole day in Day and Week, a repeating event that opens in Calendar on its own date, the caret on an empty line in Scratchpad as tall as on other lines, no lost typing and no needless \"other version\" files in Scratchpad, choose rows that keep their height when selected, list keys and aligned wrapped lines in Scratchpad, My Schedule moved with the mouse and window hotkeys, calendar ideas for My Schedule from ting-ext"),
        // Pull requests #1, #2, #4, #115 and #116.
        Contributor(name: "Андрей", login: "lost-illusion",
                    contributions: "Clipboard history (Clipbawd), the launcha converter, links in micro-app results, Chatta over an OpenAI-compatible API, local models in Configure Ting"),
        // The microphone tools are pull request #162.
        Contributor(name: "Serhiy Zabolotnyy", login: "Disconnecter", contributions: "Window management, My Schedule, Micro-app Gallery, Calendar capture, Add Reminder, Toggle Microphone and Microphone Status in the Micro-app Gallery"),
        Contributor(name: "Aleksei Gurianov", login: "Guria", contributions: "Reopening windows of running apps"),
        Contributor(name: "Igor Kozlov", login: "i-kozlov", contributions: "Clipbawd image file previews, agterm window sizes"),
        Contributor(name: "Taras Martyniuk", login: "taras-mrtn", contributions: "⌘, opens Settings from the launchers"),
        Contributor(name: "avonar", login: "avonar", contributions: "Repair after wake, diagnostic logs, ⇧↩ in Chatta, Shortcuts in launcha, panels on the active Space"),
        Contributor(name: "Andrey Oskin", login: "mjh-sakh", contributions: "The leader menu across Spaces"),
        Contributor(name: "daoktar", login: "daoktar", contributions: "Micro-app icons"),
        Contributor(name: "Dmitrii Kurunov", login: "kdimtriCP", contributions: "Images pasted into Chatta, Chatta out of Split View tiles"),
        Contributor(name: "Alex", login: "dreamw0rk", contributions: "Custom meeting servers and TrueConf"),
        Contributor(name: "lmn451", login: "lmn451", contributions: "Respect Stage Manager, Toggle macOS Theme, launcha responsive during Spotlight startup"),
        Contributor(name: "Slava Mednikov", login: "GektorGrom", contributions: "Symlinked config files"),
        Contributor(name: "Oleh Lomaka", login: "olomix", contributions: "Two-thirds window commands"),
        // Pull request #117.
        Contributor(name: "DK", login: "Dimentium", contributions: "Widga desktop widgets"),
        Contributor(name: "Quet Zal", login: "quetz", contributions: "One list of built-in actions with icons in Settings › Bindings, built-in actions shared between selecta and launcha, micro-apps that translate with Lingva and reshape JSON into lists to choose from, a console command that lists what a micro-app can call, the default audio devices and the output volume in Widga, JavaScript micro-apps in a separate QuickJS-NG helper"), // Pull requests #147, #148, #152, #153, #157 and #158.
        // Pull request #161.
        Contributor(name: "Alexandr Bakurin", login: "bakurin", contributions: "Keys and pasted text that reach the app you started from with a Choose Apps grant"),
    ]
}
