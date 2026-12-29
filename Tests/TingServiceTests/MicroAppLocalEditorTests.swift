@testable import TingRuntime
import AppKit
import BobukUI
import XCTest
import TingCore
@testable import Ting

/// A micro-app started from Ting's own text (Scratchpad, a field of a Ting window): what it reads and
/// where its text goes. The flow, the reader, the keyboard and the text views are the real ones. No
/// window takes the focus, no key is sent, and a private pasteboard stands in for the clipboard.
@MainActor
final class MicroAppLocalEditorTests: XCTestCase {
    /// Stands in for `NSApp.keyWindow` and `NSApp.mainWindow`: a test never activates Ting.
    @MainActor private enum Focus {
        static var key: NSWindow?
        static var main: NSWindow?
        private static var originals: [(Method, IMP)] = []

        static func install() {
            replace(#selector(getter: NSApplication.keyWindow)) { key }
            replace(#selector(getter: NSApplication.mainWindow)) { main }
        }

        static func uninstall() {
            for (method, original) in originals { imp_removeBlock(method_setImplementation(method, original)) }
            originals = []
            key = nil
            main = nil
        }

        private static func replace(_ selector: Selector, _ value: @escaping @MainActor () -> NSWindow?) {
            let method = class_getInstanceMethod(NSApplication.self, selector)!
            let block: @convention(block) (AnyObject) -> NSWindow? = { _ in MainActor.assumeIsolated { value() } }
            originals.append((method, method_setImplementation(method, imp_implementationWithBlock(block))))
        }
    }

    private final class Refusing: NSObject, NSTextViewDelegate {
        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool { false }
    }

    private let own = MicroAppTarget(pid: ProcessInfo.processInfo.processIdentifier, bundleID: "io.bobuk.ting", name: "Ting", path: nil)
    private let editor = MicroAppTarget(pid: 4242, bundleID: "com.example.Editor", name: "Editor", path: nil)
    private var directory: URL!
    private var pasteboard: NSPasteboard!
    private var flow: MicroAppFlowController!
    private var pad: ScratchpadController!
    private var front: MicroAppTarget?
    /// Ting's own text needs no Accessibility.
    private var trusted = false
    private var secureInput = false
    private var posted: [UInt16] = []
    private var toasts: [(text: String, kind: ToastKind)] = []
    /// The selection that each run got.
    private var received: [String] = []
    /// What happens while the translation runs.
    private var duringRun: () -> Void = {}
    private var windows: [NSWindow] = []

    private let header = "format: ting.microapp/2\ndescription: Test.\ninput: none\n"
    private var translate: String {
        header + "context: [selection]\nsteps:\n  - text: ${context.selection.text}\noutput:\n  to: [app]\n"
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        Focus.install()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ting-local-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        pasteboard = NSPasteboard(name: NSPasteboard.Name("io.bobuk.ting.tests." + UUID().uuidString))
        pasteboard.clearContents()
        pasteboard.setString("old", forType: .string)
        front = own
        let keyboard = MicroAppKeyboard(pasteboard: pasteboard, gate: AppReplacementGate.shared, system: MicroAppKeyboardSystem(
            isTrusted: { true }, isSecureInput: { [unowned self] in secureInput },
            frontmostPID: { [unowned self] in front?.pid }, hasKeyWindow: { false },
            post: { [unowned self] key, _, _ in posted.append(key) }))
        let reader = MicroAppContextReader(copySelection: { await keyboard.copySelection(from: $0) })
        reader.isTrusted = { [unowned self] in trusted }
        reader.selectedText = { _ in nil }
        flow = MicroAppFlowController(approvals: MicroAppApprovalStore(url: directory.appendingPathComponent("approvals.json")),
                                      values: MicroAppValueStore(url: directory.appendingPathComponent("values.json")),
                                      runner: MicroAppRunner(), pasteboard: pasteboard, presentsWindow: false,
                                      contextReader: reader, keyboard: keyboard, frontmost: { [unowned self] in front })
        flow.onToast = { [unowned self] text, kind, _ in toasts.append((text, kind)) }
        fakeTranslation()
        pad = ScratchpadController(url: directory.appendingPathComponent("scratchpad.md"),
                                   theme: ThemeStore(defaults: UserDefaults(suiteName: "io.bobuk.ting.tests." + UUID().uuidString)!,
                                                     defaultAppearance: .dark, appliesToApplication: false),
                                   presentsWindow: false)
    }

    override func tearDown() async throws {
        flow.close()
        if pad.isOpen { pad.close() }
        for window in windows { window.close() }
        windows = []
        Focus.uninstall()
        pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: Helpers

    /// Every run answers «привет», after `duringRun`.
    private func fakeTranslation() {
        flow.execute = { [unowned self] _, _, _, _, context, _ in
            received.append(context[MicroAppContextField(source: .selection, name: "text")!])
            duringRun()
            return .success(MicroAppRunOutput(stdout: "привет"))
        }
    }

    /// The steps of the file run in the real runner, after `duringRun`.
    private func realSteps() {
        flow.execute = { [unowned self] runner, app, values, stdin, context, progress in
            received.append(context[MicroAppContextField(source: .selection, name: "text")!])
            duringRun()
            return await runner.run(app, values: values, stdin: stdin, context: context, progress: progress)
        }
    }

    private func load(_ text: String) {
        let catalog = MicroAppCatalog.load([("translate.yaml", text)], libraries: MicroAppLibraries([]))
        XCTAssertEqual(catalog.issues, [])
        flow.setCatalog(catalog)
    }

    private func wait(_ what: String, line: UInt = #line, until condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), what, line: line)
    }

    private var isApproval: Bool { if case .approval = flow.session.state { true } else { false } }
    private var isResult: Bool { if case .result = flow.session.state { true } else { false } }
    private var errorText: String? {
        if case .result(let content) = flow.session.state, content.isError { content.text } else { nil }
    }
    private var clipboard: String? { pasteboard.string(forType: .string) }

    /// Starts the micro-app, approves it and waits for its end.
    private func run(file: Bool = false, line: UInt = #line, whileApproving: () -> Void = {}) async throws {
        if file { flow.start(file: "translate.yaml") } else { flow.start(id: "translate") }
        if isApproval {
            whileApproving()
            flow.handle(.commandEnter)
        }
        try await wait("the end of the run", line: line) { !flow.isOpen || isResult }
        // The `app` output goes in after the flow has closed.
        for _ in 0..<5 { try await Task.sleep(for: .milliseconds(10)) }
    }

    /// Scratchpad with `text` and the keyboard, `selected` selected (the caret at the end without it).
    @discardableResult
    private func openPad(_ text: String, selecting selected: String? = nil) throws -> ScratchpadTextView {
        try Data(text.utf8).write(to: pad.file.url)
        pad.open()
        let window = try XCTUnwrap(pad.window), view = try XCTUnwrap(pad.page?.textView)
        XCTAssertEqual(view.string, text)
        focus(window)
        XCTAssertTrue(window.makeFirstResponder(view))
        if let selected { view.setSelectedRange((text as NSString).range(of: selected)) }
        return view
    }

    private func focus(_ window: NSWindow) {
        Focus.key = window
        Focus.main = window
    }

    private func window(_ views: NSView...) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: 300, height: 200), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        for view in views { window.contentView?.addSubview(view) }
        windows.append(window)
        return window
    }

