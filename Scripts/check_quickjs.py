#!/usr/bin/env python3
"""Compare the vendored QuickJS-NG with its upstream release, byte for byte.

Sources/CQuickJS/VENDORED.md names the archive and its SHA-256. Every regular file of
Sources/CQuickJS/upstream must be the same file in that archive; there are no exceptions, because
upstream/ is never edited. A future intentional difference needs a reviewed rule here with its reason
and its exact content. The project's own bridge (ting_quickjs.c and its header) is not upstream code
and is only named. The archive stays in memory: nothing of it is extracted or run.
"""
import hashlib
import io
import re
import subprocess
import sys
import tarfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FOLDER = ROOT / "Sources/CQuickJS"
UPSTREAM = FOLDER / "upstream"
NOTICES = ROOT / "THIRD_PARTY_NOTICES.md"
VERSION = "0.19.0"
URL = f"https://codeload.github.com/quickjs-ng/quickjs/tar.gz/refs/tags/v{VERSION}"
MIT_TERMS = """
Permission is hereby granted, free of charge, to any person obtaining a copy of this software and
associated documentation files (the "Software"), to deal in the Software without restriction,
including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense,
and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:
The above copyright notice and this permission notice shall be included in all copies or substantial
portions of the Software.
THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT
LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN
NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
"""


def fail(message):
    sys.exit(f"QUICKJS_CHECK_FAILED: {message}")


def flat(text):
    return " ".join(text.split())


def documented_hash():
    text = (FOLDER / "VENDORED.md").read_text(encoding="utf-8")
    urls = re.findall(r"^- Source: <([^>]+)>$", text, re.M)
    hashes = re.findall(r"^- SHA-256: `([0-9a-f]{64})`$", text, re.M)
    if urls != [URL] or len(hashes) != 1:
        fail(f"VENDORED.md must name {URL} and one SHA-256; it has {urls} and {hashes}")
    return hashes[0]


def upstream_files(archive):
    """The regular files of the archive, by their path below its one top folder."""
    files = {}
    with tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") as tar:
        for member in tar:
            top, _, path = member.name.partition("/")
            if member.isfile():
                if top != f"quickjs-{VERSION}" or path in files:
                    fail(f"unexpected file in the archive: {member.name}")
                files[path] = tar.extractfile(member).read()
    return files


def vendored_files():
    paths = sorted(UPSTREAM.rglob("*"))
    odd = [str(p) for p in paths if p.is_symlink() or not (p.is_file() or p.is_dir())]
    if odd:
        fail(f"not regular files: {odd}")
    files = {p.relative_to(UPSTREAM).as_posix(): p.read_bytes() for p in paths if p.is_file()}
    tracked = subprocess.run(["git", "ls-files", "-z", "--", "."], cwd=UPSTREAM, check=True, capture_output=True)
    names = {name for name in tracked.stdout.decode().split("\0") if name}
    if not names or names != set(files):
        fail(f"upstream/ differs from git: missing {sorted(names - set(files))}, untracked {sorted(set(files) - names)}")
    return files


def check_license(upstream):
    text = upstream["LICENSE"].decode("utf-8")
    copyrights = re.findall(r"^Copyright .+$", text, re.M)
    if not copyrights or flat(text) != flat("The MIT License (MIT)\n" + "\n".join(copyrights) + MIT_TERMS):
        fail("the upstream LICENSE is not the MIT license")
    section = re.search(r"^## QuickJS-NG$(.*?)(?=^## |\Z)", NOTICES.read_text(encoding="utf-8"), re.M | re.S)
    if not section or VERSION not in section[1] or flat(text) not in flat(section[1]):
        fail("THIRD_PARTY_NOTICES.md has no QuickJS-NG section with this version, every copyright line and the MIT terms")
    print("LICENSE: MIT, and THIRD_PARTY_NOTICES.md has it in full:")
    for line in copyrights:
        print(f"  {line}")


def main():
    expected = documented_hash()
    print(f"URL: {URL}")
    with urllib.request.urlopen(URL, timeout=60) as response:
        archive = response.read()
    actual = hashlib.sha256(archive).hexdigest()
    print(f"SHA-256: {actual} (VENDORED.md: {expected})")
    if actual != expected:
        fail("the archive does not have the documented SHA-256")
    upstream, vendored = upstream_files(archive), vendored_files()
    wrong = 0
    for name, content in vendored.items():
        result = "MISSING UPSTREAM" if name not in upstream else "identical" if upstream[name] == content else "DIFFERENT"
        wrong += result != "identical"
        print(f"  {result}  {name}  {len(content)} bytes  sha256 {hashlib.sha256(content).hexdigest()}")
    if wrong:
        fail(f"{wrong} of {len(vendored)} files are not the upstream files")
    if "LICENSE" not in vendored:
        fail("upstream/LICENSE is missing")
    check_license(upstream)
    own = sorted(p.relative_to(FOLDER).as_posix() for p in FOLDER.rglob("*") if p.is_file() and UPSTREAM not in p.parents)
    print(f"Ting's own files, not compared: {', '.join(own)}")
    print(f"QUICKJS_CHECK_PASSED: {len(vendored)} files are identical to QuickJS-NG {VERSION}")


if __name__ == "__main__":
    main()
