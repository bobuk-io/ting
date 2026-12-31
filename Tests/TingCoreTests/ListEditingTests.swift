import Foundation
import Testing
@testable import TingCore

/// Texts are written with the selection in them: "|" is the caret, "[[" and "]]" a selection.
@Suite struct ListEditingTests {
    private func parse(_ marked: String) -> (String, NSRange) {
        var text = marked
        func take(_ mark: String) -> Int? {
            let range = (text as NSString).range(of: mark)
            guard range.location != NSNotFound else { return nil }
            text = (text as NSString).replacingCharacters(in: range, with: "")
            return range.location
        }
        if let caret = take("|") { return (text, NSRange(location: caret, length: 0)) }
        let start = take("[[")!, end = take("]]")!
        return (text, NSRange(location: start, length: end - start))
    }

    private func run(_ edit: (String, NSRange) -> TextEdit?, _ marked: String) -> String? {
        let (text, selection) = parse(marked)
        guard let edit = edit(text, selection) else { return nil }
        let result = NSMutableString(string: (text as NSString).replacingCharacters(in: edit.range, with: edit.text))
        if edit.selection.length == 0 {
            result.insert("|", at: edit.selection.location)
        } else {
            result.insert("]]", at: NSMaxRange(edit.selection))
            result.insert("[[", at: edit.selection.location)
        }
        return result as String
    }
    private func newline(_ text: String) -> String? { run({ ListEditing.newline(in: $0, selection: $1) }, text) }
    private func indent(_ text: String) -> String? { run({ ListEditing.indent(in: $0, selection: $1) }, text) }
    private func outdent(_ text: String) -> String? { run({ ListEditing.outdent(in: $0, selection: $1) }, text) }

    private func delete(_ text: String) -> String? { run({ ListEditing.deleteBackward(in: $0, selection: $1) }, text) }

