#!/usr/bin/env python3
"""The source contract of launcha's Return action: `python3 Scripts/test_launcha_return_contract.py`.

One description per result kind reaches the row, the footer, the actions menu and the accessibility
texts. This reads only sources; LaunchaReturnActionTests and LaunchaReturnLayoutTests prove the behavior.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

VERBS = {
    "app": {"open"}, "file": {"open"}, "window": {"switchTo"},
    "lowkeySite": {"open"}, "settingsPane": {"open"}, "shortcut": {"run"}, "widget": {"toggle"},
    "micro": {"run", "showError"}, "calculation": {"copy"}, "quicklink": {"open"},
}
# `Kind.builtin` takes the verb of its `BuiltinAction`.
BUILTIN_VERBS = {
    "clipbawd": {"open"}, "schedule": {"open"}, "chatta": {"open"}, "chattaWithoutHistory": {"open"},
    "emojja": {"open"}, "lingva": {"open"}, "scratchpad": {"open"}, "poppa": {"fire"}, "windows": {"open"},
    "launcha": {"open"}, "gallery": {"open"},
}


def source(path):
    return (ROOT / path).read_text(encoding="utf-8")


def block(text, start):
    """The braces that follow `start`, with what is between them."""
    begin = text.index("{", text.index(start))
    depth = 0
    for index in range(begin, len(text)):
        depth += {"{": 1, "}": -1}.get(text[index], 0)
        if depth == 0:
            return text[begin:index + 1]
    raise AssertionError(f"no end of {start}")


def verbs(mapping):
    """The verbs of each `case` of a `returnAction` switch, one entry per case."""
    cases = re.split(r"^\s*case \.", mapping, flags=re.M)[1:]
    return [(re.match(r"\w+", case)[0], set(re.findall(r"\.init\(\.(\w+)", case))) for case in cases]


class LaunchaReturnContract(unittest.TestCase):
    model = source("Sources/Ting/Launcha/LaunchaModel.swift")
    view = source("Sources/Ting/Launcha/LaunchaView.swift")

    def test_every_kind_has_its_own_action(self):
        kinds = re.findall(r"^\s*case (\w+)", block(self.model, "enum Kind: Equatable"), re.M)
        self.assertEqual(set(kinds), set(VERBS) | {"builtin"}, "a new kind needs a verb here, in the app and in the tests")
        mapping = block(self.model, "var returnAction: LaunchaReturnAction {")
        self.assertNotRegex(mapping, r"\bdefault\b|@unknown", "the compiler must ask for a new kind")
        self.assertIn("case .builtin(let action): action.returnAction", mapping)
        cases = verbs(mapping)
        self.assertEqual(len(cases), len(kinds), "one entry per kind")
        self.assertEqual(dict(cases), VERBS | {"builtin": set()})

    def test_every_builtin_action_has_its_own_action(self):
        actions = re.findall(r"^\s*case (\w+)", block(source("Sources/TingCore/Config.swift"), "public enum BuiltinAction"), re.M)
        self.assertEqual(set(actions), set(BUILTIN_VERBS), "a new action needs a verb here, in the app and in the tests")
        mapping = block(source("Sources/TingCore/BuiltinActionMetadata.swift"), "var returnAction: LaunchaReturnAction {")
        self.assertNotRegex(mapping, r"\bdefault\b|@unknown", "the compiler must ask for a new action")
        cases = verbs(mapping)
        self.assertEqual(len(cases), len(actions), "one entry per action")
        self.assertEqual(dict(cases), BUILTIN_VERBS)

    def test_one_description_reaches_every_place(self):
        actions = block(self.view, "static func actions(model: LaunchaModel")
        self.assertIn("LaunchaState(returnAction: model.selectedRow?.kind.returnAction", actions)
        launcha = block(source("Sources/TingCore/PanelActions.swift"), "public static func launcha(")
        for part in (".title", ".label", ".spoken", "LaunchaReturnAction.keys"):
            self.assertIn(part, launcha)
        self.assertNotIn('"Open"', launcha)
        self.assertIn("LaunchaReturnAction.searchHelp(model.selectedRow?.kind.returnAction", self.view)
        row = block(self.view, "private struct ResultRow: View")
        self.assertIn(".accessibilityHint(row.kind.returnAction.statement)", row)
        self.assertIn("LaunchaReturnHint(action: row.kind.returnAction)", row)
        self.assertNotIn("arrow.up.right", row, "the hint replaced the icon")
        update = block(source("Sources/Ting/Launcha/LaunchaSearchField.swift"), "func updateNSView(")
        self.assertIn("setAccessibilityHelp(accessibilityHelp)", update)

    def test_the_kit_draws_the_hint_and_the_row(self):
        hint = block(self.view, "struct LaunchaReturnHint: View")
        self.assertRegex(hint, r"ShortcutFooter\(\[ShortcutHint\(")
        self.assertIn(".allowsHitTesting(false)", hint)
        self.assertIn(".accessibilityHidden(true)", hint)
        self.assertNotRegex(hint, r"\bButton\b")
        row = block(self.view, "private struct ResultRow: View")
        self.assertIn("PickerRow(selected: selected, focused: false, palette:", row)
        self.assertIn(".focusable(false)", row)
        self.assertIn("LaunchaReturnHint.columnWidth(scale: scale)", self.view)

    def test_a_long_name_is_still_cut_in_the_middle(self):
        title = self.view[self.view.index("Text(title)"):]
        self.assertIn(".lineLimit(1).truncationMode(.middle)", title[:title.index("if let preview")])

    def test_the_readme_explains_the_preview(self):
        readme = source("README.md")
        entry = next(line for line in readme.splitlines() if line.startswith("- **Launcha:**"))
        for example in ("what `Return` will do", "`↩ Open`", "`↩ Run`", "`↩ Switch to`", "`↩ Copy`"):
            self.assertIn(example, entry)
        self.assertIn("press `Return`", entry, "the instructions stay")
        self.assertIn("`⌘↓` jumps to the first file", entry)


if __name__ == "__main__":
    unittest.main()
