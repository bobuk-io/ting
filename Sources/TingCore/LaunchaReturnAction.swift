// What Return does to a launcha result. The row, the footer, the actions menu and the accessibility
// texts all read this one description, so they never name different actions.
import Foundation

public struct LaunchaReturnAction: Equatable, Sendable {
    public enum Verb: String, CaseIterable, Sendable {
        case open, run, switchTo, copy, toggle, showError, fire

        /// The words of the row, the footer (in lowercase) and the menu.
        public var title: String {
            switch self {
            case .open: "Open"
            case .run: "Run"
            case .switchTo: "Switch to"
            case .copy: "Copy"
            case .toggle: "Toggle"
            case .showError: "Show error"
            case .fire: "Fire"
            }
        }

        /// How a sentence about the action starts: "open the app", "Opens the app".
        var command: String { self == .showError ? "show" : title.lowercased() }
        var statement: String {
            switch self {
            case .open: "Opens"
            case .run: "Runs"
            case .switchTo: "Switches to"
            case .copy: "Copies"
            case .toggle: "Toggles"
            case .showError: "Shows"
            case .fire: "Fires"
            }
        }
    }

    public static let keys = "↩"

    public let verb: Verb
    /// What the verb acts on, as it follows it in a sentence: `the file with its usual app`.
    public let object: String

    public init(_ verb: Verb, _ object: String) {
        self.verb = verb
        self.object = object
    }

    public var title: String { verb.title }
    /// The footer word.
    public var label: String { title.lowercased() }
    /// `open the app`: the tooltip and the spoken text of the footer and the menu.
    public var spoken: String { "\(verb.command) \(object)" }
    /// `Opens the app`: the accessibility hint of the row.
    public var statement: String { "\(verb.statement) \(object)" }

    /// The accessibility help of launcha's search field. It names only the keys that do something now.
    public static func searchHelp(_ action: LaunchaReturnAction?, canReveal: Bool) -> String {
        guard let action else { return "No result is selected. Escape closes launcha." }
        let statement = action.statement
        return "Up and down arrows choose a result. Return \(statement.prefix(1).lowercased())\(statement.dropFirst())."
            + (canReveal ? " Command-Return shows it in Finder." : "") + " Escape closes launcha."
    }
}
