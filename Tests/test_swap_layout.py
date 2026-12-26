"""Regression checks for the Swap EN ↔ RU Letters gallery micro-app.

Runs the listed YAML through the built `ting-micro` with a mock selection. It reads no real
selection, sends no keys and keeps TING_CONFIG in a temporary folder.

    swift build --product ting-micro && python3 Tests/test_swap_layout.py

Set TING_MICRO to test another build of the tool.
"""

import hashlib
import json
import os
import subprocess
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GALLERY = ROOT / "docs/micro-apps/gallery"
MICRO_APP = GALLERY / "swap-layout.yaml"
TING_MICRO = Path(os.environ.get("TING_MICRO", ROOT / ".build/debug/ting-micro"))

SYMBOL_KEYS = list(zip("[];',.", "хъжэбю")) + list(zip('{}:"<>', "ХЪЖЭБЮ"))


class SwapLayoutTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not TING_MICRO.is_file():
            raise AssertionError(f"{TING_MICRO} is missing: run swift build --product ting-micro")
        cls.folder = tempfile.TemporaryDirectory(prefix="ting-swap-layout-")
        cls.addClassCleanup(cls.folder.cleanup)
        cls.environment = {**os.environ, "TING_CONFIG": str(Path(cls.folder.name) / "config.json")}

    def ting_micro(self, *arguments):
        return subprocess.run(
            [str(TING_MICRO), *arguments], env=self.environment, cwd=self.folder.name,
            stdin=subprocess.DEVNULL, capture_output=True, encoding="utf-8", timeout=60)

    def swap(self, selection):
        result = self.ting_micro("run", str(MICRO_APP), "--context", f"selection.text={selection}")
        self.assertEqual(result.returncode, 0, result.stderr)
        # The tool ends a non-empty result with one newline of its own.
        return result.stdout.removesuffix("\n")

    def assert_swaps(self, cases):
        with ThreadPoolExecutor(max_workers=4) as pool:
            results = list(pool.map(self.swap, [selection for selection, _ in cases]))
        for (selection, expected), result in zip(cases, results):
            with self.subTest(selection=selection):
                self.assertEqual(result, expected)

    def test_file_passes_check(self):
        result = self.ting_micro("check", str(MICRO_APP))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_words_swap_in_both_directions(self):
        pairs = [("ghbdtn", "привет"), ("hello", "руддщ"), ("k.,jdm", "любовь"),
                 ("'nj", "это"), ("K><JDM", "ЛЮБОВЬ")]
        self.assert_swaps(pairs + [(ru, en) for en, ru in pairs])

    def test_each_symbol_key_follows_the_direction_of_the_letters(self):
        self.assert_swaps([(f"f{en}", f"а{ru}") for en, ru in SYMBOL_KEYS]
                          + [(f"а{ru}", f"f{en}") for en, ru in SYMBOL_KEYS])

    def test_mixed_text_swaps_letters_only(self):
        symbols = "".join(en for en, _ in SYMBOL_KEYS)
        extra = "".join(ru for _, ru in SYMBOL_KEYS)
        self.assert_swaps([
            ("ghbdtn, руддщ!", "привет, hello!"),
            (f"ghbdtn {symbols} руддщ", f"привет {symbols} hello"),
            (f"hello {extra}", f"руддщ {extra}"),
        ])

    def test_real_punctuation_becomes_letters_and_does_not_come_back(self):
        self.assert_swaps([
            ("ghbdtn,", "приветб"), ("ghbdtn.", "приветю"),
            ("привет,", "ghbdtn,"), ("привет.", "ghbdtn."),
        ])

    def test_yo_stays_unchanged(self):
        self.assert_swaps([("ё", "ё"), ("Ё", "Ё"), ("ёлка Ёж", "ёkrf Ё;"), ("ghbdtn ёЁ", "привет ёЁ")])

    def test_text_without_letters_stays_unchanged(self):
        self.assert_swaps([(text, text) for text in ["", " ", "123", "[];',.{}:\"<>", "42, 7. (!?) €"]])

    def test_listing_matches_the_file(self):
        listings = json.loads((GALLERY / "catalog.json").read_text(encoding="utf-8"))["listings"]
        listing, = [entry for entry in listings if entry["id"] == "swap-layout"]
        self.assertEqual(listing["sha256"], hashlib.sha256(MICRO_APP.read_bytes()).hexdigest())
        self.assert_mentions(listing["description"], [
            "Mixed text swaps letters only", "Ё and ё stay unchanged",
            "commas and periods to б and ю", "second run may not restore punctuation"])
        self.assert_mentions(listing["dataAccess"], ["selected text", "No network requests"])
        self.assert_mentions(listing["requirements"], ["Accessibility", "editable selection", "python3"])

    def test_documentation_covers_the_caveats(self):
        self.assert_mentions(MICRO_APP.read_text(encoding="utf-8"), [
            "EN → RU maps , . to б ю", "Two runs may alter punctuation", "Keeps ё"])
        readme = (GALLERY / "README.md").read_text(encoding="utf-8")
        self.assertIn("(swap-layout.yaml)", readme)
        section = readme.split("## Swap EN ↔ RU Letters\n", 1)[1].split("\n## ", 1)[0]
        self.assert_mentions(section, [
            "The selection sets the direction", "`ghbdtn, руддщ!` → `привет, hello!`",
            "`ё` and `Ё` stay unchanged", "commas and periods into `б` and `ю`",
            "`ghbdtn,` → `приветб`", "Running twice may not restore punctuation"])

    def assert_mentions(self, text, phrases):
        text = " ".join(text.split())
        for phrase in phrases:
            with self.subTest(phrase=phrase):
                self.assertIn(phrase, text)


if __name__ == "__main__":
    unittest.main()
