import TingRuntime

/// Makes `ting` and the functions the host calls. `send`, `log`, `finish` and `reserve` are arguments and
/// not globals, so a script has no way to them but `ting` and `console`. That is for clear errors only:
/// Ting checks every message again, in its own process.
let javaScriptPrelude = #"""
(function (send, log, finish, reserve) {
    "use strict";
    const { stringify, parse } = JSON;
    const pending = new Map();
    let lastID = 0;
    let runEnded = false;

    class TingError extends Error {
        constructor(code, message) {
            super(message);
            this.name = "TingError";
            this.code = code;
        }
    }

    function request(method, argument) {
        // The answer comes later, without the line that asked. This keeps it for the error.
        const origin = new Error();
        return new Promise((resolve, reject) => {
            let json;
            try {
                json = stringify(argument === undefined ? {} : argument);
            } catch (error) {
                reject(new TingError("invalid_argument", `${method}: ${error.message}`));
                return;
            }
            const id = ++lastID;
            if (id > \#(MicroAppJavaScriptEngine.maxCalls)) {
                finish(false, stringify({ message: "the script made more than \#(MicroAppJavaScriptEngine.maxCalls) calls" }));
            }
            // Every call waits here, also one that the host refuses: its answer comes through `receive`,
            // which fails the run when `run` is over and nobody can handle the error.
            pending.set(id, { resolve, reject, origin });
            send(id, method, json === undefined ? "null" : json);
        });
    }

    // An answer of Ting, as its JSON line. It is parsed here and nowhere before, so the keys of an
    // object keep their order. `null` stands for `undefined`: no call answers with a real `null`.
    function receive(line) {
        const { id, result, error } = parse(line);
        const call = pending.get(id);
        if (call === undefined) return;
        pending.delete(id);
        if (error === undefined) {
            call.resolve(result === null ? undefined : result);
        } else if (runEnded) {
            // `run` is over, so nobody can handle this error: the script did not wait for the call.
            finish(false, stringify({ message: error.message }));
        } else {
            const failure = new TingError(error.data.code, error.message);
            failure.stack = call.origin.stack;
            call.reject(failure);
        }
    }

    // No promise job is left. A script has no timers or events, so only an answer can wake it again.
    function turnEnded() {
        if (pending.size > 0) return;
        if (runEnded) {
            finish(true, "");
            return;
        }
        // A full heap can also lose the job that would have reported the error, because QuickJS needs
        // memory to queue it. That looks the same from here, so the message names both.
        reserve();
        finish(false, stringify({
            message: "`run` never ends: it waits for something that is not a `ting` call, or the memory limit was reached",
        }));
    }

    // The values stay here: Ting gets the texts and answers with the index of the item.
    async function choose(options) {
        if (options === null || typeof options !== "object" || !Array.isArray(options.items)) {
            throw new TingError("invalid_argument", "choose: `items` must be a list");
        }
        const values = [];
        const items = options.items.map((item, index) => {
            if (item === null || typeof item !== "object" || !("value" in item)) {
                throw new TingError("invalid_argument", `choose item ${index + 1}: needs a \`title\` and a \`value\``);
            }
            const { value, ...texts } = item;
            values.push(value);
            return texts;
        });
        return values[await request("choose", { ...options, items })];
    }

    const call = (name, args) => request("call", { name, args });
    const orText = (value, key) => typeof value === "string" ? { [key]: value } : value;
    const ting = Object.freeze({
        call,
        lingva: Object.freeze({
            translate: args => call("lingva:translate", args),
            languages: () => call("lingva:languages"),
        }),
        clipboard: Object.freeze({
            read: () => request("clipboard.read"),
            write: text => request("clipboard.write", { text }),
        }),
        ask: options => request("ask", orText(options, "title")),
        choose,
        show: result => request("show", orText(result, "text")),
        notify: options => request("notify", orText(options, "message")),
    });

    function shown(value) {
        if (typeof value === "string") return value;
        try {
            if (value instanceof Error) return String(value);
            return stringify(value) ?? String(value);
        } catch {
            return "[value]";
        }
    }
    const print = (...values) => log(values.map(shown).join(" "));
    Object.defineProperty(globalThis, "console", {
        value: Object.freeze({ log: print, info: print, debug: print, warn: print, error: print }),
        configurable: true, writable: true,
    });

    function describe(error) {
        reserve();
        // With no memory left for an error object, QuickJS throws a plain `null`, as a script can too.
        // Nothing tells the two apart, so the message names both.
        if (error === null) {
            return stringify({ message: "the script threw `null`; the engine also does that when the memory limit is reached" });
        }
        const info = { message: "unknown error", stack: "" };
        try {
            // Well-formed, because half of an emoji is not valid in the JSON that Ting reads.
            info.message = (error instanceof TingError ? error.message : String(error)).slice(0, 8000).toWellFormed();
            if (typeof error === "object") {
                info.stack = String(error.stack ?? "").slice(0, 8000).toWellFormed();
            }
        } catch {}
        return stringify(info);
    }

    function start() {
        if (typeof run !== "function") {
            finish(false, stringify({ message: "there is no function `run` at the top level of the file" }));
            return;
        }
        (async () => run(ting))().then(() => { runEnded = true; }, error => finish(false, describe(error)));
    }

    return { receive, turnEnded, describe, start };
})
"""#
