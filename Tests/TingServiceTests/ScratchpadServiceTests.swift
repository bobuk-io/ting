import AppKit
import BobukSystem
import BobukUI
import XCTest
import TingCore
@testable import Ting

/// Scratchpad on temporary files; no window is shown and no app is activated.
@MainActor
final class ScratchpadServiceTests: XCTestCase {
    private var folder: URL!
    private var url: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("scratchpad-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent("scratchpad.md")
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private final class Recorder: HotkeyRecordingOwner { func cancel() {} }

    private func disk() -> String? { try? String(contentsOf: url, encoding: .utf8) }
    private func put(_ text: String) throws { try Data(text.utf8).write(to: url, options: .atomic) }
    private func others() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("other version") }
    }
    private func wait(_ what: String, until condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), what)
    }

    private func theme(_ appearance: AppearanceChoice = .dark) -> ThemeStore {
        ThemeStore(defaults: UserDefaults(suiteName: "io.bobuk.ting.tests." + UUID().uuidString)!,
                   defaultAppearance: appearance, appliesToApplication: false)
    }
    private func controller(_ theme: ThemeStore? = nil, onFontSize: @escaping (Double) -> Void = { _ in }) -> ScratchpadController {
        ScratchpadController(url: url, theme: theme ?? self.theme(), presentsWindow: false, onFontSize: onFontSize)
    }
    private func type(_ text: String, in pad: ScratchpadController) throws {
        let view = try XCTUnwrap(pad.page?.textView)
        view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    // MARK: File

    func testTheFileIsBesideTheConfig() {
        let home = URL(fileURLWithPath: "/Users/me")
        XCTAssertEqual(ScratchpadFile.url(configURL: home.appendingPathComponent(".config/ting/config.json"), home: home).path,
                       "/Users/me/.config/ting/scratchpad.md")
        XCTAssertEqual(ScratchpadFile.url(configURL: URL(fileURLWithPath: "/tmp/x/a.json"), home: home).path,
                       "/tmp/x/a.json.scratchpad.md")
    }

    func testNothingIsWrittenUntilThereIsText() throws {
        let file = ScratchpadFile(url: url)
        file.start()
        file.stop()
        XCTAssertNil(disk())
        file.start()
        file.edit("note")
        XCTAssertTrue(file.flush())
        XCTAssertEqual(disk(), "note")
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        file.stop()
    }

    func testTypingIsSavedAfterAPause() async throws {
        let file = ScratchpadFile(url: url, delay: 0.05)
        file.start()
        file.edit("a")
        file.edit("ab")
        XCTAssertNil(disk())
        try await wait("saved") { disk() == "ab" }
        file.stop()
    }

    func testAnEditElsewhereShowsInTheOpenWindow() async throws {
        try put("one")
        let pad = controller()
        pad.open()
        XCTAssertEqual(pad.page?.textView.string, "one")
        try put("two")
        try await wait("external edit") { pad.page?.textView.string == "two" }
        XCTAssertEqual(try others(), [])
        pad.close()
    }

    func testBothVersionsStayWhenBothSidesChanged() throws {
        try put("base")
        let file = ScratchpadFile(url: url, delay: 60)
        file.start()
        file.edit("mine")
        try put("theirs")
        file.reload()
        XCTAssertEqual(disk(), "mine")
        XCTAssertEqual(file.text, "mine")
        let other = try XCTUnwrap(try others().first)
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(other), encoding: .utf8), "theirs")
        file.stop()
        XCTAssertEqual(try others().count, 1)
    }

    func testAFileThatIsNotTextIsNeverWrittenOver() throws {
        let bytes = Data([0xFF, 0xFE, 0x00, 0xD8])
        try bytes.write(to: url)
        let pad = controller()
        pad.open()
        XCTAssertEqual(pad.page?.textView.isEditable, false)
        XCTAssertEqual(pad.page?.notice.isHidden, false)
        pad.file.edit("typed")
        XCTAssertTrue(pad.file.flush())
        XCTAssertNotNil(pad.file.problem)
        XCTAssertEqual(pad.page?.notice.isHidden, false)
        pad.close()
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        try put("text again")
        pad.open()
        XCTAssertEqual(pad.page?.textView.string, "text again")
        XCTAssertEqual(pad.page?.textView.isEditable, true)
        XCTAssertEqual(pad.page?.notice.isHidden, true)
        pad.close()
    }

    func testAFailedSaveKeepsTheTextAndIsTriedAgain() throws {
        try put("old")
        let pad = controller()
        var failure: String?
        pad.onSaveFailed = { failure = $0 }
        pad.open()
        try type("!", in: pad)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        pad.close()
        XCTAssertNotNil(failure)
        XCTAssertTrue(pad.file.hasUnsavedText)
        XCTAssertEqual(disk(), "old")
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        pad.open()
        XCTAssertEqual(disk(), "old!")
        XCTAssertNil(pad.file.problem)
        pad.close()
    }

    /// The window after a save that failed in a read-only folder; the folder stays read-only.
    private func padWithAFailedSave() throws -> ScratchpadController {
        try put("old")
        let pad = controller()
        pad.open()
        try type("!", in: pad)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        XCTAssertFalse(pad.file.flush())
        XCTAssertEqual(pad.file.problem?.hasPrefix("Not saved: "), true)
        XCTAssertEqual(pad.page?.notice.isHidden, false)
        // The file did not change, but there is unsaved text: the error stays.
        pad.file.reload()
        XCTAssertNotNil(pad.file.problem)
        return pad
    }

    func testThePageIsLockedWhenTheFileCannotBeRead() throws {
        try put("notes")
        let pad = controller()
        pad.open()
        let view = try XCTUnwrap(pad.page?.textView)
        view.setSelectedRange(NSRange(location: 5, length: 0))
        try type("!", in: pad)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        pad.file.reload()
        pad.file.reload()
        XCTAssertTrue(view.isEditable)
        // As the watcher does: the same error as the one the page shows after the edit was undone.
        let file = pad.file
        file.edit("notes")
        file.reload()
        XCTAssertFalse(file.isLoaded)
        XCTAssertFalse(view.isEditable)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        file.reload()
        XCTAssertTrue(view.isEditable)
        XCTAssertNil(file.problem)
        pad.close()
        XCTAssertEqual(disk(), "notes")
    }

    func testAByteOrderMarkIsNoEdit() throws {
        let mark = Data([0xEF, 0xBB, 0xBF])
        try (mark + Data("one".utf8)).write(to: url)
        let file = ScratchpadFile(url: url)
        file.reload()
        XCTAssertEqual(Data(file.text.utf8), Data("one".utf8))
        XCTAssertFalse(file.hasUnsavedText)
        try (mark + Data("two".utf8)).write(to: url)
        file.reload()
        XCTAssertEqual(file.text, "two")
        XCTAssertTrue(file.flush())
        XCTAssertEqual(try Data(contentsOf: url), mark + Data("two".utf8))
        XCTAssertEqual(try others(), [])
    }

    func testAFailingSaveKeepsTheOtherVersionOnce() throws {
        let locked = folder.appendingPathComponent("locked"), target = locked.appendingPathComponent("notes.md")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data("one".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
        let file = ScratchpadFile(url: url)
        file.reload()
        try Data("theirs".utf8).write(to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path) }
        for text in ["mine", "mine 2", "mine 3"] {
            file.edit(text)
            XCTAssertFalse(file.flush())
        }
        XCTAssertEqual(try others().count, 1)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path)
        XCTAssertTrue(file.flush())
        XCTAssertEqual(disk(), "mine 3")
        XCTAssertEqual(try others().count, 1)
    }

    func testTextThatStartsWithAByteOrderMarkIsSaved() throws {
        let file = ScratchpadFile(url: url)
        file.reload()
        // As pasted from a file with a mark.
        file.edit("\u{FEFF}one")
        XCTAssertTrue(file.flush())
        XCTAssertFalse(file.hasUnsavedText)
        try put("theirs")
        file.reload()
        XCTAssertEqual(file.text, "theirs")
        XCTAssertEqual(disk(), "theirs")
        XCTAssertEqual(try others(), [])
    }

    func testAnOtherVersionThatWasDeletedIsKeptAgain() throws {
        let locked = folder.appendingPathComponent("locked"), target = locked.appendingPathComponent("notes.md")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data("one".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
        let file = ScratchpadFile(url: url)
        file.reload()
        try Data("theirs".utf8).write(to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path) }
        file.edit("mine")
        XCTAssertFalse(file.flush())
        try FileManager.default.removeItem(at: folder.appendingPathComponent(try XCTUnwrap(try others().first)))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path)
        XCTAssertTrue(file.flush())
        XCTAssertEqual(disk(), "mine")
        let other = try XCTUnwrap(try others().first)
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(other), encoding: .utf8), "theirs")
    }

    func testUndoneEditsClearTheSaveError() throws {
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        for again in [{ XCTAssertTrue($0.flush()) }, { $0.reload() }] as [(ScratchpadFile) -> Void] {
            let pad = try padWithAFailedSave()
            pad.page?.textView.undoManager?.undo()
            XCTAssertEqual(pad.page?.textView.string, "old")
            XCTAssertFalse(pad.file.hasUnsavedText)
            again(pad.file)
            XCTAssertNil(pad.file.problem)
            XCTAssertEqual(pad.page?.notice.isHidden, true)
            XCTAssertEqual(disk(), "old")
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            pad.close()
        }
    }

    func testUndoneEditsShowWhatAnotherProgramWroteMeanwhile() throws {
        let pad = try padWithAFailedSave()
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        pad.page?.textView.undoManager?.undo()
        try put("theirs")
        XCTAssertTrue(pad.file.flush())
        XCTAssertNil(pad.file.problem)
        XCTAssertEqual(pad.page?.textView.string, "theirs")
        XCTAssertEqual(disk(), "theirs")
        pad.close()
    }

    func testASymlinkStaysALink() throws {
        let real = folder.appendingPathComponent("real.md")
        try Data("a".utf8).write(to: real)
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: real)
        let file = ScratchpadFile(url: url)
        file.start()
        file.edit("b")
        file.stop()
        XCTAssertEqual(try String(contentsOf: real, encoding: .utf8), "b")
        XCTAssertNotNil(try? FileManager.default.destinationOfSymbolicLink(atPath: url.path))
    }

    // MARK: Window

    func testClosingSavesAndKeepsTheCaretAndUndo() throws {
        try put("hello")
        let pad = controller()
        pad.open()
        let view = try XCTUnwrap(pad.page?.textView)
        XCTAssertEqual(view.selectedRange(), NSRange(location: 5, length: 0))
        view.setSelectedRange(NSRange(location: 0, length: 0))
        try type("Oh, ", in: pad)
        view.cancelOperation(nil) // Esc
        XCTAssertFalse(pad.isOpen)
        XCTAssertEqual(disk(), "Oh, hello")
        pad.toggle()
        XCTAssertTrue(pad.isOpen)
        XCTAssertTrue(pad.page?.textView === view)
        XCTAssertEqual(view.selectedRange(), NSRange(location: 4, length: 0))
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "hello")
        pad.toggle()
        XCTAssertFalse(pad.isOpen)
        XCTAssertEqual(disk(), "hello")
    }

    func testStyleFollowsTheSettingsAndTheTheme() throws {
        let theme = theme(.dark)
        let pad = controller(theme)
        pad.open()
        let page = try XCTUnwrap(pad.page), view = page.textView
        try type("text", in: pad)
        XCTAssertEqual(view.font?.pointSize, 17)
        XCTAssertEqual(view.backgroundColor, theme.tokens(dark: true).panelNSColor)
        var settings = ScratchpadSettings()
        settings.fontSize = 30
        settings.scheme = .reverse
        pad.configure(settings)
        XCTAssertEqual(view.font?.pointSize, 30)
        XCTAssertEqual(view.defaultParagraphStyle?.lineSpacing, 19)
        XCTAssertEqual(view.backgroundColor, theme.tokens(dark: false).panelNSColor)
        XCTAssertEqual(pad.window?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]), .aqua)
        theme.appearance = .light
        XCTAssertEqual(view.backgroundColor, theme.tokens(dark: true).panelNSColor)
        XCTAssertEqual(view.string, "text")
        pad.close()
    }

    func testTheHeaderLooksLikeTheOtherWindows() throws {
        let theme = theme()
        let pad = controller(theme)
        pad.open()
        let window = try XCTUnwrap(pad.window)
        XCTAssertTrue(window.strip.showsTitle)
        XCTAssertEqual(window.strip.title, "Scratchpad")
        XCTAssertEqual(window.chromeStyle, theme.tokens(dark: true).chromeStyle())
        let content = try XCTUnwrap(window.contentView), page = try XCTUnwrap(pad.page)
        content.layoutSubtreeIfNeeded()
        XCTAssertFalse(window.separator.isHidden)
        XCTAssertEqual(window.separator.frame.height, ChromeMetrics.separatorHeight)
        XCTAssertEqual(window.separator.frame.width, content.bounds.width)
        XCTAssertNotEqual(window.chromeStyle.separator, page.textView.backgroundColor, "the line shows on the page")
        pad.close()
    }

    func testPaddingFollowsTheSettings() throws {
        let pad = controller()
        pad.open()
        try XCTUnwrap(pad.window?.contentView).layoutSubtreeIfNeeded()
        let view = try XCTUnwrap(pad.page?.textView)
        let automatic = view.textContainerInset
        XCTAssertGreaterThan(automatic.width, 60)
        var settings = ScratchpadSettings()
        settings.padding = 24
        pad.configure(settings)
        XCTAssertEqual(view.textContainerInset, NSSize(width: 24, height: 24))
        pad.configure(ScratchpadSettings())
        XCTAssertEqual(view.textContainerInset, automatic)
        pad.close()
    }

    func testFixedPaddingStaysWhenTheWindowIsResized() throws {
        // Overlay scrollers take no room; legacy ones do when the page scrolls.
        for style in [NSScroller.Style.overlay, .legacy] {
            let pad = controller()
            var settings = ScratchpadSettings()
            settings.padding = 120
            pad.configure(settings)
            pad.open()
            let window = try XCTUnwrap(pad.window), page = try XCTUnwrap(pad.page)
            func inset(_ width: CGFloat, _ height: CGFloat) throws -> NSSize {
                let size = NSSize(width: width, height: height)
                page.scrollView.scrollerStyle = style
                window.setContentSize(ChromeMetrics.windowSize(forBody: size))
                try XCTUnwrap(window.contentView).layoutSubtreeIfNeeded()
                XCTAssertEqual(page.scrollView.contentSize, size)
                XCTAssertEqual(page.textView.frame.size, size, "an empty page does not scroll")
                return page.textView.textContainerInset
            }
            XCTAssertEqual(try inset(1600, 900), NSSize(width: 120, height: 120))
            XCTAssertEqual(page.textView.textContainer?.size.width, 1600 - 2 * 120, "the lines fill the window")
            // The smallest window shows less padding, and the setting stays.
            XCTAssertEqual(try inset(260, 180), NSSize(width: 98, height: 58))
            XCTAssertEqual(pad.settings.padding, 120)
            XCTAssertEqual(page.settings.padding, 120)
            XCTAssertEqual(try inset(600, 600), NSSize(width: 120, height: 120))
            pad.close()
        }
    }

    func testTheNoticeNeverCoversTheText() throws {
        let pad = controller()
        pad.open()
        let content = try XCTUnwrap(pad.window?.contentView), page = try XCTUnwrap(pad.page)
        page.show(problem: String(repeating: "Not saved: the folder is not writable. ", count: 5), editable: true)
        content.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(page.notice.frame.height, 20, "the notice wraps")
        XCTAssertEqual(page.scrollView.frame.minY, page.notice.frame.maxY, accuracy: 0.5)
        XCTAssertEqual(page.scrollView.frame.maxY, page.bounds.maxY)
        page.show(problem: nil, editable: true)
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(page.scrollView.frame, page.bounds)
        pad.close()
    }

    // MARK: Lists

    private func controllerWithListIndents() -> ScratchpadController {
        let pad = controller()
        var settings = ScratchpadSettings()
        settings.listIndents = true
        pad.configure(settings)
        return pad
    }

    private func headIndent(_ view: NSTextView, at location: Int) -> CGFloat {
        (view.textStorage?.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)?.headIndent ?? -1
    }
    /// Ends the undo group of the event, as between two keys.
    private func nextEvent() { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02)) }

    func testListKeysAreSavedAndUndoneOneByOne() throws {
        let pad = controller()
        pad.open()
        let view = try XCTUnwrap(pad.page?.textView)
        try type("1. one", in: pad)
        nextEvent()
        view.insertNewline(nil)
        XCTAssertEqual(view.string, "1. one\n2. ")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 10, length: 0))
        nextEvent()
        try type("two", in: pad)
        nextEvent()
        view.insertTab(nil)
        XCTAssertEqual(view.string, "1. one\n   1. two")
        nextEvent()
        view.insertBacktab(nil)
        XCTAssertEqual(view.string, "1. one\n2. two")
        nextEvent()
        for expected in ["1. one\n   1. two", "1. one\n2. two", "1. one\n2. ", "1. one", ""] {
            view.undoManager?.undo()
            nextEvent()
            XCTAssertEqual(view.string, expected)
        }
        view.undoManager?.redo()
        XCTAssertEqual(view.string, "1. one")
        pad.close()
        XCTAssertEqual(disk(), "1. one")
    }

    func testReturnAndDeleteKeepTheNumbersThatAreThere() throws {
        try put("1. a\n2. b\n1. c\n7. d")
        let pad = controller()
        pad.open()
        let view = try XCTUnwrap(pad.page?.textView)
        view.setSelectedRange(NSRange(location: 5, length: 5))
        view.deleteBackward(nil)
        XCTAssertEqual(view.string, "1. a\n1. c\n7. d")
        view.setSelectedRange(NSRange(location: 4, length: 0))
        view.insertNewline(nil)
        XCTAssertEqual(view.string, "1. a\n2. \n1. c\n7. d")
        // Away and back: still an empty item, wherever the caret comes to it.
        view.moveUp(nil)
        view.moveToBeginningOfLine(nil)
        view.moveDown(nil)
        view.insertNewline(nil)
        XCTAssertEqual(view.string, "1. a\n\n1. c\n7. d")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 5, length: 0))
        pad.close()
    }

    func testOutsideListsTheKeysAreTheUsualOnes() throws {
        let pad = controller()
        pad.open()
        let view = try XCTUnwrap(pad.page?.textView)
        try type("a", in: pad)
        view.insertBacktab(nil)
        // ⌥⇥ puts a tab at the caret.
        view.insertTabIgnoringFieldEditor(nil)
        view.insertNewline(nil)
        XCTAssertEqual(view.string, "a\t\n")
        // ⌥↩ is a plain new line in a list too.
        try type("- b", in: pad)
        view.insertNewlineIgnoringFieldEditor(nil)
        XCTAssertEqual(view.string, "a\t\n- b\n")
        pad.close()
    }

    /// Where the character at `location` is drawn, from the left edge of the text.
    private func x(_ view: NSTextView, _ location: Int) throws -> CGFloat {
        let window = try XCTUnwrap(view.window)
        try XCTUnwrap(window.contentView).layoutSubtreeIfNeeded()
        let rect = window.convertFromScreen(view.firstRect(forCharacterRange: NSRange(location: location, length: 0), actualRange: nil))
        return view.convert(rect.origin, from: nil).x - view.textContainerOrigin.x
    }
    private func x(_ view: NSTextView, of text: String) throws -> CGFloat {
        let range = (view.string as NSString).range(of: text)
        XCTAssertNotEqual(range.location, NSNotFound, text)
        return try x(view, range.location)
    }

    /// Characters are drawn as they are, so the caret reaches every place; ⇥ puts a sublist near the text above.
    func testIndentsAndWrappedLines() throws {
        try put("- one\n- two\n1. three\n2. four\n\tcode")
        let pad = controllerWithListIndents()
        pad.open()
        let view = try XCTUnwrap(pad.page?.textView), font = try XCTUnwrap(view.font)
        func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        for item in ["two", "four"] {
            view.setSelectedRange((view.string as NSString).range(of: item))
            view.insertTab(nil)
        }
        XCTAssertEqual(view.string, "- one\n  - two\n1. three\n   1. four\n\tcode")
        for (line, spaces) in [("  - two", 2), ("   1. four", 3)] {
            let start = (view.string as NSString).range(of: line).location
            for count in 0...spaces {
                XCTAssertEqual(try x(view, start + count), width(String(repeating: " ", count: count)), accuracy: 0.5, line)
            }
        }
        for (text, start) in [("one", "- "), ("two", "  - "), ("three", "1. "), ("four", "   1. ")] {
            XCTAssertEqual(headIndent(view, at: (view.string as NSString).range(of: text).location), width(start), accuracy: 0.5, text)
        }
        XCTAssertEqual(headIndent(view, at: (view.string as NSString).range(of: "code").location), try x(view, of: "code"), accuracy: 0.5)
        pad.close()
    }

    func testListIndentsAreOffUntilTurnedOn() throws {
        try put("- one\n\n   1. two\n\tcode")
        let pad = controller()
        pad.open()
        let view = try XCTUnwrap(pad.page?.textView)
        func indents() -> [CGFloat] { (0..<(view.string as NSString).length).map { headIndent(view, at: $0) } }
        XCTAssertEqual(Set(indents()), [0])
        // Edits keep it, and the list keys still work.
        view.setSelectedRange(NSRange(location: 5, length: 0))
        view.insertNewline(nil)
        try type("new", in: pad)
        XCTAssertEqual(view.string, "- one\n- new\n\n   1. two\n\tcode")
        XCTAssertEqual(Set(indents()), [0])

        var settings = ScratchpadSettings()
        settings.listIndents = true
        pad.configure(settings)
        for item in ["one", "new", "two", "code"] {
            XCTAssertGreaterThan(headIndent(view, at: (view.string as NSString).range(of: item).location), 0, item)
        }
        settings.listIndents = false
        pad.configure(settings)
        XCTAssertEqual(Set(indents()), [0])
        pad.close()
    }

    func testTheCaretOfAnEmptyLastLineIsAtTheLeft() throws {
        try put("- a\n")
        let pad = controller()
        pad.open()
        let view = try XCTUnwrap(pad.page?.textView)
        func caretIndent() -> CGFloat { (view.typingAttributes[.paragraphStyle] as? NSParagraphStyle)?.firstLineHeadIndent ?? -1 }
        XCTAssertEqual(caretIndent(), 0)
        try type("- b", in: pad)
        view.insertNewline(nil)
        view.insertNewline(nil)
        XCTAssertEqual(view.string, "- a\n- b\n")
        XCTAssertEqual(caretIndent(), 0)
        pad.close()
    }

    /// The style of every character is the one it gets when the whole text is styled.
    private func check(_ view: NSTextView, _ step: String) throws {
        let storage = try XCTUnwrap(view.textStorage)
        let font = try XCTUnwrap(view.font), plain = try XCTUnwrap(view.defaultParagraphStyle)
        let whole = NSTextStorage(attributedString: storage)
        whole.addAttributes([.paragraphStyle: plain], range: NSRange(location: 0, length: whole.length))
        ListAlignment(font: font, plain: plain, indents: true).align(whole, in: NSRange(location: 0, length: whole.length))
        for at in 0..<storage.length {
            XCTAssertEqual(storage.attribute(.paragraphStyle, at: at, effectiveRange: nil) as? NSParagraphStyle,
                           whole.attribute(.paragraphStyle, at: at, effectiveRange: nil) as? NSParagraphStyle,
                           "\(step), at \(at) of \(storage.string.debugDescription)")
        }
    }
    /// Without `didChangeText`, as after an undo, the lines are styled in the next pass of the run loop.
    private func waitUntilStyled() {
        let styled = expectation(description: "styled")
        DispatchQueue.main.async { styled.fulfill() }
        wait(for: [styled], timeout: 2)
    }

    /// Only the lines around an edit are styled again; they must look like after styling the whole text.
    func testAnEditStylesEveryLineThatChanged() throws {
        let edits: [(name: String, text: String, range: NSRange, new: String)] = [
            ("return at the end of a line", "one\ntwo\n", NSRange(location: 3, length: 0), "\n"),
            ("return at the start of a line", "one\ntwo\n", NSRange(location: 4, length: 0), "\n"),
            ("return on an empty line", "one\n\ntwo\n", NSRange(location: 4, length: 0), "\n"),
            ("paste ending in a line break", "one\ntwo\n", NSRange(location: 3, length: 0), " more\nlines\n"),
            ("typed after an indent", "- a\n  \n", NSRange(location: 6, length: 0), "- b c"),
            ("paste before an item", "one\n- a\n\t- b\n", NSRange(location: 3, length: 0), "\n- x\n"),
            ("a line emptied", "one\ntwo\nthree\n", NSRange(location: 4, length: 3), ""),
            ("an empty line filled", "one\n\ntwo\n", NSRange(location: 4, length: 0), "x"),
            ("a line break deleted", "one\n\ntwo\n", NSRange(location: 3, length: 1), ""),
            ("lines joined", "one\n\ntwo\n", NSRange(location: 4, length: 1), ""),
        ]
        for edit in edits {
            try put(edit.text)
            let pad = controllerWithListIndents()
            pad.open()
            let view = try XCTUnwrap(pad.page?.textView)
            view.insertText(edit.new, replacementRange: edit.range)
            try check(view, "\(edit.name), edited")
            view.undoManager?.undo()
            XCTAssertEqual(view.string, edit.text, edit.name)
            waitUntilStyled()
            try check(view, "\(edit.name), undone")
            pad.close()
        }

        // Several edits before the lines are styled, as in one undo without focus: a later edit moves the lines
        // that an earlier one changed. Each range is in the text as the edits before it left it.
        let series: [(name: String, edits: [(range: NSRange, new: String)], result: String)] = [
            ("insertion before a changed line",
             [(NSRange(location: 8, length: 0), "- "), (NSRange(location: 0, length: 0), "a longer first line\n")],
             "a longer first line\none\ntwo\n- three\nfour\n"),
            ("deletion before a changed line",
             [(NSRange(location: 8, length: 0), "- "), (NSRange(location: 0, length: 4), "")],
             "two\n- three\nfour\n"),
            ("insertion and deletion before a changed line",
             [(NSRange(location: 8, length: 0), "- "), (NSRange(location: 0, length: 0), "more words\n"), (NSRange(location: 11, length: 4), "")],
             "more words\ntwo\n- three\nfour\n"),
            ("insertion inside the changed lines",
             [(NSRange(location: 4, length: 14), "- two\n- three\n- four"), (NSRange(location: 10, length: 0), "- in the middle of the list\n")],
             "one\n- two\n- in the middle of the list\n- three\n- four\n"),
            ("overlap with the start of the changed lines",
             [(NSRange(location: 4, length: 9), "- two\n- three"), (NSRange(location: 2, length: 5), " a much longer end of the line\n\t")],
             "on a much longer end of the line\n\two\n- three\nfour\n"),
        ]
        for item in series {
            try put("one\ntwo\nthree\nfour\n")
            let pad = controllerWithListIndents()
            pad.open()
            let view = try XCTUnwrap(pad.page?.textView), storage = try XCTUnwrap(view.textStorage)
            for edit in item.edits { storage.replaceCharacters(in: edit.range, with: edit.new) }
            XCTAssertEqual(view.string, item.result, item.name)
            waitUntilStyled()
            try check(view, item.name)
            pad.close()
        }
    }

    func testTheCaretIsNotTallerOnAnEmptyLine() throws {
        try put("one\n\ntwo\n\n")
        let pad = controller()
        pad.open()
        let view = try XCTUnwrap(pad.page?.textView)
        try XCTUnwrap(pad.window?.contentView).layoutSubtreeIfNeeded()
        func rect(_ location: Int) -> NSRect {
            view.setSelectedRange(NSRange(location: location, length: 0))
            return view.firstRect(forCharacterRange: NSRange(location: location, length: 0), actualRange: nil)
        }
        let text = rect(1).height
        XCTAssertGreaterThan(text, 10)
        for location in [4, 9, 10] { XCTAssertEqual(rect(location).height, text, accuracy: 0.5, "at \(location)") }
        // The lines are as far apart as before.
        let spacing = try XCTUnwrap(view.defaultParagraphStyle).lineSpacing
        XCTAssertEqual(rect(0).maxY - rect(5).maxY, 2 * (text + spacing), accuracy: 1)

        func spacings() -> [CGFloat] {
            (0..<(view.string as NSString).length).map {
                (view.textStorage?.attribute(.paragraphStyle, at: $0, effectiveRange: nil) as? NSParagraphStyle)?.lineSpacing ?? -1
            }
        }
        // Lines become empty and stop being empty with typing, deletions, undo and a new text.
        view.setSelectedRange(NSRange(location: 4, length: 0))
        try type("x", in: pad)
        XCTAssertEqual(spacings(), [spacing, spacing, spacing, spacing, spacing, spacing, spacing, spacing, spacing, spacing, 0])
        view.deleteBackward(nil)
        XCTAssertEqual(spacings(), [spacing, spacing, spacing, spacing, 0, spacing, spacing, spacing, spacing, 0])
        pad.page?.setText("a\n\nb")
        XCTAssertEqual(spacings(), [spacing, spacing, 0, spacing])
        view.setSelectedRange(NSRange(location: 0, length: 1))
        view.deleteBackward(nil)
        XCTAssertEqual(spacings(), [0, 0, spacing])
        view.undoManager?.undo()
        XCTAssertEqual(view.string, "a\n\nb")
        XCTAssertEqual(spacings(), [spacing, spacing, 0, spacing])
        pad.close()
    }

    func testTextAnInputMethodLeavesGetsTheSpacingOfText() async throws {
        try put("one\n")
        let pad = controller()
        pad.open()
        let view = try XCTUnwrap(pad.page?.textView)
        view.setMarkedText("\u{304B}", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(view.hasMarkedText())
        try await Task.sleep(for: .milliseconds(50))
        func spacing() -> CGFloat? {
            (view.textStorage?.attribute(.paragraphStyle, at: 4, effectiveRange: nil) as? NSParagraphStyle)?.lineSpacing
        }
        // Text is not styled during a composition.
        XCTAssertEqual(spacing(), 0)
        // As a click elsewhere in the text does.
        view.unmarkText()
        XCTAssertEqual(view.string, "one\n\u{304B}")
        XCTAssertEqual(spacing(), view.defaultParagraphStyle?.lineSpacing)
        pad.close()
    }

    func testCommands() {
        XCTAssertEqual(ScratchpadWindow.command(latin: "=", flags: [.command, .shift]), .larger)
        XCTAssertEqual(ScratchpadWindow.command(latin: "-", flags: .command), .smaller)
        XCTAssertEqual(ScratchpadWindow.command(latin: "f", flags: .command), .find)
        XCTAssertNil(ScratchpadWindow.command(latin: "f", flags: []))
        XCTAssertNil(ScratchpadWindow.command(latin: "c", flags: .command))
        var size = 0.0
        let pad = controller(onFontSize: { size = $0 })
        pad.run(.larger)
        XCTAssertEqual(size, 18)
        pad.run(.standardSize)
        XCTAssertEqual(size, 17)
    }

    func testQuotesAndDashesStayAsTyped() throws {
        let pad = controller()
        pad.open()
        let view = try XCTUnwrap(pad.page?.textView)
        XCTAssertFalse(view.isAutomaticQuoteSubstitutionEnabled)
        XCTAssertFalse(view.isAutomaticDashSubstitutionEnabled)
        pad.close()
    }

    // MARK: Ting

    func testTheHotkeyTogglesAndNotesDoNotReloadTheConfig() async throws {
        var config = Config()
        config.scratchpad.hotkey = Hotkey(string: "f13")
        let configURL = folder.appendingPathComponent("config.json")
        try ConfigCodec.encode(config).write(to: configURL)
        let store = ConfigStore(url: configURL)
        let model = AppModel(presentsWindows: false, store: store, hotkeys: HotkeyService { _, _ in .active })
        model.reload()
        XCTAssertEqual(model.scratchpad.file.url.lastPathComponent, "config.json.scratchpad.md")
        model.hotkeyPressed(.scratchpad, at: 10)
        XCTAssertTrue(model.scratchpad.isOpen)
        model.hotkeyReleased(.scratchpad)
        model.hotkeyPressed(.scratchpad, at: 12)
        XCTAssertFalse(model.scratchpad.isOpen)

        var reloads = 0
        store.watch { reloads += 1 }
        try Data("note".utf8).write(to: model.scratchpad.file.url, options: .atomic)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(reloads, 0)
        config.scratchpad.fontSize = 20
        try ConfigCodec.encode(config).write(to: configURL, options: .atomic)
        try await wait("a changed config still reloads") { reloads > 0 }
    }

    func testTheQuitDialogOpensScratchpadWhileTingIsPausedOrRecordsAHotkey() throws {
        var config = Config()
        config.scratchpad.hotkey = Hotkey(string: "f13")
        let configURL = folder.appendingPathComponent("config.json")
        try ConfigCodec.encode(config).write(to: configURL)
        let model = AppModel(presentsWindows: false, store: ConfigStore(url: configURL), hotkeys: HotkeyService { _, _ in .active })
        model.reload()

        model.isPaused = true
        model.openScratchpad() // the menu item and launcha
        model.hotkeyPressed(.scratchpad, at: 10)
        model.hotkeyReleased(.scratchpad)
        XCTAssertFalse(model.scratchpad.isOpen)
        model.showUnsavedScratchpad()
        XCTAssertTrue(model.scratchpad.isOpen)
        XCTAssertTrue(model.isPaused)
        model.scratchpad.close()

        model.isPaused = false
        let recorder = Recorder()
        model.beginHotkeyRecording(recorder)
        XCTAssertTrue(model.isRecordingHotkey)
        model.openScratchpad()
        XCTAssertFalse(model.scratchpad.isOpen)
        model.showUnsavedScratchpad()
        XCTAssertTrue(model.scratchpad.isOpen)
        model.scratchpad.close()
        model.endHotkeyRecording(recorder)
    }

    /// `TING_SCRATCHPAD_SHOTS=<folder>` writes pictures of the window for a look by eye.
    func testPictures() throws {
        try put("Ideas for Sunday\n\n- call the plumber about the kitchen tap\n- buy coffee, milk and bread\n\nЗаметка: проверить, что длинная строка переносится по словам и поля остаются широкими.\n")
        for (scheme, name) in [(ScratchpadScheme.night, "night"), (.day, "day")] {
            let pad = controller()
            var settings = ScratchpadSettings()
            settings.scheme = scheme
            pad.configure(settings)
            pad.open()
            try XCTUnwrap(pad.window?.contentView).layoutSubtreeIfNeeded()
            let content = try XCTUnwrap(pad.page).textView
            let image = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: image)
            XCTAssertGreaterThan(try XCTUnwrap(pad.page).textView.textContainerInset.width, 60)
            if let shots = ProcessInfo.processInfo.environment["TING_SCRATCHPAD_SHOTS"] {
                try image.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: shots).appendingPathComponent("\(name).png"))
            }
            pad.close()
        }
    }
}