    private func field(_ text: String, _ given: NSTextField? = nil) -> NSTextField {
        let field = given ?? NSTextField()
        field.frame = NSRect(x: 0, y: 0, width: 200, height: 22)
        field.stringValue = text
        return field
    }

    @discardableResult
    private func edit(_ field: NSTextField, selecting selected: String) throws -> NSTextView {
        let window = try XCTUnwrap(field.window)
        XCTAssertTrue(window.makeFirstResponder(field))
        let view = try XCTUnwrap(field.currentEditor() as? NSTextView)
        view.setSelectedRange((field.stringValue as NSString).range(of: selected))
        return view
    }

    // MARK: Selection and output

    func testATranslationReplacesTheSelectionInScratchpad() async throws {
        trusted = true
        let view = try openPad("До hello после", selecting: "hello")
        load(translate)
        try await run()
        XCTAssertEqual(received, ["hello"])
        XCTAssertEqual(view.string, "До привет после")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 9, length: 0), "the caret is after the new text, as after ⌘V")
        XCTAssertEqual(pad.file.text, "До привет после", "Scratchpad saves the change")
        XCTAssertTrue(pad.file.hasUnsavedText)
        XCTAssertEqual(clipboard, "old")
        XCTAssertEqual(toasts.map(\.text), [])
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "До hello после")
        XCTAssertEqual(pad.file.text, "До hello после")
        view.undoManager?.redo()
        XCTAssertEqual(view.string, "До привет после")
        XCTAssertEqual(posted, [])
    }

    func testTheOutputIsAnUndoStepOfItsOwn() async throws {
        let view = try openPad("")
        view.insertText("typed ", replacementRange: NSRange(location: NSNotFound, length: 0))
        load(translate)
        try await run()
        XCTAssertEqual(view.string, "typed привет")
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "typed ")
    }

    /// A menu of Ting holds the keyboard at the start, then the approval panel and the flow panel do.
    func testBothStartsTakeTheEditorBehindTingsPanelsBeforeAnApproval() async throws {
        let view = try openPad("До hello после", selecting: "hello")
        load(translate)
        for file in [true, false] {
            let menu = BobukPanel(contentRect: .zero, kind: .launcher)
            Focus.key = menu
            try await run(file: file) {
                XCTAssertTrue(file, "approved once")
                Focus.key = flow.flowPanel
            }
            XCTAssertEqual(view.string, "До привет после", "file: \(file)")
            view.undoManager?.undo()
            view.setSelectedRange(("До hello после" as NSString).range(of: "hello"))
        }
        XCTAssertEqual(received, ["hello", "hello"])
    }

    func testAFieldKeepsItsTextAroundTheOutputAndAnotherEditorStays() async throws {
        let view = try openPad("hello", selecting: "hello")
        let first = field("a hello b"), second = field("hello")
        let window = window(first, second)
        focus(window)
        let fieldEditor = try edit(first, selecting: "hello")
        load(translate)
        // The person goes on in Scratchpad: the text still goes to the field.
        duringRun = { [unowned self] in focus(pad.window!) }
        try await run()
        XCTAssertEqual(received, ["hello"])
        XCTAssertEqual(first.stringValue, "a привет b")
        XCTAssertEqual(second.stringValue, "hello")
        XCTAssertEqual(view.string, "hello")
        fieldEditor.undoManager?.undo()
        XCTAssertEqual(first.stringValue, "a hello b")
    }

    func testRangesCountUnicodeAsAppKitDoes() async throws {
        let text = "👨‍👩‍👧 e\u{301} 𝒳 после"
        load(translate)
        let view = try openPad(text, selecting: "e\u{301} 𝒳")
        try await run()
        XCTAssertEqual(received, ["e\u{301} 𝒳"])
        XCTAssertEqual(view.string, "👨‍👩‍👧 привет после")
    }

    func testACaretGetsTheTextWithoutReplacingAnything() async throws {
        let view = try openPad("До после")
        view.setSelectedRange(NSRange(location: 3, length: 0))
        load(translate)
        try await run()
        XCTAssertEqual(received, [""], "nothing selected is an empty selection, not a copied line")
        XCTAssertEqual(view.string, "До приветпосле")
    }

    func testPasteStepsAndTheOutputFollowEachOther() async throws {
        let view = try openPad("[hello]", selecting: "hello")
        realSteps()
        load(header + "context: [selection]\nsteps:\n  - paste: <${context.selection.text}>\n  - paste: 👋\n  - text: end\noutput:\n  to: [app]\n")
        let count = pasteboard.changeCount
        try await run()
        XCTAssertEqual(view.string, "[<hello>👋end]")
        XCTAssertEqual(pasteboard.changeCount, count, "the clipboard is not used")
        XCTAssertEqual(posted, [])
    }

    func testTheClipboardOutputStaysAsItWas() async throws {
        let view = try openPad("hello", selecting: "hello")
        load(translate.replacingOccurrences(of: "[app]", with: "[clipboard]"))
        try await run()
        XCTAssertEqual(view.string, "hello")
        XCTAssertEqual(clipboard, "привет")
        XCTAssertEqual(toasts.map(\.text), ["Copied"])

        load(translate.replacingOccurrences(of: "[app]", with: "[clipboard, app]"))
        try await run()
        XCTAssertEqual(view.string, "привет")
        XCTAssertEqual(clipboard, "привет")
        XCTAssertEqual(toasts.map(\.text), ["Copied", "Copied"])
    }

    func testTheSelectionIsReadOnlyWhenTheFileAsks() async throws {
        let view = try openPad("hello", selecting: "hello")
        load(header + "steps:\n  - text: x\noutput:\n  to: [app]\n")
        try await run()
        XCTAssertEqual(received, [""])
        XCTAssertEqual(view.string, "привет")
    }

    // MARK: Stale editors

    /// Runs with `change` in the middle: no editor gets the text, and it waits on the clipboard.
    private func assertNotInserted(_ what: String, line: UInt = #line, texts: @escaping () -> [String], _ change: @escaping () -> Void) async throws {
        toasts = []
        var after: [String] = []
        duringRun = { change(); after = texts() }
        pasteboard.clearContents()
        pasteboard.setString("old", forType: .string)
        try await run(line: line)
        XCTAssertFalse(after.isEmpty, what, line: line)
        XCTAssertEqual(texts(), after, what, line: line)
        XCTAssertFalse(after.contains { $0.contains("привет") }, what, line: line)
        XCTAssertEqual(clipboard, "привет", what, line: line)
        XCTAssertEqual(toasts.map(\.kind), [.warning], what, line: line)
        XCTAssertTrue(toasts.first?.text.hasSuffix("The result is on the clipboard.") == true, "\(what): \(toasts)", line: line)
        XCTAssertEqual(posted, [], what, line: line)
        XCTAssertFalse(flow.isOpen, what, line: line)
    }

    func testAChangedScratchpadIsLeftAlone() async throws {
        let second = field("other hello")
        let secondWindow = window(second)
        try edit(second, selecting: "hello")
        load(translate)
        let changes: [(String, (ScratchpadTextView) -> Void)] = [
            ("typed text", { $0.insertText("x", replacementRange: NSRange(location: 0, length: 0)) }),
            ("an edit that was undone", {
                $0.insertText("x", replacementRange: NSRange(location: 0, length: 0))
                $0.undoManager?.undo()
                XCTAssertEqual($0.string, "До hello после")
            }),
            ("a file change from outside", { [unowned self] _ in pad.page?.setText("Another hello text") }),
            ("read-only", { $0.isEditable = false }),
            ("closed", { [unowned self] _ in pad.close() }),
            ("closed and opened again", { [unowned self] _ in pad.close(); pad.open() }),
            ("removed from its window", { $0.enclosingScrollView?.documentView = nil }),
        ]
        for (what, change) in changes {
            if pad.isOpen { pad.close() }
            pad = ScratchpadController(url: directory.appendingPathComponent(UUID().uuidString + ".md"),
                                       theme: ThemeStore(defaults: UserDefaults(suiteName: "io.bobuk.ting.tests." + UUID().uuidString)!,
                                                         defaultAppearance: .dark, appliesToApplication: false),
                                       presentsWindow: false)
            let view = try openPad("До hello после", selecting: "hello")
            try await assertNotInserted(what, texts: { [view.string, second.stringValue] }) { [unowned self] in
                change(view)
                focus(secondWindow)
            }
        }
    }

    func testAFieldThatIsGoneOrReusedIsLeftAlone() async throws {
        let view = try openPad("hello", selecting: "hello")
        load(translate)
        let changes: [(String, (NSTextField, NSTextField) -> Void)] = [
            ("the next field took the field editor", { $1.window?.makeFirstResponder($1) }),
            ("back in the field after another one", { $1.window?.makeFirstResponder($1); $0.window?.makeFirstResponder($0) }),
            ("the field lost the focus", { first, _ in first.window?.makeFirstResponder(nil) }),
            ("the field was removed", { first, _ in first.removeFromSuperview() }),
            ("the field is off", { first, _ in first.isEnabled = false }),
            ("the field is read-only", { first, _ in first.isEditable = false }),
            ("the window closed", { first, _ in first.window?.close() }),
        ]
        for (what, change) in changes {
            // The same text in both: only the owner tells them apart.
            let first = field("a hello b"), second = field("a hello b")
            focus(window(first, second))
            try edit(first, selecting: "hello")
            try await assertNotInserted(what, texts: { [first.stringValue, second.stringValue, view.string] }) { [unowned self] in
                change(first, second)
                focus(pad.window!)
            }
        }
    }

    /// Windows other than Scratchpad hide with `orderOut`. This one is transparent, off the screen and never key.
    func testAHiddenWindowIsNotUsedAlsoWhenItIsBack() async throws {
        load(translate)
        for reopens in [false, true] {
            let first = field("a hello b")
            let window = window(first)
            window.orderBack(nil)
            focus(window)
            try edit(first, selecting: "hello")
            try await assertNotInserted("reopens: \(reopens)", texts: { [first.stringValue] }) {
                window.orderOut(nil)
                if reopens { window.orderBack(nil) }
            }
        }
    }

    func testAnEditorThatRefusesTheTextKeepsItsSelection() async throws {
        let view = try openPad("До hello после", selecting: "hello")
        let refusing = Refusing()
        view.delegate = refusing
        load(translate)
        try await assertNotInserted("refused", texts: { [view.string] }) { view.setSelectedRange(NSRange(location: 1, length: 0)) }
        XCTAssertEqual(view.selectedRange(), NSRange(location: 1, length: 0))
        view.delegate = nil
    }

    func testAnotherAppInFrontGetsNothing() async throws {
        let view = try openPad("hello", selecting: "hello")
        load(translate)
        try await assertNotInserted("another app", texts: { [view.string] }) { [unowned self] in front = editor }
    }

    func testAPasteStepIntoAChangedEditorFailsAndLeavesItsTextOnTheClipboard() async throws {
        let view = try openPad("hello", selecting: "hello")
        realSteps()
        load(header + "context: [selection]\nsteps:\n  - paste: <${context.selection.text}>\n  - paste: next\n")
        duringRun = { view.insertText("x", replacementRange: NSRange(location: 0, length: 0)) }
        try await run()
        XCTAssertEqual(view.string, "xhello")
        XCTAssertEqual(clipboard, "<hello>", "the first failed paste stops the run")
        let error = try XCTUnwrap(errorText)
        XCTAssertTrue(error.contains("The text is on the clipboard."), error)
    }

    func testATextThatChangedBeforeTheApprovalIsNotRead() async throws {
        let view = try openPad("hello world", selecting: "hello")
        load(translate)
        try await run { view.insertText("secret", replacementRange: NSRange(location: 0, length: 5)) }
        XCTAssertEqual(received, [], "nothing ran")
        XCTAssertEqual(view.string, "secret world")
        XCTAssertEqual(toasts.count, 1)
        XCTAssertEqual(clipboard, "old")
    }

    func testSeveralSelectedPartsAreRefused() async throws {
        let view = try openPad("one two three")
        view.selectedRanges = [NSRange(location: 0, length: 3), NSRange(location: 8, length: 5)] as [NSValue]
        load(translate)
        try await run()
        XCTAssertEqual(received, [])
        XCTAssertEqual(view.string, "one two three")
        XCTAssertEqual(toasts.count, 1)
    }

    // MARK: Passwords and keys

    func testAPasswordFieldIsNeitherReadNorChanged() async throws {
        let view = try openPad("hello", selecting: "hello")
        let password = field("hunter2", NSSecureTextField())
        focus(window(password))
        try edit(password, selecting: "hunter2")
        load(translate)
        try await run()
        XCTAssertEqual(received, [], "nothing ran")
        XCTAssertEqual(toasts.count, 1)
        let message = try XCTUnwrap(toasts.first?.text)
        XCTAssertFalse(message.contains("hunter2"))
        XCTAssertTrue(message.contains("password"), message)

        // Without the selection the micro-app runs, and its text does not go in.
        load(header + "steps:\n  - text: x\noutput:\n  to: [app]\n")
        try await assertNotInserted("a password field", texts: { [password.stringValue, view.string] }) {}
        XCTAssertEqual(password.stringValue, "hunter2")
        XCTAssertEqual(received, [""])
    }

    func testSecureInputStopsReadingAndInserting() async throws {
        let view = try openPad("hello", selecting: "hello")
        load(translate)
        secureInput = true
        try await run()
        XCTAssertEqual(received, [], "nothing ran")
        XCTAssertEqual(toasts.count, 1)
        secureInput = false
        try await assertNotInserted("secure input", texts: { [view.string] }) { [unowned self] in secureInput = true }
    }

    func testKeysAreNotSentToTing() async throws {
        let view = try openPad("hello", selecting: "hello")
        realSteps()
        load(header + "steps:\n  - keys: cmd+a\n  - paste: x\n")
        try await run()
        XCTAssertEqual(posted, [])
        XCTAssertEqual(view.string, "hello")
        XCTAssertTrue(try XCTUnwrap(errorText).contains("no app to send to"))
    }

    func testAnotherAppStillGetsKeysThroughTheClipboard() async throws {
        let view = try openPad("hello", selecting: "hello")
        front = editor
        load(header + "steps:\n  - text: x\noutput:\n  to: [app]\n")
        try await run()
        try await wait("⌘V") { posted.count == 1 }
        XCTAssertEqual(clipboard, "привет", "the app pastes it")
        try await wait("the old clipboard") { clipboard == "old" }
        XCTAssertEqual(view.string, "hello")
        XCTAssertEqual(toasts.count, 0)
    }
}