    @Test(arguments: [
        ("- a|", "- a\n- |"), ("-   a|", "-   a\n-   |"), ("1. a|", "1. a\n2. |"), ("9) a|", "9) a\n10) |"),
        ("  - a|", "  - a\n  - |"), ("\t- a|", "\t- a\n\t- |"), ("  2. a|\nb", "  2. a\n  3. |\nb"),
        ("- one| two", "- one\n- | two"), ("- |one", "- \n- |one"), ("- o[[n]]e", "- o\n- |e"), ("- a[[b\n- c]]d", "- a\n- |d"),
        ("- 👍 привет|", "- 👍 привет\n- |"), ("a\r\n- b|", "a\r\n- b\n- |"), ("- [x] a|", "- [x] a\n- |"),
        ("  plain|", "  plain\n  |"), ("\tpl|ain", "\tpl\n\t|ain"), ("  |", "  \n  |"),
        // The numbers that are there stay, chosen or not.
        ("1. a|\n2. b\n1. c", "1. a\n2. |\n2. b\n1. c"), ("1. a\n7. b|\n3. c", "1. a\n7. b\n8. |\n3. c"),
    ]) func returnContinues(_ before: String, _ after: String) { #expect(newline(before) == after) }

    @Test(arguments: ["|", "a|", "|- a", "-| a", " | - a", "-|", "-a|", "---|", "1.|", "3.14 pi|", "2026. Plans|", "a - b|", " |  plain",
                      "* a|", "• a|", "- a\n|"])
    func returnIsPlain(_ text: String) { #expect(newline(text) == nil) }

    /// Wherever the caret is in it.
    @Test(arguments: ["- ", "1. ", "12) ", "    - ", "  3. ", "\t- ", "-   "])
    func returnAndDeleteClearAnEmptyItem(_ item: String) {
        for (above, below) in [("", ""), ("- a\n", ""), ("1. a\n", "\n3. b"), ("a\r\n", "\r\nb")] {
            for column in 0...item.count {
                let text = above + item.prefix(column) + "|" + item.dropFirst(column) + below
                #expect(newline(text) == above + "|" + below)
                // Behind a digit ⌫ edits the number.
                let isInNumber = item.prefix(column).last?.isNumber == true
                #expect(delete(text) == (isInNumber ? nil : above + "|" + below))
            }
        }
    }

    @Test(arguments: ["|", "- a|", "- |a", "|- a", "-|", "1.|", "1. a\n|2. b", "  a|", "- a\n|", "[[- ]]", "  |", "  |a", "* |"])
    func deleteIsPlain(_ text: String) { #expect(delete(text) == nil) }

    @Test(arguments: [
        // Below the text of the item above.
        ("- a\n- b|\n- c", "- a\n  - b|\n- c"), ("10. a\n- b|", "10. a\n    - b|"),
        ("1. a\n   - x\n2. b|", "1. a\n   - x\n   2. b|"), ("1. a\n   - x\n   - y|", "1. a\n   - x\n     - y|"),
        ("- a\n - b|", "- a\n  - b|"),
        // Two spaces.
        ("- a|", "  - a|"), ("|- a", "  |- a"), ("- a\n  - b|", "- a\n    - b|"),
        ("1. a\n\n2. b|", "1. a\n\n  2. b|"), ("- a\n\t- b|", "- a\n\t  - b|"),
        // Text that is no item: four spaces, whatever is above.
        ("|", "    |"), ("a|b", "    a|b"), ("a[[b]]c", "    a[[b]]c"), ("  a|", "      a|"), ("\ta|", "\t    a|"),
        ("1. a\n|", "1. a\n    |"), ("1. a\nmore|", "1. a\n    more|"), ("- a\n  more|", "- a\n      more|"),
        // Several lines, all as far.
        ("[[a\n\nb]]", "[[    a\n\n    b]]"), ("x\n[[a\nb\n]]c", "x\n[[    a\n    b\n]]c"), ("a[[b\r\nc]]d", "    a[[b\r\n    c]]d"),
        ("1. a\n[[\n- b\nc]]", "1. a\n[[\n  - b\n  c]]"),
        ("1. a\n[[2. b\n   - x]]\n3. c", "1. a\n[[   2. b\n      - x]]\n3. c"),
    ]) func tabIndents(_ before: String, _ after: String) { #expect(indent(before) == after) }

    /// Only the first item of a sublist, and only a number that counted on from the one above.
    @Test(arguments: [
        ("1. a\n2. |", "1. a\n   1. |"), ("1. a\n2. b|\n3. c", "1. a\n   1. b|\n3. c"), ("9) a\n10) b|", "9) a\n   1) b|"),
        ("9. a\n|10. b", "9. a\n   |1. b"), ("1. a\nmore\n2. b|", "1. a\nmore\n   1. b|"), ("1. a\n   1. x\n   2. y|", "1. a\n   1. x\n      1. y|"),
        ("1. a\n7. b|", "1. a\n   7. b|"), ("2. a\n1. b|", "2. a\n   1. b|"), ("- a\n2. b|", "- a\n  2. b|"),
        ("1. a\n   1. x\n2. b|", "1. a\n   1. x\n   2. b|"), ("1. a\n\n2. b|", "1. a\n\n  2. b|"), ("2. a|", "  2. a|"),
        ("1. a\n[[2. b\n3. c]]", "1. a\n[[   2. b\n   3. c]]"),
    ]) func tabStartsASublistAtOne(_ before: String, _ after: String) { #expect(indent(before) == after) }

    @Test(arguments: [
        ("1. a\n   - b|", "1. a\n- b|"), ("1. a\n   - b\n     - c|", "1. a\n   - b\n   - c|"), ("- a\n    - b|", "- a\n- b|"),
        ("  - a|", "- a|"), ("|  - a", "|- a"), ("   - a|", " - a|"), (" a|", "a|"), ("\t\ta|", "\ta|"), ("- a\n\t- b|", "- a\n- b|"), ("\t- a|", "  - a|"), ("- a\n  - b\n\t- c|", "- a\n  - b\n  - c|"),
        ("[[  a\n\n  b\nc]]", "[[a\n\nb\nc]]"), ("    a|", "a|"), ("      a|", "  a|"), ("1. a\n    more|", "1. a\nmore|"), ("- a\n  - b\n      c|", "- a\n  - b\n  c|"), ("  a[[b\r\n  c]]d", "a[[b\r\nc]]d"),
        ("1. a\n[[   2. b\n      - x]]", "1. a\n[[2. b\n   - x]]"),
    ]) func backtabOutdents(_ before: String, _ after: String) { #expect(outdent(before) == after) }

    /// Into a sublist that is there already.
    @Test(arguments: [
        ("1. a\n   1. x\n   2. y\n2. b|", "1. a\n   1. x\n   2. y\n   3. b|"), ("1. a\n   5. x\n2. b|", "1. a\n   5. x\n   6. b|"),
        ("1. a\n   1. x\n      1. y\n2. b|", "1. a\n   1. x\n      1. y\n   2. b|"), ("1. a\n   3) x\n|2. b", "1. a\n   3) x\n   |4) b"),
        ("1. a\n   1. x\n   2. y\n7. b|", "1. a\n   1. x\n   2. y\n   7. b|"),
    ]) func tabCountsOnInTheSublist(_ before: String, _ after: String) { #expect(indent(before) == after) }

    /// All the way out and in again, one level at a time.
    @Test func theLastItemOfADeepListComesBack() {
        let steps = ["2. e|", "   6. e|", "      2. e|", "         1. e|"].map { "1. a\n   4. b\n   5. c\n      1. d\n" + $0 }
        for (outer, inner) in zip(steps, steps.dropFirst()) {
            #expect(indent(outer) == inner)
            #expect(outdent(inner) == outer)
        }
    }

    /// Only a number that counted on in the sublist, or the 1 it starts with.
    @Test(arguments: [
        ("1. a\n   1. |", "1. a\n2. |"), ("1. a\n   1. x\n   2. |", "1. a\n   1. x\n2. |"), ("1. a\n   1. x\n   2. y|\n3. c", "1. a\n   1. x\n2. y|\n3. c"),
        ("9. a\n   |1. b", "9. a\n|10. b"), ("9. a\n |  1. b", "9. a\n|10. b"), ("9. a\n   1. b|", "9. a\n10. b|"), ("1. a\n\t1. b|", "1. a\n2. b|"),
        ("1. a\n   1. x\n      1. y|", "1. a\n   1. x\n   2. y|"), ("1. a\n   - x\n     - y\n   1. b|", "1. a\n   - x\n     - y\n1. b|"),
        ("1. a\n   7. b|", "1. a\n7. b|"), ("1. a\n   1. x\n   5. y|", "1. a\n   1. x\n5. y|"), ("- a\n  1. b|", "- a\n1. b|"),
        ("1. a\n   - b|", "1. a\n- b|"), ("1. a\n\n   1. b|", "1. a\n\n 1. b|"), ("1. a\n[[   1. b\n   2. c]]", "1. a\n[[1. b\n2. c]]"),
    ]) func backtabCountsOnInTheOuterList(_ before: String, _ after: String) { #expect(outdent(before) == after) }

    @Test(arguments: ["1. a\n2. |", "9. a\n10. b|", "9. a\n|10. b", "1. a\n   1. x\n   2. y|", "1. a\n7. b|",
                      "1. a\n\t1. x\n\t2. y|", "- a\n\t- x\n\t- b|", "\t- a|", "\ta|", "\t|"])
    func backtabUndoesTab(_ text: String) { #expect(indent(text).flatMap(outdent) == text) }

    @Test(arguments: ["|", "- a|", "[[a\nb]]"])
    func backtabHasNothingToDo(_ text: String) { #expect(outdent(text) == nil) }

    /// Any caret or selection gives an edit inside the text, and only its own lines change.
    @Test func editsStayInsideTheText() {
        for text in ["", "\n", "- ", "\t- a\n\t- \n", "1. 👍\r\n  2) b\n\n", "- [ ] a\n\t\n  x", "9. a\n\t3. b\n10. c"] {
            let source = text as NSString, length = source.length
            for start in 0...length { for end in start...length {
                let selection = NSRange(location: start, length: end - start), lines = source.lineRange(for: selection)
                for edit in [ListEditing.newline, ListEditing.deleteBackward, ListEditing.indent, ListEditing.outdent] as [(String, NSRange) -> TextEdit?] {
                    guard let edit = edit(text, selection) else { continue }
                    #expect(edit.range.location >= lines.location && NSMaxRange(edit.range) <= NSMaxRange(lines))
                    let after = length - edit.range.length + (edit.text as NSString).length
                    #expect(NSMaxRange(edit.selection) <= after, "\(text.debugDescription) \(selection)")
                }
            } }
        }
    }
}
