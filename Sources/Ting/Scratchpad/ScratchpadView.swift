// The page of Scratchpad: plain text with large type, wide margins (or a fixed padding) and open lines,
// in the colors of Ting's theme. From the focus editor of TaoS.
import AppKit
import BobukCore
import BobukUI
import TingCore

extension ScratchpadSettings {
    /// The family at the size, or the system font when it is not set or not installed.
    @MainActor var font: NSFont { Self.font(family: fontFamily, size: fontSize) }

    @MainActor static func font(family: String?, size: Double) -> NSFont {
        if let family, let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size) {
            return font
        }
        return .systemFont(ofSize: size)
    }
}

/// The colors of the page: the theme's panel, ink and accent in the look of the scheme.
struct ScratchpadPalette: Equatable {
    let isDark: Bool
    let tokens: ThemeTokens

    @MainActor init(scheme: ScratchpadScheme, theme: ThemeStore) {
        isDark = scheme.isDark(appIsDark: theme.isDark)
        tokens = theme.tokens(dark: isDark)
    }

    var background: NSColor { tokens.panelNSColor }
    var text: NSColor { tokens.inkNSColor }
    var caret: NSColor { tokens.accentNSColor }
    var selection: NSColor { NSColor(tokens.panel.mixed(with: tokens.accent, isDark ? 0.38 : 0.26)) }
}

final class ScratchpadTextView: NSTextView {
    /// Esc closes the window; while an input method composes, Esc never gets here.
    override func cancelOperation(_ sender: Any?) { window?.performClose(sender) }

    /// The text changed and its edit is over; attributes can be set now.
    var onTextChange: (() -> Void)?

    override func didChangeText() {
        super.didChangeText()
        onTextChange?()
    }

    /// The last line has no text to take a style from while it is empty. AppKit would draw the caret there as
    /// far in as the line above, too tall, or a line spacing too high, depending on what was edited before.
    /// The two ways below were found by measuring the drawn caret (macOS 27.3): it is where text typed there goes.
    func updateEmptyLastLine() {
        let caret = selectedRange(), text = string as NSString
        guard caret.length == 0, caret.location == text.length, let plain = defaultParagraphStyle,
              text.length == 0 || ListEditing.Line(text, at: text.length).range.length == 0 else { return }
        // An empty line above has no line spacing to keep the distance, see `ListAlignment.empty`.
        let isBelowEmpty = text.length > 0 && ListEditing.Line(text, at: text.length - 1).range.length == 0
        let style = plain.mutableCopy() as! NSMutableParagraphStyle
        style.lineSpacing = 0
        style.paragraphSpacingBefore = isBelowEmpty ? plain.lineSpacing : 0
        // First another one: AppKit places the caret anew only after a change.
        typingAttributes[.paragraphStyle] = plain
        if isBelowEmpty { layOutLastParagraph() }
        typingAttributes[.paragraphStyle] = style
        if !isBelowEmpty { layOutLastParagraph() }
    }

    private func layOutLastParagraph() {
        guard let layout = textLayoutManager else { return }
        var last: NSTextRange?
        layout.enumerateTextLayoutFragments(from: layout.documentRange.endLocation, options: [.reverse]) { last = $0.rangeInElement; return false }
        guard let last else { return }
        layout.invalidateLayout(for: last)
        layout.ensureLayout(for: last)
        layout.textViewportLayoutController.layoutViewport()
        updateInsertionPointStateAndRestartTimer(true)
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        updateEmptyLastLine()
    }

    // MARK: Lists

    override func insertNewline(_ sender: Any?) {
        guard !hasMarkedText(), let edit = ListEditing.newline(in: string, selection: selectedRange()) else {
            return super.insertNewline(sender)
        }
        apply(edit)
    }

    override func deleteBackward(_ sender: Any?) {
        guard !hasMarkedText(), let edit = ListEditing.deleteBackward(in: string, selection: selectedRange()) else {
            return super.deleteBackward(sender)
        }
        apply(edit)
    }

    /// Indents the line; ⌥⇥ still puts a tab at the caret.
    override func insertTab(_ sender: Any?) {
        guard !hasMarkedText() else { return super.insertTab(sender) }
        apply(ListEditing.indent(in: string, selection: selectedRange()))
    }

    /// Never the plain action, which would move the focus out of the text.
    override func insertBacktab(_ sender: Any?) {
        guard !hasMarkedText(), let edit = ListEditing.outdent(in: string, selection: selectedRange()) else { return }
        apply(edit)
    }

    /// One undo step of its own, apart from the typing before and after it.
    private func apply(_ edit: TextEdit) {
        breakUndoCoalescing()
        guard shouldChangeText(in: edit.range, replacementString: edit.text) else { return }
        textStorage?.replaceCharacters(in: edit.range, with: NSAttributedString(string: edit.text, attributes: typingAttributes))
        didChangeText()
        setSelectedRange(edit.selection)
        breakUndoCoalescing()
        scrollRangeToVisible(edit.selection)
    }
}

final class ScratchpadView: NSView, NSTextStorageDelegate {
    let scrollView = NSScrollView()
    let textView: ScratchpadTextView
    /// Why the file cannot be read or saved, at the bottom of the page, below the text.
    let notice = NSTextField(wrappingLabelWithString: "")
    private lazy var textEndsAtTheBottom = scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
    private lazy var textEndsAboveTheNotice = scrollView.bottomAnchor.constraint(equalTo: notice.topAnchor)
    var onEdit: ((String) -> Void)?
    private(set) var settings = ScratchpadSettings()
    /// The text comes from the file, not from the person.
    private var isReplacing = false

