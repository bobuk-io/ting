"""Regression checks for the Swap Keyboard Layouts gallery micro-app.

Takes the Swift step out of the listed YAML, unchanged, and compiles it with stand-ins for the
two system calls that depend on this Mac: the list of enabled layouts and the keyboard type. The
layouts themselves are the real ones that ship with macOS, so the result does not depend on which
are enabled. Nothing enables, selects or changes an input source, reads a selection or sends keys.

    swift build --product ting-micro && python3 Tests/test_swap_layout.py

Set TING_MICRO to test another build of the tool.
"""

import hashlib
import json
import os
import subprocess
import tempfile
import textwrap
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GALLERY = ROOT / "docs/micro-apps/gallery"
MICRO_APP = GALLERY / "swap-layout.yaml"
TING_MICRO = Path(os.environ.get("TING_MICRO", ROOT / ".build/debug/ting-micro"))

ABC = "com.apple.keylayout.ABC"
RUSSIAN = "com.apple.keylayout.Russian"
RUSSIAN_PC = "com.apple.keylayout.RussianWin"
UKRAINIAN = "com.apple.keylayout.Ukrainian-PC"  # "Ukrainian" in System Settings
ANSI, ISO = "40", "41"

SYMBOL_KEYS = list(zip("[];',.", "хъжэбю")) + list(zip('{}:"<>', "ХЪЖЭБЮ"))

# Declarations of the module win over the imported ones, so the step calls these.
FIXED_SYSTEM = """
import Carbon
import Foundation

private let fixed = ProcessInfo.processInfo.environment

func LMGetKbdType() -> UInt8 { UInt8(fixed["TEST_KEYBOARD"]!)! }

func TISCreateInputSourceList(_ filter: CFDictionary?, _ all: Bool) -> Unmanaged<CFArray>? {
    let sources = fixed["TEST_LAYOUTS"]!.split(separator: ",").map { id -> TISInputSource in
        let byID = [kTISPropertyInputSourceID as String: String(id)] as CFDictionary
        // `true` also lists the layouts that are installed but not enabled.
        let found = Carbon.TISCreateInputSourceList(byID, true)?.takeRetainedValue() as? [TISInputSource]
        guard let source = found?.first else { fatalError("macOS has no layout \\(id)") }
        return source
    }
    return Unmanaged.passRetained(sources as CFArray)
}
"""


def swift_step():
    text = MICRO_APP.read_text(encoding="utf-8")
    code = text.split("  - swift: |\n", 1)[1].split("\n    stdin:", 1)[0]
    return textwrap.dedent(code) + "\n"


class SwapLayoutTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory(prefix="ting-swap-layout-")
        cls.addClassCleanup(folder.cleanup)
        cls.folder = Path(folder.name)
        (cls.folder / "main.swift").write_text(swift_step(), encoding="utf-8")
        (cls.folder / "FixedSystem.swift").write_text(FIXED_SYSTEM, encoding="utf-8")
        cls.program = cls.folder / "swap"
        built = subprocess.run(
            ["/usr/bin/swiftc", "main.swift", "FixedSystem.swift", "-o", str(cls.program)],
            cwd=cls.folder, stdin=subprocess.DEVNULL, capture_output=True, encoding="utf-8", timeout=120)
        if built.returncode != 0:
            raise AssertionError(built.stderr)

    def run_step(self, selection, layouts, keyboard=ANSI, **variables):
        environment = {key: value for key, value in os.environ.items()
                       if key not in ("SWAP_LAYOUT_A", "SWAP_LAYOUT_B")}
        environment.update(TEST_LAYOUTS=",".join(layouts), TEST_KEYBOARD=keyboard, **variables)
        return subprocess.run([str(self.program)], env=environment, input=selection,
                              capture_output=True, encoding="utf-8", timeout=30)

    def assert_swaps(self, other, cases, keyboard=ANSI):
        with ThreadPoolExecutor(max_workers=4) as pool:
            results = list(pool.map(lambda case: self.run_step(case[0], [ABC, other], keyboard), cases))
        for (selection, expected), result in zip(cases, results):
            with self.subTest(layout=other, keyboard=keyboard, selection=selection):
                self.assertEqual((result.returncode, result.stdout), (0, expected), result.stderr)

    def assert_swaps_both_ways(self, other, pairs, keyboard=ANSI):
        self.assert_swaps(other, pairs + [(b, a) for a, b in pairs], keyboard)

    def test_russian_words_swap_in_both_directions(self):
        pairs = [("ghbdtn", "привет"), ("hello", "руддщ"), ("k.,jdm", "любовь"),
                 ("'nj", "это"), ("K><JDM", "ЛЮБОВЬ")]
        self.assert_swaps_both_ways(RUSSIAN, pairs)
        self.assert_swaps_both_ways(RUSSIAN_PC, pairs)

    def test_ukrainian_words_swap_in_both_directions(self):
        self.assert_swaps_both_ways(UKRAINIAN, [("ghbdsn", "привіт"), ("];f", "їжа"), ("'", "'")])

    def test_each_symbol_key_follows_the_direction_of_the_letters(self):
        self.assert_swaps_both_ways(RUSSIAN, [(f"f{en}", f"а{ru}") for en, ru in SYMBOL_KEYS])

    def test_punctuation_follows_the_keys(self):
        self.assert_swaps_both_ways(RUSSIAN_PC, [("ghbdtn? vbh/", "привет, мир.")])
        self.assert_swaps(RUSSIAN_PC, [("ghbdtn,", "приветб"), ("ghbdtn.", "приветю"),
                                       ("hello №", "руддщ №"), ("руддщ №", "hello #")])

    def test_yo_uses_its_own_key(self):
        self.assert_swaps_both_ways(RUSSIAN, [("\\krf", "ёлка"), ("|krf", "Ёлка")])
        # No capital here: with an ANSI keyboard this macOS layout types a Latin Ë (U+00CB).
        self.assert_swaps_both_ways(RUSSIAN_PC, [("`krf", "ёлка")])
        self.assert_swaps_both_ways(RUSSIAN_PC, [("§krf", "ёлка"), ("±krf", "Ёлка")], keyboard=ISO)

    def test_mixed_text_swaps_letters_only(self):
        symbols = "".join(en for en, _ in SYMBOL_KEYS)
        for layout in (RUSSIAN, RUSSIAN_PC):
            self.assert_swaps(layout, [
                ("ghbdtn, руддщ!", "привет, hello!"),
                (f"ghbdtn {symbols} руддщ", f"привет {symbols} hello"),
            ])

    def test_text_without_letters_stays_unchanged(self):
        self.assert_swaps(RUSSIAN_PC, [
            (text, text) for text in ["", " ", "123", "[];',.{}:\"<>", "42, 7. (!?) €", "\n"]])

    def test_three_layouts_need_an_explicit_pair(self):
        layouts = [ABC, RUSSIAN_PC, UKRAINIAN]
        result = self.run_step("ghbdsn", layouts)
        self.assertEqual((result.returncode, result.stdout), (1, ""))
        assert_mentions(self, result.stderr, ["SWAP_LAYOUT_A", "SWAP_LAYOUT_B", *layouts])

        result = self.run_step("ghbdsn", layouts, SWAP_LAYOUT_A=ABC, SWAP_LAYOUT_B=UKRAINIAN)
        self.assertEqual((result.returncode, result.stdout), (0, "привіт"), result.stderr)

    def test_unusable_pairs_are_refused(self):
        cases = [([ABC], {}), ([ABC, RUSSIAN], {"SWAP_LAYOUT_A": ABC}),
                 ([ABC, RUSSIAN], {"SWAP_LAYOUT_A": ABC, "SWAP_LAYOUT_B": ABC}),
                 ([ABC, RUSSIAN], {"SWAP_LAYOUT_A": ABC, "SWAP_LAYOUT_B": UKRAINIAN})]
        for layouts, variables in cases:
            with self.subTest(layouts=layouts, variables=variables):
                result = self.run_step("ghbdsn", layouts, **variables)
                self.assertEqual((result.returncode, result.stdout), (1, ""))


