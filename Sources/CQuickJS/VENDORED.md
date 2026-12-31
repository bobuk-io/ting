# QuickJS-NG

`upstream/` holds unchanged files of QuickJS-NG v0.19.0: the engine only, without `quickjs-libc`,
`qjs` and `qjsc`, so there is no file, process, timer or module API to reach.

- Source: <https://codeload.github.com/quickjs-ng/quickjs/tar.gz/refs/tags/v0.19.0>
- SHA-256: `99e20b45dc75293abad3a795957de1a5302e16bdbc707c93550aaf20c9891baf`
- License: MIT, `upstream/LICENSE`; also in `THIRD_PARTY_NOTICES.md`.

To update, check the hash of the new archive, copy the same files, and change this file and the notice.
Never edit `upstream/`: `ting_quickjs.c` is Ting's own code and the only caller.
