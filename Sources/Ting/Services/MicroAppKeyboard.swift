// Sends key presses and pasted text to the app where a micro-app started, and copies its selection
// when Accessibility does not give it. Needs the Accessibility permission. Text for an editor of Ting
// itself goes in directly, without keys, the clipboard or the permission.
import AppKit
import Carbon
import CoreGraphics
import TingCore
import BobukSystem

@MainActor
protocol MicroAppKeyboardSending: AnyObject {
    /// Sends `action` to `target`, which must still be the app in front.
    func send(_ action: MicroAppKeyboardAction, to target: MicroAppTarget?) async throws
    /// Pastes `text` into `target` while a Ting panel keeps the keyboard, and puts the clipboard back.
    func pasteKeepingPanel(_ text: String, in target: MicroAppTarget?) async throws
    /// Throws while a password field holds the keyboard; asked before Ting reads its own text.
    func checkSecureInput(_ outcome: String) throws
}

extension MicroAppKeyboardSending {
    func pasteKeepingPanel(_ text: String, in target: MicroAppTarget?) async throws {
        try await send(.paste(text, keepOnClipboard: false), to: target)
    }

    func checkSecureInput(_ outcome: String) throws {}
}

/// Whether macOS lets Ting post keys to the keyboard focus, and so to any app.
///
/// With a Choose Apps grant (Privacy & Security › System & App Protection Override, macOS 27.3)
/// `AXIsProcessTrusted()` is true and this is false: macOS drops keys posted to the keyboard focus
/// without an error, and passes keys sent to the process of a chosen app (#160).
///
/// Nothing here tells in advance that one app is refused. macOS 27.3 can be asked about one app
/// (`kAXTrustedCheckOptionTargetBundleIdentifier`, not in the macOS 26 SDK), but other developers
/// measured that without a prompt it says no both for an app that was not chosen and for a chosen
/// one set to Ask First, which the person may still allow. So Ting does not stop on that answer, and
/// a clipboard that does not change proves nothing either.
enum EventPostingPermission {
    /// Never prompts. Ask only while Ting is trusted: macOS can keep the first answer for as long as Ting runs.
    static var reachesKeyboardFocus: Bool { CGPreflightPostEventAccess() }
}

/// What the keyboard reads from macOS and posts to it; tests replace it and post nothing.
@MainActor
struct MicroAppKeyboardSystem {
    var isTrusted: () -> Bool = { AccessibilityPermission.isTrusted }
    /// `false`: macOS drops keys sent to the keyboard focus, so they go to the target's process.
    var mayPostToFocus: () -> Bool = { EventPostingPermission.reachesKeyboardFocus }
    var isSecureInput: () -> Bool = { IsSecureEventInputEnabled() }
    var frontmostPID: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    var hasKeyWindow: () -> Bool = { NSApp.keyWindow != nil }
    /// Presses and releases a key; `pid` sends it to that process instead of the keyboard focus.
    var post: (_ keyCode: UInt16, _ flags: CGEventFlags, _ pid: pid_t?) -> Void = { keyCode, flags, pid in
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else { continue }
            event.flags = flags
            if let pid { event.postToPid(pid) } else { event.post(tap: .cghidEventTap) }
        }
    }
}

@MainActor
final class MicroAppKeyboard: MicroAppKeyboardSending {
    /// The app reads the clipboard when it handles ⌘V; the old clipboard comes back after this.
    static let pasteSettle: TimeInterval = 0.4
    /// The longest wait for ⌘C to fill the clipboard.
    static let copyWait: TimeInterval = 0.5
    /// The pause between two key presses of a `keys` step.
    static let keyPause: TimeInterval = 0.03
    /// The pause after the last key press, so the app is ready for the next step (a new tab
    /// focuses its address bar, a dialog opens).
    static let keySettle: TimeInterval = 0.15

    private let pasteboard: NSPasteboard
    private let gate: AppReplacementGate
    private let system: MicroAppKeyboardSystem

    init(pasteboard: NSPasteboard = .general, gate: AppReplacementGate = .shared, system: MicroAppKeyboardSystem? = nil) {
        self.pasteboard = pasteboard
        self.gate = gate
        self.system = system ?? MicroAppKeyboardSystem()
    }

    func send(_ action: MicroAppKeyboardAction, to target: MicroAppTarget?) async throws {
        // Only text: key presses never go to Ting, `ready` refuses them.
        if let target, let editor = target.editor, case .paste(let text, _) = action {
            return try insert(text, into: editor, of: target)
        }
        let pid = route(to: try await ready(target))
        switch action {
        case .keys(let keys):
            for (index, key) in keys.enumerated() {
                if index > 0 { try await Task.sleep(nanoseconds: UInt64(Self.keyPause * 1_000_000_000)) }
                try post(key, to: pid)
            }
            try await Task.sleep(nanoseconds: UInt64(Self.keySettle * 1_000_000_000))
        case .paste(let text, let keep):
            try await paste(text, keep: keep, pid: pid)
        }
    }

    /// The text goes to the editor of the start and to no other one. The clipboard stays as it is: with
    /// `keepOnClipboard` the flow has put the text there already.
    private func insert(_ text: String, into editor: MicroAppLocalEditor, of target: MicroAppTarget) throws {
        try checkSecureInput("inserted nothing")
        guard system.frontmostPID() == target.pid else {
            throw MicroAppInputError(message: "\(target.name) is no longer in front, so it inserted nothing.")
        }
        try editor.insert(text)
    }

    func checkSecureInput(_ outcome: String) throws {
        if system.isSecureInput() { throw MicroAppLocalEditor.Problem.secure.error(outcome) }
    }

