// Wrapped lines start below the text of their own line: after its indent and list marker. Only paragraph styles
// change: every character is drawn as wide as it is, and the file stays as it is.
import AppKit
import TingCore

@MainActor
struct ListAlignment {
    let font: NSFont
    /// The style of plain text.
    let plain: NSParagraphStyle
    /// Off: wrapped lines start at the left edge, and only empty lines get a style of their own.
    let indents: Bool

    /// `plain` for a line without text, with the same height. On such a line AppKit draws the caret as tall as
    /// the line with its line spacing, which is above the text; spacing before the paragraph does not count.
    static func empty(_ plain: NSParagraphStyle) -> NSParagraphStyle {
        let style = plain.mutableCopy() as! NSMutableParagraphStyle
        style.paragraphSpacingBefore = plain.lineSpacing
        style.lineSpacing = 0
        return style
    }

    /// `earlier` is from before an edit that made `edited` and changed the length by `delta`. Returns both in the
    /// text after it: what stood behind the edit moves with it, what the edit replaced is part of `edited`.
    static func union(_ earlier: NSRange, with edited: NSRange, changeInLength delta: Int) -> NSRange {
        let replacedEnd = NSMaxRange(edited) - delta
        func moved(_ position: Int) -> Int {
            position <= edited.location ? position : max(position, replacedEnd) + delta
        }
        let start = min(moved(earlier.location), edited.location)
        return NSRange(location: start, length: max(moved(NSMaxRange(earlier)), NSMaxRange(edited)) - start)
    }

    func align(_ storage: NSTextStorage, in range: NSRange) {
        let text = storage.string as NSString
        // One more character: after a new line break, the rest of the old line is a line of its own.
        let range = text.paragraphRange(for: ScratchpadLayout.clamp(NSRange(location: range.location, length: range.length + 1), toLength: text.length))
        let empty = Self.empty(plain)
        var styles: [String: NSParagraphStyle] = ["": plain]
        storage.beginEditing()
        defer { storage.endEditing() }
        var location = range.location
        while location < NSMaxRange(range) {
            let line = ListEditing.Line(text, at: location)
            let start = !indents ? "" : ListPrefix(line: line.text)?.text ?? ListEditing.leadingSpace(of: line.text)
            let style = line.range.length == 0 ? empty : styles[start] ?? hanging(start)
            if line.range.length > 0 { styles[start] = style }
            set(style, on: NSRange(location: location, length: line.end - location), of: storage)
            location = line.end
        }
    }

    private func hanging(_ start: String) -> NSParagraphStyle {
        let style = plain.mutableCopy() as! NSMutableParagraphStyle
        let width = NSAttributedString(string: start, attributes: [.font: font, .paragraphStyle: plain]).size().width
        style.headIndent = min(width, ScratchpadLayout.maximumListIndent)
        return style
    }

    private func set(_ style: NSParagraphStyle, on range: NSRange, of storage: NSTextStorage) {
        var same = NSRange()
        let old = storage.attribute(.paragraphStyle, at: range.location, longestEffectiveRange: &same, in: range)
        guard old as? NSParagraphStyle != style || same != range else { return }
        storage.addAttribute(.paragraphStyle, value: style, range: range)
    }
}
