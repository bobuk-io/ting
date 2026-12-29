// The text of Ting itself where a micro-app started: Scratchpad or a field of a Ting window. Ting does
// not press ⌘C and ⌘V in its own windows: it reads the selection of this editor and puts the text back
// into the same place, or into nothing.
import AppKit
import BobukUI

/// Taken at the start, before a panel of the flow takes the keyboard. Any change of the text, of the
/// field or of the window's visibility after that ends it for good: its range may mean other text.
@MainActor
final class MicroAppLocalEditor {
    /// Posted with a window as the object when its owner hides it, also when it is ordered out later
    /// (a full-screen window) or was never on screen.
    static let windowWillHide = Notification.Name("io.bobuk.ting.window-will-hide")

    enum Problem: Equatable {
        case secure, severalSelections, edited, hidden, gone, readOnly, refused

        /// `outcome` is what Ting did not do: "read nothing", "inserted nothing".
        func error(_ outcome: String) -> MicroAppInputError {
            let reason = switch self {
            case .secure: "A password field holds the keyboard (secure input)"
            case .severalSelections: "Several parts of the text are selected"
            case .edited: "The text changed after the start"
            case .hidden: "The window of the text was closed or hidden"
            case .gone: "The text field is no longer in use"
            case .readOnly: "The text can no longer be edited"
            case .refused: "The field did not accept the text"
            }
            return MicroAppInputError(message: "\(reason), so Ting \(outcome).")
        }
    }

    private weak var window: NSWindow?
    private weak var view: NSTextView?
    private weak var storage: NSTextStorage?
    /// The field that uses `view` as its field editor. The fields of a window share one field editor.
    private weak var field: NSTextField?
    private let isFieldEditor: Bool
    private let wasVisible: Bool
    /// What the person selected; a caret has no length. After an insertion, the caret behind it.
    private var range: NSRange
    /// The first problem stays, also when the text or the window looks the same again.
    private var ended: Problem?
    private var isInserting = false
    private var ownEdits = 0
    private nonisolated(unsafe) var observers: [NSObjectProtocol] = []
    private nonisolated(unsafe) var visibility: NSKeyValueObservation?

    /// The editor with the keyboard in Ting; nil when there is no text the person can edit.
    static func focused() -> MicroAppLocalEditor? {
        guard let window = focusedWindow, let view = window.firstResponder as? NSTextView, let storage = view.textStorage else { return nil }
        let field = view.isFieldEditor ? view.delegate as? NSTextField : nil
        if view.isFieldEditor {
            guard let field, field.isEditable, field.isEnabled else { return nil }
        }
        guard view.isEditable else { return nil }
        return MicroAppLocalEditor(window: window, view: view, storage: storage, field: field)
    }

    /// A panel of Ting (the menu, launcha, the flow) can have the keyboard at the start. It never
    /// becomes the main window, so that is still the window the person worked in.
    private static var focusedWindow: NSWindow? {
        if let key = NSApp.keyWindow, !(key is BobukPanel) { return key }
        return NSApp.mainWindow.flatMap { $0 is BobukPanel ? nil : $0 }
    }

    private init(window: NSWindow, view: NSTextView, storage: NSTextStorage, field: NSTextField?) {
        self.window = window
        self.view = view
        self.storage = storage
        self.field = field
        isFieldEditor = field != nil
        wasVisible = window.isVisible
        range = view.selectedRange()
        if field is NSSecureTextField || field?.cell is NSSecureTextFieldCell {
            ended = .secure
            return
        }
        if view.selectedRanges.count > 1 { ended = .severalSelections }
        observe(NSTextStorage.didProcessEditingNotification, of: storage) { $0.textChanged() }
        for name in [NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification, Self.windowWillHide] {
            observe(name, of: window) { $0.end(.hidden) }
        }
        observe(NSApplication.didHideNotification, of: NSApp) { $0.end(.hidden) }
        if let field { observe(NSControl.textDidEndEditingNotification, of: field) { $0.end(.gone) } }
        visibility = window.observe(\.isVisible, options: [.new]) { [weak self] _, change in
            guard change.newValue == false else { return }
            MainActor.assumeIsolated { self?.end(.hidden) }
        }
    }

    deinit {
        visibility?.invalidate()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    private func observe(_ name: Notification.Name, of object: AnyObject, _ handle: @escaping @MainActor (MicroAppLocalEditor) -> Void) {
        // No queue: the change is known at once, before anything reads or inserts.
        observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { if let self { handle(self) } }
        })
    }

    private func end(_ problem: Problem) {
        if ended == nil { ended = problem }
    }

    private func textChanged() {
        guard storage?.editedMask.contains(.editedCharacters) == true else { return }
        if isInserting { ownEdits += 1 } else { end(.edited) }
    }

    /// The text view and its storage while they are still those of the start.
    private func current(_ outcome: String) throws -> (NSTextView, NSTextStorage) {
        if let ended { throw ended.error(outcome) }
        guard let window, let view, let storage, view.window === window, view.textStorage === storage,
              !view.isHiddenOrHasHiddenAncestor else { throw Problem.gone.error(outcome) }
        guard window.isVisible || !wasVisible else { throw Problem.hidden.error(outcome) }
        if isFieldEditor {
            guard let field, field.window === window, field.currentEditor() === view, view.delegate === field else {
                throw Problem.gone.error(outcome)
            }
            guard field.isEditable, field.isEnabled else { throw Problem.readOnly.error(outcome) }
        }
        guard view.isEditable else { throw Problem.readOnly.error(outcome) }
        // Marked text: an input method is in the middle of a word.
        guard !view.hasMarkedText(), NSMaxRange(range) <= storage.length else { throw Problem.edited.error(outcome) }
        return (view, storage)
    }

    /// The selected text; empty for a caret.
    func selectedText() throws -> String {
        let (_, storage) = try current("read nothing")
        return (storage.string as NSString).substring(with: range)
    }

    /// Replaces the selection with `text` as ⌘V does, as one undo step. The next text goes behind it.
    func insert(_ text: String) throws {
        let (view, storage) = try current("inserted nothing")
        let before = view.selectedRanges
        view.breakUndoCoalescing()
        // Also gives `typingAttributes` the look of the text at the range.
        view.setSelectedRange(range)
        guard view.shouldChangeText(in: range, replacementString: text), ended == nil else {
            if ended == nil { view.selectedRanges = before }
            throw (ended ?? Problem.refused).error("inserted nothing")
        }
        ownEdits = 0
        isInserting = true
        storage.replaceCharacters(in: range, with: NSAttributedString(string: text, attributes: view.typingAttributes))
        view.didChangeText()
        isInserting = false
        view.breakUndoCoalescing()
        // The field changed the text once more (a formatter): the place of a next text is unknown.
        guard ownEdits == 1 else { return end(.edited) }
        range = NSRange(location: range.location + (text as NSString).length, length: 0)
        view.setSelectedRange(range)
        view.scrollRangeToVisible(range)
    }
}

extension MicroAppLocalEditor: Equatable {
    nonisolated static func == (a: MicroAppLocalEditor, b: MicroAppLocalEditor) -> Bool { a === b }
}