class SwapLayoutListingTests(unittest.TestCase):
    def test_file_passes_check(self):
        if not TING_MICRO.is_file():
            self.fail(f"{TING_MICRO} is missing: run swift build --product ting-micro")
        with tempfile.TemporaryDirectory(prefix="ting-swap-layout-") as folder:
            result = subprocess.run(
                [str(TING_MICRO), "check", str(MICRO_APP)], cwd=folder,
                env={**os.environ, "TING_CONFIG": str(Path(folder) / "config.json")},
                stdin=subprocess.DEVNULL, capture_output=True, encoding="utf-8", timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_the_step_gets_the_selection_and_replaces_it(self):
        text = MICRO_APP.read_text(encoding="utf-8")
        self.assertIn("\n    stdin: ${context.selection.text}\n", text)
        self.assertTrue(text.endswith("\noutput:\n  to: [app]\n"))

    def test_listing_matches_the_file(self):
        listings = json.loads((GALLERY / "catalog.json").read_text(encoding="utf-8"))["listings"]
        listing, = [entry for entry in listings if entry["id"] == "swap-layout"]
        self.assertEqual(listing["title"], "Swap Keyboard Layouts")
        self.assertEqual(listing["sha256"], hashlib.sha256(MICRO_APP.read_bytes()).hexdigest())
        self.assertEqual(listing["minimumTingVersion"], "0.8.0")  # the first with Swift steps
        assert_mentions(self, listing["description"], [
            "Mixed text swaps letters only", "commas and periods to б and ю",
            "Running twice may not restore punctuation"])
        assert_mentions(self, listing["dataAccess"], [
            "enabled macOS keyboard layouts", "selected text", "No network requests"])
        assert_mentions(self, listing["requirements"], [
            "Accessibility", "editable text", "Command Line Tools", "two enabled keyboard layouts"])

    def test_documentation_covers_the_caveats(self):
        readme = (GALLERY / "README.md").read_text(encoding="utf-8")
        self.assertIn("[Swap Keyboard Layouts](swap-layout.yaml)", readme)
        self.assertNotIn("Swap EN ↔ RU", readme + (ROOT / "CONTRIBUTORS.md").read_text(encoding="utf-8"))
        section = readme.split("## Swap Keyboard Layouts\n", 1)[1].split("\n## ", 1)[0]
        assert_mentions(self, section, [
            "Letters unique to each layout set the direction", "`ghbdtn, руддщ!` → `привет, hello!`",
            "`ghbdtn? vbh/` ↔ `привет, мир.`", "commas and periods become `б` and `ю`",
            "Running twice may not restore punctuation", "SWAP_LAYOUT_A", "SWAP_LAYOUT_B"])


def assert_mentions(test, text, phrases):
    text = " ".join(text.split())
    for phrase in phrases:
        with test.subTest(phrase=phrase):
            test.assertIn(phrase, text)


if __name__ == "__main__":
    unittest.main()
