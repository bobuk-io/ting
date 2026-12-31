#!/usr/bin/env python3
"""The checks of JavaScript micro-apps that the plain commands do not make.

  Scripts/check_jsmicro.py build    a build from nothing, without a warning
  Scripts/check_jsmicro.py test     the whole `swift test` from nothing, without a warning, and proof that
                                    the suites of JavaScript micro-apps ran in full
  Scripts/check_jsmicro.py bundle   package Ting.app with Developer ID, then validate that very bundle

build and test use a scratch folder of their own that starts empty, because a cached compilation does not
repeat its warnings. Every mode checks the locked BobukKit before and after. The output of each command and
the results are in .build/jsmicro/<mode>/, which each run starts empty. Nothing is published, notarized
or installed.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUNDLE_FOLDER = ROOT / "build/jsmicro"
LOCKED = "--force-resolved-versions"
WARNING = re.compile(r"\bwarning:", re.I)

REQUIRED_SUITES = [
    "MicroAppJavaScriptTests", "MicroAppScriptShadowingTests", "CheckCommandTests", "MicroAppCLITests",
    "MicroAppJavaScriptEngineTests", "WidgetMicroSourceTests", "ContributorsTests",
]
REQUIRED_CASES = [
    ("MicroAppJavaScriptEngineTests", "testCancelKillsAnEndlessLoop"),
    ("MicroAppJavaScriptEngineTests", "testTheTimeLimitKillsAnEndlessLoop"),
    ("MicroAppJavaScriptEngineTests", "testTheHelperExitsWhenItsParentIsGone"),
    ("MicroAppJavaScriptTests", "theApprovalWarningAndTheDocumentsStateTheSameLimits()"),
    ("ContributorsTests", "newPullRequestsAreCreditedInTheRowOfTheirAuthor()"),
]


class CheckFailed(Exception):
    pass


class Runner:
    def __init__(self, mode):
        self.logs = ROOT / ".build/jsmicro" / mode
        shutil.rmtree(self.logs, ignore_errors=True)
        self.logs.mkdir(parents=True)

    def run(self, name, command, env=None, timeout=1500):
        """Both output streams go to one log. A failure, a timeout or a warning ends the check."""
        log = self.logs / f"{name}.log"
        shown = [str(part) if "\n" not in str(part) else "<script>" for part in command]
        print(f"==> {name}: {' '.join(shown)}", flush=True)
        start = time.monotonic()
        with log.open("wb") as output:
            try:
                status = subprocess.run(command, cwd=ROOT, env=env, stdin=subprocess.DEVNULL, stdout=output,
                                        stderr=subprocess.STDOUT, timeout=timeout).returncode
            except subprocess.TimeoutExpired:
                status = f"timeout after {timeout} s"
        text = log.read_text(encoding="utf-8", errors="replace")
        print(f"    exit {status}, {time.monotonic() - start:.0f} s, {log.relative_to(ROOT)}", flush=True)
        if status != 0:
            raise CheckFailed(f"{name} failed ({status}):\n" + "\n".join(text.splitlines()[-40:]))
        warnings = [line for line in text.splitlines() if WARNING.search(line)]
        if warnings:
            raise CheckFailed(f"{name} gave {len(warnings)} warnings:\n" + "\n".join(warnings[:40]))
        return text


class LockedKit:
    """The locked kit is intact and Package.resolved is the same file before and after."""

    def __init__(self, runner):
        self.runner = runner

    def __enter__(self):
        if not (ROOT / ".build/checkouts/BobukKit").is_dir() or not (ROOT / ".build/workspace-state.json").is_file():
            self.runner.run("kit-locked", ["Scripts/update_bobukkit.sh", "--locked"])
        self.runner.run("kit-before", ["Scripts/update_bobukkit.sh", "--check"])
        self.lock = (ROOT / "Package.resolved").read_bytes()

    def __exit__(self, kind, error, trace):
        problem = None
        if (ROOT / "Package.resolved").read_bytes() != self.lock:
            problem = "Package.resolved changed during the check"
        try:
            self.runner.run("kit-after", ["Scripts/update_bobukkit.sh", "--check"])
        except CheckFailed as failed:
            problem = problem or str(failed)
        if problem:
            raise CheckFailed(problem) from error


def fresh_scratch(runner):
    scratch = runner.logs / "scratch"
    if scratch.exists():
        raise CheckFailed(f"{scratch} is not fresh")
    return scratch


# --- build ------------------------------------------------------------------------------------------------

def build(runner):
    scratch = fresh_scratch(runner)
    try:
        text = runner.run("swift-build", ["swift", "build", LOCKED, "--scratch-path", scratch])
    finally:
        shutil.rmtree(scratch, ignore_errors=True)
    if "Build complete!" not in text or "Compiling" not in text:
        raise CheckFailed("the output does not show a complete build")
    print("No warnings in a build from nothing.")


# --- test -------------------------------------------------------------------------------------------------

def xctest_results(log):
    """[(suite, case, status)] of what XCTest says it ran, checked against its own total."""
    ended = re.findall(r"Test Case '-\[\w+\.(\w+) (\w+)\]' (passed|failed|skipped) \(", log)
    started = re.findall(r"Test Case '-\[\w+\.(\w+) (\w+)\]' started", log)
    total = re.search(r"Test Suite 'All tests' (?:passed|failed) at .*\n\s*Executed (\d+) tests?, with "
                      r"(?:(\d+) tests? skipped and )?(\d+) failures?", log)
    if not total:
        raise CheckFailed("the log has no XCTest total")
    skipped = sum(status == "skipped" for _, _, status in ended)
    if sorted(started) != sorted(case[:2] for case in ended) or (len(ended), skipped) != (int(total[1]), int(total[2] or 0)):
        raise CheckFailed(f"XCTest started {len(started)} and ended {len(ended)} cases ({skipped} skipped), but its total is: {total[0]}")
    return ended


def swift_testing_results(xml):
    """The same of Swift Testing, from its xUnit file."""
    try:
        root = ET.fromstring(xml)
    except ET.ParseError as error:
        raise CheckFailed(f"the results of Swift Testing are unreadable: {error}") from error
    results = []
    for case in root.iter("testcase"):
        names = (case.get("classname") or "").split(".")
        kinds = {child.tag for child in case}
        if not case.get("name") or not kinds <= {"failure", "error", "skipped"}:
            raise CheckFailed(f"unknown result of Swift Testing: {ET.tostring(case, 'unicode')}")
        status = "failed" if kinds & {"failure", "error"} else "skipped" if kinds else "passed"
        # A test outside of a suite has only its module.
        results.append((names[1] if len(names) > 1 else "", case.get("name"), status))
    suites = list(root.iter("testsuite"))
    if root.tag != "testsuites" or not suites or sum(int(suite.get("tests", -1)) for suite in suites) != len(results):
        raise CheckFailed("the results of Swift Testing do not match their own total")
    return results


def judge(results):
    """The summary of the required suites and cases, and what is wrong with it."""
    lines, problems = [], [f"{suite}.{case} failed" for suite, case, status in results if status == "failed"]
    for suite in REQUIRED_SUITES:
        found = [status for name, _, status in results if name == suite]
        passed, skipped = found.count("passed"), found.count("skipped")
        lines.append(f"  {suite}: {passed} passed, {skipped} skipped, {found.count('failed')} failed")
        if not passed or skipped:
            problems.append(f"{suite} needs executed tests and no skips: {passed} passed, {skipped} skipped")
    for suite, case in REQUIRED_CASES:
        found = [status for name, test, status in results if (name, test) == (suite, case)]
        lines.append(f"  {suite}.{case}: {', '.join(found) or 'not executed'}")
        if found != ["passed"]:
            problems.append(f"{suite}.{case} must pass once: {found or 'not executed'}")
    return lines, problems


def test(runner):
    scratch, xunit = fresh_scratch(runner), runner.logs / "results.xml"
    with tempfile.TemporaryDirectory(prefix="jsmicro-") as folder:
        # The tests get an empty home and configuration; SwiftPM keeps its own for the build.
        home = Path(folder) / "home"
        home.mkdir()
        env = {**os.environ, "HOME": str(home), "TING_CONFIG": str(Path(folder) / "config.json")}
        try:
            runner.run("swift-build-tests", ["swift", "build", "--build-tests", LOCKED, "--scratch-path", scratch])
            log = runner.run("swift-test", ["swift", "test", "--skip-build", LOCKED, "--scratch-path", scratch,
                                            "--no-parallel", "--xunit-output", xunit], env=env)
        finally:
            shutil.rmtree(scratch, ignore_errors=True)
    swift_testing = xunit.with_name("results-swift-testing.xml")
    if not swift_testing.is_file():
        raise CheckFailed("there are no results of Swift Testing")
    xctest, testing = xctest_results(log), swift_testing_results(swift_testing.read_bytes())
    results = xctest + testing
    (runner.logs / "results.json").write_text(json.dumps(results, indent=1, ensure_ascii=False), encoding="utf-8")
    lines, problems = judge(results)
    skipped = sorted(f"{suite}.{case}" for suite, case, status in results if status == "skipped")
    print(f"Executed: {len(xctest)} XCTest cases and {len(testing)} Swift Testing tests, {len(skipped)} skipped")
    print("\n".join(lines))
    if skipped:
        print("Skipped outside the required suites:" if not problems else "Skipped:", ", ".join(skipped))
    if problems:
        raise CheckFailed("\n".join(problems))


# --- bundle -----------------------------------------------------------------------------------------------

PACKAGE = r"""
set -euo pipefail
source Scripts/release/common.sh
signing_defaults
[[ -n "$APP_IDENTITY" && "$APP_IDENTITY" != - ]] || die "a Developer ID identity is required, not an ad hoc signature"
[[ "${SIGNING_MODE:-}" != adhoc ]] || die "SIGNING_MODE=adhoc is refused"
export APP_IDENTITY
signing_summary
ARCHES='arm64 x86_64' APP_OUTPUT_DIR="$1" exec Scripts/package_app.sh release
"""


def head():
    return subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, check=True, capture_output=True, text=True).stdout.strip()


def check_link_lists():
    """What the linker was given: only ting-micro gets the objects of the engine."""
    for arch in ["arm64", "x86_64"]:
        for product, expected in [("Ting", False), ("ting-widgets", False), ("ting-micro", True)]:
            path = ROOT / f".build/{arch}-apple-macosx/release/{product}.product/Objects.LinkFileList"
            if not path.is_file():
                raise CheckFailed(f"no list of the linked objects: {path}")
            linked = "CQuickJS.build" in path.read_text(encoding="utf-8")
            print(f"    {product} {arch}: QuickJS objects {'linked' if linked else 'not linked'}")
            if linked != expected:
                raise CheckFailed(f"{product} ({arch}) must {'' if expected else 'not '}link QuickJS")


def bundle(runner):
    commit = head()
    print(f"HEAD: {commit}")
    if BUNDLE_FOLDER.is_symlink() or BUNDLE_FOLDER.parent.is_symlink():
        raise CheckFailed(f"{BUNDLE_FOLDER} is a symbolic link")
    if BUNDLE_FOLDER.exists():
        shutil.rmtree(BUNDLE_FOLDER)
    app = BUNDLE_FOLDER / "Ting.app"
    print(runner.run("package", ["bash", "-c", PACKAGE, "package", BUNDLE_FOLDER]).split("NOTARY_PROFILE")[0].strip())
    if not app.is_dir():
        raise CheckFailed(f"packaging made no {app}")
    check_link_lists()
    # Both only read the finished bundle.
    with ThreadPoolExecutor() as pool:
        checks = [pool.submit(runner.run, "check-bundle", ["swift", "Scripts/check_bundle.swift", app, "--jsmicro"]),
                  pool.submit(runner.run, "check-privacy", ["swift", "Scripts/release/check_privacy.swift", app])]
        texts = [check.result() for check in checks]
    for text, mark in zip(texts, ["JSMICRO_CHECK_PASSED", "PRIVACY_CHECK_PASSED"]):
        if mark not in text:
            raise CheckFailed(f"no {mark} in:\n{text}")
        print(text.strip())
    if head() != commit:
        raise CheckFailed(f"HEAD changed from {commit} to {head()} during the check")
    print(f"HEAD is still {commit}")


def main():
    modes = {"build": build, "test": test, "bundle": bundle}
    if len(sys.argv) != 2 or sys.argv[1] not in modes:
        sys.exit(f"Usage: Scripts/check_jsmicro.py {'|'.join(modes)}")
    mode = sys.argv[1]
    try:
        runner = Runner(mode)
        with LockedKit(runner):
            modes[mode](runner)
    except (CheckFailed, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"JSMICRO_CHECK_FAILED ({mode}): {error}")
    print(f"JSMICRO_{mode.upper()}_PASSED")


if __name__ == "__main__":
    main()
