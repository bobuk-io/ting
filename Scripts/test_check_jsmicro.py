#!/usr/bin/env python3
"""The rules of Scripts/check_jsmicro.py for test results: python3 Scripts/test_check_jsmicro.py"""
import sys
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_jsmicro as check

GOOD = [(suite, "other", "passed") for suite in check.REQUIRED_SUITES] + [(*case, "passed") for case in check.REQUIRED_CASES]


class ResultRules(unittest.TestCase):
    def test_required_suites_and_cases_must_run_and_pass(self):
        self.assertEqual(check.judge(GOOD)[1], [])
        suite, case = check.REQUIRED_CASES[0]
        for results in [
            [r for r in GOOD if r[0] != "CheckCommandTests"],
            GOOD + [("CheckCommandTests", "more", "skipped")],
            GOOD + [("AnyOtherTests", "x", "failed")],
            [r for r in GOOD if r[:2] != (suite, case)],
            [r for r in GOOD if r[:2] != (suite, case)] + [(suite, case, "skipped")],
        ]:
            self.assertNotEqual(check.judge(results)[1], [])

    def test_a_log_that_contradicts_its_total_is_refused(self):
        def log(end, total):
            return (f"Test Case '-[M.S testA]' started.\n{end}"
                    f"Test Suite 'All tests' passed at 2026-12-31 10:00:00.000.\n\t Executed {total} in 0.1 (0.1) seconds\n")
        passed = "Test Case '-[M.S testA]' passed (0.1 seconds).\n"
        self.assertEqual(check.xctest_results(log(passed, "1 test, with 0 failures (0 unexpected)")), [("S", "testA", "passed")])
        skipped = "Test Case '-[M.S testA]' skipped (0.1 seconds).\n"
        self.assertEqual(check.xctest_results(log(skipped, "1 test, with 1 test skipped and 0 failures (0 unexpected)")), [("S", "testA", "skipped")])
        for text in ["", passed, log("", "1 test, with 0 failures"), log(passed, "2 tests, with 0 failures")]:
            with self.assertRaises(check.CheckFailed):
                check.xctest_results(text)
        case = '<testcase classname="M.S" name="a()">{}</testcase>'
        def xml(inner, total=1):
            return f'<testsuites><testsuite tests="{total}">{case.format(inner)}</testsuite></testsuites>'
        self.assertEqual(check.swift_testing_results(xml("<skipped />")), [("S", "a()", "skipped")])
        for text in ["", "<other/>", xml("", 2), xml("<new />")]:
            with self.assertRaises(check.CheckFailed):
                check.swift_testing_results(text)


if __name__ == "__main__":
    unittest.main()
