/// What selecta, launcha and Settings show of each built-in action, and where each one is offered.
/// Pure values, so tests cover them without the UI. No `default`: a new action needs its own texts.
extension BuiltinAction {
    /// Every action a binding can hold, in the order of the "+" menu and the binding picker.
    public static let bindingChoices = allCases.filter { $0 != .gallery }

    /// The actions launcha lists with this config. A binding to a disabled one stays: it says how to turn it on.
    public static func launchaChoices(in config: Config) -> [BuiltinAction] {
        allCases.filter { action in
            switch action {
            case .launcha: false
            case .clipbawd: config.clipbawd.enabled
            case .lingva: config.lingva.enabled
            case .schedule, .chatta, .chattaWithoutHistory, .emojja, .scratchpad, .poppa, .windows, .gallery: true
            }
        }
    }

    /// The label of a new binding. It says what the action does where the title is only a product name.
    public var defaultBindingLabel: String {
        switch self {
        case .launcha: "Search"
        case .clipbawd: "Clipboard history"
        case .emojja: "Emoji"
        case .lingva: "Translate"
        case .poppa: "Confetti"
        case .schedule, .chatta, .chattaWithoutHistory, .scratchpad, .windows, .gallery: title
        }
    }

    /// The SF Symbol of the action, everywhere in Ting.
    public var symbol: String {
        switch self {
        case .launcha: "magnifyingglass"
        case .clipbawd: "list.clipboard"
        case .schedule: "calendar"
        case .chatta: "sparkles"
        case .chattaWithoutHistory: "eye.slash"
        case .emojja: "face.smiling"
        case .lingva: "character.bubble"
        case .scratchpad: "note.text"
        case .windows: "macwindow.on.rectangle"
        case .poppa: "party.popper"
        case .gallery: "square.stack.3d.up"
        }
    }

    /// The slot of the action's global shortcut; nil when it cannot have one.
    public var launcherHotkey: LauncherHotkey? {
        switch self {
        case .launcha: .launcha
        case .clipbawd: .clipbawd
        case .schedule: .schedule
        case .chatta: .chatta
        case .chattaWithoutHistory: .chattaWithoutHistory
        case .emojja: .emojja
        case .lingva: .lingva
        case .scratchpad: .scratchpad
        case .windows: .windowSwitch
        case .poppa: .poppa
        case .gallery: nil
        }
    }
}

// MARK: - In launcha

// launcha never lists itself, so the `.launcha` texts below only keep the switches complete.
extension BuiltinAction {
    public var candidate: LaunchaCandidate {
        let id = "ting:" + rawValue
        return LaunchaCandidate(id: id, name: title, target: .url(id), searchNames: searchNames)
    }

    /// What else finds the action in launcha besides its title.
    private var searchNames: [String] {
        switch self {
        case .launcha: []
        case .clipbawd: ["clipboard history", "clipboard", "pasteboard"]
        case .schedule: ["calendar", "events", "agenda", "availability", "daily plan", "today"]
        case .chatta: ["chat", "agent", "ai"]
        case .chattaWithoutHistory: ["private chat", "temporary chat", "incognito chat", "chat without history"]
        case .emojja: ["emoji", "symbols", "smiley", "characters"]
        case .lingva: ["translate", "translator", "translation", "dictionary"]
        case .scratchpad: ["notes", "quick note", "text editor", "memo"]
        case .poppa: ["confetti", "party popper", "celebrate"]
        case .windows: ["windows", "open windows", "window list"]
        case .gallery: ["micro-app gallery", "browse gallery", "install micro-apps"]
        }
    }

    /// The second line of the row.
    public var detail: String {
        switch self {
        case .launcha: ""
        case .clipbawd: "Clipboard history"
        case .schedule: "Calendar and upcoming events"
        case .chatta: "AI agent chat"
        case .chattaWithoutHistory: "AI agent chat that Ting does not save"
        case .emojja: "Emoji and symbols"
        case .lingva: "Translate while you type"
        case .scratchpad: "Quick notes"
        case .poppa: "Confetti"
        case .windows: "Search and switch open windows"
        case .gallery: "Browse and install micro-apps"
        }
    }

    /// What Return does to the row.
    public var returnAction: LaunchaReturnAction {
        switch self {
        case .launcha: .init(.open, "launcha")
        case .clipbawd: .init(.open, "clipboard history")
        case .schedule: .init(.open, "upcoming calendar events and availability")
        case .chatta: .init(.open, "Chatta agent chat")
        case .chattaWithoutHistory: .init(.open, "an agent chat that Ting does not save")
        case .emojja: .init(.open, "the emoji and symbols picker")
        case .lingva: .init(.open, "the translator")
        case .scratchpad: .init(.open, "your notes")
        case .poppa: .init(.fire, "confetti over the screen")
        case .windows: .init(.open, "the list of open windows to switch to")
        case .gallery: .init(.open, "the list of micro-apps you can install")
        }
    }

    /// The tooltip of the row.
    public var help: String {
        switch self {
        case .launcha: "Open launcha"
        case .clipbawd: "Open Clipbawd clipboard history"
        case .schedule: "Open My Schedule calendar"
        case .chatta: "Open Chatta agent chat"
        case .chattaWithoutHistory: "Open an agent chat that Ting does not save"
        case .emojja: "Open Emojja emoji and symbols"
        case .lingva: "Open Lingva translator"
        case .scratchpad: "Open Scratchpad notes"
        case .poppa: "Fire Poppa confetti"
        case .windows: "Open Switch Window"
        case .gallery: "Open the App Gallery"
        }
    }

    /// The row as VoiceOver reads it.
    public var accessibilityLabel: String {
        switch self {
        case .launcha: "launcha"
        case .clipbawd: "Clipbawd, clipboard history"
        case .schedule: "My Schedule, calendar events and availability"
        case .chatta: "Chatta, AI agent chat"
        case .chattaWithoutHistory: "Chatta Without History, AI agent chat that is not saved"
        case .emojja: "Emojja, emoji and symbols"
        case .lingva: "Lingva, translator"
        case .scratchpad: "Scratchpad, quick notes"
        case .poppa: "Poppa, confetti"
        case .windows: "Switch Window, open windows"
        case .gallery: "App Gallery, micro-apps to install"
        }
    }
}
