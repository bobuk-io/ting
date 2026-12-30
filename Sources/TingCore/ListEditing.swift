// What ↩, ⌫, ⇥ and ⇧⇥ do in lists, as edits of plain text. An item starts with a dash or a number (1. or 1)).
// Only the line of the caret or the selected lines change. A number that is there stays, unless it only counted on
// and its item changes the list: ⇥ and ⇧⇥ make it the next number there, or 1 on the first item of a sublist.
import Foundation

/// One replacement in the text and the selection after it.
public struct TextEdit: Equatable, Sendable {
    public var range: NSRange
    public var text: String
    public var selection: NSRange
}

/// The start of a list line: "  1. " is the indent "  " and the marker "1. ".
public struct ListPrefix: Equatable, Sendable {
    public let indent: String
    public let marker: String
    /// The marker of the item after this one: the next number, or a dash.
    public let next: String

    public var text: String { indent + marker }

    /// Up to three digits, so "2026. Plans" is a sentence and not an item.
    private static let pattern = try! NSRegularExpression(pattern: #"^([ \t]*)(?:-|([0-9]{1,3})([.)]))([ \t]+)"#)

    /// nil when `line` is not a list item. A marker needs a space after it.
    public init?(line: String) {
        let source = line as NSString
        guard let match = Self.pattern.firstMatch(in: line, range: NSRange(location: 0, length: source.length)) else { return nil }
        func group(_ index: Int) -> String {
            let range = match.range(at: index)
            return range.location == NSNotFound ? "" : source.substring(with: range)
        }
        indent = group(1)
        marker = String(source.substring(with: match.range).dropFirst(indent.count))
        next = (Int(group(2)).map { "\($0 + 1)" + group(3) } ?? "-") + group(4)
    }
}

public enum ListEditing {
    /// ↩: the next item, or a line with the same indent. An empty item becomes an empty line, wherever the caret
    /// is in it. nil means a plain new line.
    public static func newline(in text: String, selection: NSRange) -> TextEdit? {
        let line = Line(text as NSString, at: selection.location)
        if let edit = clearingEmptyItem(line, selection: selection) { return edit }
        let prefix = ListPrefix(line: line.text), indent = leadingSpace(of: line.text)
        let start = prefix?.text ?? indent
        // Before the text of the line, ↩ only moves the line down.
        guard !start.isEmpty, selection.location - line.range.location >= start.utf16.count else { return nil }
        return replacing(selection, with: "\n" + indent + (prefix?.next ?? ""))
    }

    /// ⌫: an empty item becomes an empty line, except where the caret is behind a digit of its number.
    /// nil means a plain ⌫.
    public static func deleteBackward(in text: String, selection: NSRange) -> TextEdit? {
        let line = Line(text as NSString, at: selection.location)
        let before = line.text.prefix(selection.location - line.range.location)
        return before.last?.isNumber == true ? nil : clearingEmptyItem(line, selection: selection)
    }

    /// ⇥, wherever the caret is in the line. An item goes to below the text of the item above, or two spaces
    /// further; other text four spaces. Several lines go as far as the first one with text.
    public static func indent(in text: String, selection: NSRange) -> TextEdit {
        let source = text as NSString, lines = lines(of: source, in: selection)
        let first = lines.first { !$0.text.allSatisfy(\.isWhitespace) } ?? lines[0]
        let now = columns(leadingSpace(of: first.text))
        var count = textIndent
        if ListPrefix(line: first.text) != nil {
            let below = item(above: first, in: source) { $0 <= now }.map { columns($0.indent) + $0.marker.count } ?? 0
            count = below > now ? below - now : 2
        }
        let more = String(repeating: " ", count: count)
        // When the number only counted on, it counts on in the sublist, or is 1 when the item is the first there.
        // Behind a dash it stays, so ⇧⇥ can undo ⇥.
        if lines.count == 1, let prefix = ListPrefix(line: first.text), prefix.marker.first != "-",
           let above = item(above: first, in: source, fits: { $0 <= now }), columns(above.indent) == now, above.next == prefix.marker {
            var marker = "1" + prefix.marker.drop { $0.isNumber }
            if let last = item(above: first, in: source, fits: { $0 <= now + count }), columns(last.indent) == now + count {
                marker = last.marker.first == "-" ? prefix.marker : last.next
            }
            return renumber(first, prefix, indent: prefix.indent + more, marker: marker, selection: selection)
        }
        return shift(lines, selection: selection) { line in
            lines.count > 1 && line.allSatisfy(\.isWhitespace) ? line : leadingSpace(of: line) + more + line.drop { $0 == " " || $0 == "\t" }
        }
    }

