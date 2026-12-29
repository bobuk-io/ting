/// How Settings › Bindings presents the built-in panels. Pure values, so tests cover them without the UI.
extension TingPanel {
    /// Every panel, in the order of the "+" menu and the panel picker.
    /// Not `allCases`: that is the declaration order. A test keeps the two equal as sets.
    public static let bindingChoices: [TingPanel] = [
        .clipbawd, .schedule, .chatta, .chattaWithoutHistory, .emojja,
        .lingva, .scratchpad, .poppa, .windows, .launcha,
    ]

    /// The label of a new binding. It says what the panel does where the title is only a product name.
    public var defaultBindingLabel: String {
        switch self {
        case .launcha: "Search"
        case .clipbawd: "Clipboard history"
        case .emojja: "Emoji"
        case .lingva: "Translate"
        case .poppa: "Confetti"
        case .schedule, .chatta, .chattaWithoutHistory, .scratchpad, .windows: title
        }
    }

    /// The SF Symbol of the panel, everywhere in Ting.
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
        }
    }
}