    init() {
        let size = ScratchpadLayout.defaultSize
        textView = ScratchpadTextView(frame: NSRect(origin: .zero, size: size))
        super.init(frame: NSRect(origin: .zero, size: size))
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false

        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFontPanel = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticLinkDetectionEnabled = false
        // Commands and code stay as typed: no curly quotes, and "--" is not a dash.
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.textStorage?.delegate = self
        textView.onTextChange = { [weak self] in self?.alignEditedLines() }
        textView.setAccessibilityLabel("Scratchpad")
        scrollView.documentView = textView
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        notice.font = .systemFont(ofSize: 12, weight: .medium)
        notice.isHidden = true
        notice.translatesAutoresizingMaskIntoConstraints = false
        addSubview(notice)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            textEndsAtTheBottom,
            notice.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            notice.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -28),
            notice.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Replaces the text; the caret stays where it was, or goes to the end with `caretAtEnd`.
    func setText(_ text: String, caretAtEnd: Bool = false) {
        let selection = caretAtEnd ? NSRange(location: NSNotFound, length: 0) : textView.selectedRange()
        // An unfinished composition belongs to the old text.
        if textView.hasMarkedText() { textView.inputContext?.discardMarkedText(); textView.unmarkText() }
        isReplacing = true
        textView.string = text
        isReplacing = false
        applyTextAttributes()
        // Undo steps of the old text would damage the new one.
        textView.undoManager?.removeAllActions()
        textView.setSelectedRange(ScratchpadLayout.clamp(selection, toLength: (text as NSString).length))
    }

    func show(problem: String?, editable: Bool) {
        notice.stringValue = problem ?? ""
        notice.isHidden = problem == nil
        textEndsAtTheBottom.isActive = false
        textEndsAboveTheNotice.isActive = false
        (problem == nil ? textEndsAtTheBottom : textEndsAboveTheNotice).isActive = true
        textView.isEditable = editable
    }

    /// Every change of the text. `textDidChange` does not come for an undo while the view has no focus.
    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                     range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters), !isReplacing else { return }
        editedLines = editedLines.map { ListAlignment.union($0, with: editedRange, changeInLength: delta) } ?? editedRange
        onEdit?(textStorage.string)
        // For an undo without focus, see above; otherwise `didChangeText` was first.
        DispatchQueue.main.async { [weak self] in self?.alignEditedLines() }
    }

    // MARK: Lists

    /// Edited since the lines were last aligned, in the text as it is now.
    private var editedLines: NSRange?
    private var paragraph = NSParagraphStyle.default

    private func alignEditedLines() {
        guard let range = editedLines, !textView.hasMarkedText() else { return }
        editedLines = nil
        alignLists(in: range)
    }

    private func alignLists(in range: NSRange) {
        guard let storage = textView.textStorage else { return }
        ListAlignment(font: settings.font, plain: paragraph, indents: settings.listIndents).align(storage, in: range)
        textView.updateEmptyLastLine()
        // Again when AppKit is done with this change: until then it may use the layout from before it.
        DispatchQueue.main.async { [weak textView] in textView?.updateEmptyLastLine() }
    }

    // MARK: Style

    private var palette: ScratchpadPalette?

    func apply(_ settings: ScratchpadSettings, palette: ScratchpadPalette) {
        guard self.settings != settings || self.palette != palette else { return }
        self.settings = settings
        self.palette = palette
        scrollView.backgroundColor = palette.background
        textView.backgroundColor = palette.background
        textView.insertionPointColor = palette.caret
        textView.selectedTextAttributes = [.backgroundColor: palette.selection]
        notice.textColor = palette.tokens.dangerNSColor
        notice.drawsBackground = true
        notice.backgroundColor = palette.background
        applyTextAttributes()
    }

    private func applyTextAttributes() {
        guard let palette else { return }
        let font = settings.font
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = (font.pointSize * ScratchpadLayout.lineSpacingRatio).rounded()
        self.paragraph = paragraph
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: palette.text, .paragraphStyle: paragraph]
        textView.font = font
        textView.textColor = palette.text
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = attributes
        if let storage = textView.textStorage, storage.length > 0, !textView.hasMarkedText() {
            storage.beginEditing()
            storage.addAttributes(attributes, range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
        }
        // Also on an empty page, for its caret.
        if !textView.hasMarkedText() { alignLists(in: NSRange(location: 0, length: textView.textStorage?.length ?? 0)) }
        updateInsets()
    }

    override func layout() {
        super.layout()
        updateInsets()
    }

    private func updateInsets() {
        // Less padding can hide a scroller that takes room; the second pass then uses the wider page.
        for _ in 0..<2 {
            let size = scrollView.contentSize
            // A click anywhere on the page, also below the text, puts the caret in it.
            textView.minSize = NSSize(width: 0, height: size.height)
            if textView.frame.height < size.height { textView.setFrameSize(NSSize(width: textView.frame.width, height: size.height)) }
            let inset = ScratchpadLayout.insets(for: size, fontSize: settings.fontSize, padding: settings.padding)
            guard textView.textContainerInset != inset else { return }
            textView.textContainerInset = inset
            // The view keeps the height it had with the old padding, and an empty page would scroll.
            textView.sizeToFit()
        }
    }
}