    /// ⇧⇥: an item goes back to the indent of the item around it, or two spaces; other text four spaces.
    /// nil when no line is indented.
    public static func outdent(in text: String, selection: NSRange) -> TextEdit? {
        let source = text as NSString, lines = lines(of: source, in: selection)
        guard let first = lines.first(where: { !leadingSpace(of: $0.text).isEmpty }) else { return nil }
        let now = columns(leadingSpace(of: first.text))
        let less = ListPrefix(line: first.text) == nil ? textIndent
            : item(above: first, in: source) { $0 < now }.map { now - columns($0.indent) } ?? 2
        // From the end of the indent, where ⇥ added; a tab gives way to the spaces that are left of it.
        func back(_ line: String) -> String {
            var indent = leadingSpace(of: line), rest = less
            let text = line.dropFirst(indent.count)
            while rest > 0, let last = indent.popLast() { rest -= columns(String(last)) }
            return indent + String(repeating: " ", count: max(0, -rest)) + text
        }
        // Back in the outer list, when the number only counted on in the sublist, or is the 1 it starts with.
        if lines.count == 1, let prefix = ListPrefix(line: first.text), prefix.marker.first != "-",
           let outer = item(above: first, in: source, fits: { $0 < now }), outer.marker.first != "-",
           let above = item(above: first, in: source, fits: { $0 <= now }),
           columns(above.indent) == now ? above.next == prefix.marker : Int(prefix.marker.prefix { $0.isNumber }) == 1 {
            return renumber(first, prefix, indent: back(prefix.indent), marker: outer.next, selection: selection)
        }
        return shift(lines, selection: selection, change: back)
    }

    // MARK: Lines

    /// A line without its line break.
    package struct Line {
        package let range: NSRange
        package let text: String
        /// "\n", "\r\n", or "" on the last line.
        let lineBreak: String
        /// Where the next line starts.
        package let end: Int

        package init(_ source: NSString, at location: Int) {
            var start = 0, end = 0, contentsEnd = 0
            source.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            range = NSRange(location: start, length: contentsEnd - start)
            text = source.substring(with: range)
            lineBreak = source.substring(with: NSRange(location: contentsEnd, length: end - contentsEnd))
            self.end = end
        }
    }

    package static func leadingSpace(of line: String) -> String { String(line.prefix { $0 == " " || $0 == "\t" }) }

    /// The spaces of ⇥ on text that is no item.
    private static let textIndent = 4

    /// How wide an indent is; a tab in an older text is about four spaces.
    private static func columns(_ indent: String) -> Int { indent.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } }

    /// The lines the selection touches; not the last one when the selection ends at its start.
    private static func lines(of source: NSString, in selection: NSRange) -> [Line] {
        var lines = [Line(source, at: selection.location)]
        while let last = lines.last, last.end < NSMaxRange(selection), last.end > last.range.location {
            lines.append(Line(source, at: last.end))
        }
        return lines
    }

    /// The nearest item above in the same list, up to an empty line, whose indent `fits`.
    private static func item(above line: Line, in source: NSString, fits: (Int) -> Bool) -> ListPrefix? {
        var start = line.range.location
        while start > 0 {
            let above = Line(source, at: start - 1)
            guard !above.text.allSatisfy(\.isWhitespace) else { return nil }
            if let item = ListPrefix(line: above.text), fits(columns(item.indent)) { return item }
            start = above.range.location
        }
        return nil
    }

    // MARK: Edits

    private static func replacing(_ range: NSRange, with text: String) -> TextEdit {
        TextEdit(range: range, text: text, selection: NSRange(location: range.location + text.utf16.count, length: 0))
    }

    private static func clearingEmptyItem(_ line: Line, selection: NSRange) -> TextEdit? {
        guard selection.length == 0, ListPrefix(line: line.text)?.text == line.text else { return nil }
        return replacing(line.range, with: "")
    }

    /// Gives an item another indent and number. A caret before the number stays there, also when its length changes.
    private static func renumber(_ line: Line, _ prefix: ListPrefix, indent: String, marker: String, selection: NSRange) -> TextEdit {
        var edit = shift([line], selection: selection) { indent + marker + $0.dropFirst(prefix.text.count) }
        if selection.length == 0, selection.location <= line.range.location + prefix.indent.count {
            edit.selection.location = max(line.range.location, selection.location + indent.count - prefix.indent.count)
        }
        return edit
    }

    /// Replaces the start of each line; the selection stays on the same characters.
    private static func shift(_ lines: [Line], selection: NSRange, change: (String) -> String) -> TextEdit {
        let first = lines[0].range.location
        var text = "", start = selection.location, end = NSMaxRange(selection)
        for (index, line) in lines.enumerated() {
            let new = change(line.text)
            text += index < lines.count - 1 ? new + line.lineBreak : new
            let delta = new.utf16.count - line.range.length
            func moved(_ position: Int, original: Int, keepsLineStart: Bool) -> Int {
                if original < line.range.location || (keepsLineStart && original == line.range.location) { return position }
                // Removed characters before the position: never past the start of the line.
                return position + max(delta, line.range.location - original)
            }
            start = moved(start, original: selection.location, keepsLineStart: selection.length > 0)
            end = moved(end, original: NSMaxRange(selection), keepsLineStart: false)
        }
        return TextEdit(range: NSRange(location: first, length: NSMaxRange(lines[lines.count - 1].range) - first), text: text,
                        selection: NSRange(location: start, length: max(0, end - start)))
    }
}