    /// ⌘V goes straight to `target`'s process instead of the keyboard focus, so a Ting panel can stay
    /// open with the keyboard: Ting's panels never activate Ting, and the app hands ⌘V to its own
    /// focused window.
    func pasteKeepingPanel(_ text: String, in target: MicroAppTarget?) async throws {
        guard let target, target.pid != ProcessInfo.processInfo.processIdentifier else {
            throw MicroAppInputError(message: "Ting was in front when Emojja opened, so there is no app to paste into.")
        }
        try requireAccess()
        try await gate.settle()
        guard system.frontmostPID() == target.pid else {
            throw MicroAppInputError(message: "\(target.name) is no longer in front, so Ting sent nothing to it.")
        }
        try await paste(text, keep: false, pid: target.pid)
    }

    /// `pid` sends ⌘V to that process; nil to the keyboard focus.
    private func paste(_ text: String, keep: Bool, pid: pid_t?) async throws {
        // Before the clipboard changes: a paste that cannot happen leaves it alone.
        try gate.require(MicroAppInputError.restartRequired)
        let saved = keep ? nil : MicroAppPasteboardSnapshot(pasteboard)
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Clipboard managers leave out text that Ting puts back right away.
        if !keep { item.setData(Data(), forType: MicroAppPasteboardSnapshot.transient) }
        pasteboard.writeObjects([item])
        let ours = pasteboard.changeCount
        do {
            try post(.combo(keyCode: KeyCodes.ansi["v"]!, modifiers: .command), to: pid)
        } catch {
            saved?.restore(to: pasteboard)
            throw error
        }
        guard let saved else { return }
        try? await Task.sleep(nanoseconds: UInt64(Self.pasteSettle * 1_000_000_000))
        // Something else copied in the meantime: that stays.
        if pasteboard.changeCount == ours { saved.restore(to: pasteboard) }
    }

    /// Presses ⌘V in `target` to paste what is on the clipboard now (a clipbawd item).
    func pressPaste(in target: MicroAppTarget?) async throws {
        let pid = route(to: try await ready(target))
        try post(.combo(keyCode: KeyCodes.ansi["v"]!, modifiers: .command), to: pid)
    }

    /// The selected text of `target` by ⌘C, with the clipboard put back; `nil` when nothing was copied.
    /// clipbawd does not record this copy.
    func copySelection(from target: MicroAppTarget) async -> String? {
        guard let ready = try? await ready(target) else { return nil }
        let pid = route(to: ready)
        ClipboardQuiet.begin()
        defer { ClipboardQuiet.end() }
        let saved = MicroAppPasteboardSnapshot(pasteboard)
        let before = pasteboard.changeCount
        guard (try? post(.combo(keyCode: KeyCodes.ansi["c"]!, modifiers: .command), to: pid)) != nil else { return nil }
        var text: String?
        let deadline = Date().addingTimeInterval(Self.copyWait)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: 20_000_000)
            guard pasteboard.changeCount != before else { continue }
            // The app clears the clipboard first, then writes it.
            try? await Task.sleep(nanoseconds: 30_000_000)
            text = pasteboard.string(forType: .string)
            break
        }
        if pasteboard.changeCount != before { saved.restore(to: pasteboard) }
        return text
    }

    /// Waits until `target` is in front with the keyboard: Ting's panels are gone. Throws when it
    /// is not, when Ting may not send keys or when a password field holds the keyboard.
    private func ready(_ target: MicroAppTarget?) async throws -> MicroAppTarget {
        guard let target, target.pid != ProcessInfo.processInfo.processIdentifier else {
            throw MicroAppInputError(message: "Ting was in front, so there is no app to send to.")
        }
        try requireAccess()
        try await gate.settle()
        // Ting's panels never activate Ting: once they are closed, the keyboard is back with the app.
        let deadline = Date().addingTimeInterval(1)
        while Date() < deadline {
            if !system.hasKeyWindow(), system.frontmostPID() == target.pid { return target }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        guard system.frontmostPID() == target.pid else {
            throw MicroAppInputError(message: "\(target.name) is no longer in front, so Ting sent nothing to it.")
        }
        return target
    }

    /// Where the keys for `target` go: nil is the keyboard focus, which `target` has now; its
    /// process when macOS lets Ting send keys only to chosen apps.
    private func route(to target: MicroAppTarget) -> pid_t? {
        system.mayPostToFocus() ? nil : target.pid
    }

    /// Ting may send keys now: it was not replaced, has the permission and no password field is active.
    private func requireAccess() throws {
        try MicroAppAccessibility.require(gate: gate, isTrusted: system.isTrusted())
        try checkSecureInput("sent nothing")
    }

    /// Presses and releases one key with its modifiers. A letter, digit or sign is the key that
    /// types it in the ASCII-capable layout, so `cmd+s` is Save in Dvorak too. `pid` sends it to that
    /// process instead of the keyboard focus. Every key checks first that Ting was not replaced:
    /// macOS drops the events of a replaced Ting without an error (#137).
    private func post(_ key: Hotkey, to pid: pid_t?) throws {
        try gate.require(MicroAppInputError.restartRequired)
        guard case .combo(var keyCode, let modifiers) = key else { return }
        if let name = KeyCodes.name(for: keyCode), name.count == 1, let local = KeyTranslator.keyCode(forLatin: name) { keyCode = local }
        var flags = CGEventFlags()
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        system.post(keyCode, flags, pid)
    }
}

/// Every item of the clipboard with the data of each of its types, to put back later.
struct MicroAppPasteboardSnapshot {
    static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    let items: [[(NSPasteboard.PasteboardType, Data)]]

    init(_ pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let objects = items.map { entries -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in entries { item.setData(data, forType: type) }
            return item
        }
        // The old content is in the clipboard managers' history already.
        objects.first?.setData(Data(), forType: Self.transient)
        pasteboard.writeObjects(objects)
    }
}
