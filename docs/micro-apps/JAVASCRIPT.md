# JavaScript micro-apps (`ting.app/1`)

A micro-app can be one JavaScript file in the micro-apps folder, next to the YAML
files. Use it when the work needs loops, conditions or error handling. For a
command, an HTTP request or a short pipeline, use [YAML](FORMAT.md): a script
cannot start programs or reach the network. It needs Ting 0.15.0 or newer; older
versions ignore `.js` files.

```js
/*---
format: ting.app/1
name: Translate Clipboard
icon: globe
description: Translate the clipboard into German.
permissions: [clipboard.read, clipboard.write, lingva:translate]
---*/

async function run(ting) {
    const text = await ting.clipboard.read()
    await ting.clipboard.write(await ting.lingva.translate({ text, to: "de" }))
}
```

A longer example, which translates into all of Lingva's languages and copies the
translation you choose:
[`translate-clipboard.js`](javascript/translate-clipboard.js).

## File

The file starts with a `/*---` line. The metadata after it is YAML and ends with
a `---*/` line; it cannot contain `*/`. Ting reads it without running the file.

| Key | Meaning |
|---|---|
| `format` | Required, exactly `ting.app/1`. |
| `name` | Required. Shown in menus. |
| `description` | Required, one line. |
| `permissions` | Required list. `[]` when the script needs none. |
| `icon` | One character or an SF Symbol name. |
| `timeout` | Seconds, 60 by default. The time while a question is open does not count. |

The file name is the id: `translate-clipboard.js` is `translate-clipboard`. It must
be kebab-case. When a `.yaml` file has the same id, Ting uses the YAML file and
ignores the script, also while the YAML file has errors. Settings › Micro-apps,
`micro-errors.log` and `ting-micro check` with both files name the ignored script.

The code must have a function `run` at the top level. Ting calls it with the
`ting` object. The micro-app ends when `run` ends; an error it throws is shown
with its line. The file is a classic script: `import`, `export`, `require`,
`fetch`, timers and the DOM are not available. Each run starts fresh, so nothing
in a global variable stays for the next one.

## The `ting` object

Every function gives a promise. Always `await` it.

| Call | Permission | Result |
|---|---|---|
| `ting.lingva.languages()` | `lingva:languages` | `[{ code, name }, …]`, Lingva's languages in their order |
| `ting.lingva.translate({ text, from, to })` | `lingva:translate` | With `to`, the translation. Without it, `{ en: "…", de: "…" }` for all of Lingva's languages |
| `ting.call(name, args)` | the name | The same two calls by name, such as `ting.call("lingva:translate", { text })` |
| `ting.clipboard.read()` | `clipboard.read` | The text, or `""` |
| `ting.clipboard.write(text)` | `clipboard.write` | Nothing, and no message |
| `ting.ask({ title, default, placeholder, multiline, required })` | none | The text. `ting.ask("Title")` is enough for a simple question |
| `ting.choose({ title, items })` | none | The `value` of the chosen item. Items are `{ title, subtitle, value }`; `value` can be anything |
| `ting.show({ text, style })` | none | Sets the result shown when `run` ends; the last call wins. `style` is `markdown` (default), `text`, `code` or `console`. `ting.show("text")` works too |
| `ting.notify({ title, message })` | `notify` | Nothing. `ting.notify("message")` uses the name as the title |

- Lingva must be on in **Settings › Lingva**. The rules for `text`, `from` and `to`
  are those of the [built-in calls](FORMAT.md#built-in-calls-lingva), but `text` has
  no default.
- Esc in a question stops the micro-app. `ask` and `choose` never answer "cancelled".
- Only one question can be open at a time.
- A micro-app that never calls `show` ends silently.
- `console.log` writes to a log that Ting shows when the run fails or times out.

A failed call throws a `TingError` with a `message` and a `code`:
`permission_denied`, `invalid_argument`, `limit_exceeded`, `unavailable` or
`failed`.

```js
try {
    await ting.lingva.translate({ text, to })
} catch (error) {
    if (error.code !== "failed") throw error
    await ting.show(`Not translated: ${error.message}`)
}
```

[`ting.d.ts`](javascript/ting.d.ts) has the types, for completion in an editor.

## Checking

```sh
/Applications/Ting.app/Contents/MacOS/ting-micro check translate-clipboard.js
```

`check` reads the metadata and the JavaScript syntax. It runs nothing, so it does not
find a wrong name or a missing permission. `ting-micro run` refuses scripts: they run
only in Ting. Libraries (`libs/`) are YAML, and a widget cannot use a script.

## Approval and limits

Ting shows the whole file with its permissions before the first run, and again
after any change of the file. A script that translates is approved for the
current engine of Lingva; another engine asks again. A call without its
permission fails, whatever the code tries.

**Approve only scripts you trust.** Each run gets a separate helper process, `ting-micro`,
with 5 seconds of processor time, a 64 MiB JavaScript heap, a 1 MiB stack and an
independent time limit for the whole run. It has the JavaScript engine [QuickJS-NG](https://github.com/quickjs-ng/quickjs). It
starts with the run and ends with it, also when you press Esc, the time limit passes or
Ting quits. A loop that never ends, such as `while (true) {}`, stops with it.

| Limit | Value |
|---|---|
| Processor time | 5 seconds in all for the process: your code, its start and the messages to Ting. Waiting for a call takes none |
| Whole run | `timeout`, 60 seconds by default. The time while a question is open does not count |
| Memory of JavaScript | 64 MiB for values and code. The process itself needs some more |
| Stack | 1 MiB |
| Calls | 1000 in one run, 16 at the same time |
| One message | 1 MiB as JSON, where a quote or a line end takes two bytes. This counts for each call, each answer and the file itself |
| Items in a list | 1000 |

A call that is too large fails with `limit_exceeded`. Running out of memory
usually ends the run, and `catch` does not see it. When no memory is left even for the
error, the script gets a plain `null` instead, which `catch` does see; or the run fails
with a message that `run` never ends. Do not build on either: keep less in memory.

The helper is not a sandbox: a
script gets nothing but the `ting` object, but a flaw in the engine could give hostile
code the rights of your user account.

The engine has the language itself, without `Intl` and `WebAssembly`. Functions such as
`toLocaleString` and `localeCompare` do not follow the language of your Mac.
