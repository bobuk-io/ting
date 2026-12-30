// Runs a JavaScript micro-app with the system's JavaScriptCore, inside this process.
//
// Each run gets its own context, and with it its own heap, on a private serial queue: JavaScript never
// runs on the main thread and leaves nothing behind for the next run. The script reaches nothing but
// the `ting` object of the prelude below, whose every call comes to `MicroAppScriptSession.receive` as
// text and is checked there.
//
// Limits by design:
// - JavaScriptCore has no public way to stop running code. A cancel or the time limit ends the run for
//   Ting at once (its calls are cancelled, its panel goes away, late answers are dropped), but a loop
//   that never ends keeps its thread and memory until Ting quits. The approval panel and
//   `docs/micro-apps/JAVASCRIPT.md` say so.
// - There is no memory limit, for the same reason.
import Foundation
import JavaScriptCore
import TingCore

enum MicroAppJavaScriptEngine {
    /// Calls of one run, so a loop of quick calls ends as an error and not at the time limit.
    static let maxCalls = 1000
    /// Calls of one run that wait for an answer at the same time.
    static let maxPendingCalls = 16
    /// UTF-8 bytes of the console that a failure shows.
    static let consoleLimit = 64 * 1024

    /// Cancelling the task ends the run at once with `.cancelled`.
    static func run(_ app: MicroApp, runner: MicroAppRunner) async -> MicroAppRunResult {
        let session = MicroAppScriptSession(app: app, runner: runner)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { session.start($0) }
        } onCancel: {
            session.end(.cancelled)
        }
    }

    /// Makes `ting` and the functions Ting calls. `send` and `log` are arguments and not globals, so a
    /// script has no way to them but `ting` and `console`. That is for clear errors only: Swift checks
    /// every message again.
    static let prelude = #"""
    (function (send, log) {
        "use strict";
        const { stringify, parse } = JSON;
        const pending = new Map();
        let lastID = 0;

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
                pending.set(id, { resolve, reject, origin });
                send(id, method, json === undefined ? "null" : json);
            });
        }

        function settle(id, ok, json) {
            const call = pending.get(id);
            if (call === undefined) return;
            pending.delete(id);
            const value = json === "" ? undefined : parse(json);
            if (ok) {
                call.resolve(value);
            } else {
                const error = new TingError(value.code, value.message);
                error.stack = call.origin.stack;
                call.reject(error);
            }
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
            const info = { message: "unknown error", stack: "", line: 0, source: "" };
            try {
                info.message = error instanceof TingError ? error.message : String(error);
                if (error !== null && typeof error === "object") {
                    info.stack = String(error.stack ?? "");
                    info.line = Number(error.line ?? 0);
                    info.source = String(error.sourceURL ?? "");
                }
            } catch {}
            return stringify(info);
        }

        function start(finish) {
            if (typeof run !== "function") {
                finish(false, stringify({ message: "there is no function `run` at the top level of the file" }));
                return;
            }
            (async () => run(ting))().then(() => finish(true, ""), error => finish(false, describe(error)));
        }

        return { settle, describe, start };
    })
    """#
}

/// One run. `start` and `end` are called from any thread; JavaScript and the values marked so are used
/// only on `queue`.
private final class MicroAppScriptSession: @unchecked Sendable {
    enum End {
        case success
        case failed(String)
        case timeout
        case cancelled
    }

    private let app: MicroApp
    private let file: String
    private let runner: MicroAppRunner
    private let queue = DispatchQueue(label: "io.bobuk.ting.micro-app-script", qos: .userInitiated)

    // Only on `queue`. A JSValue keeps its context alive, so none may be captured by a block that the
    // context itself holds: those blocks capture the session weakly.
    private var context: JSContext?
    private var bridge: JSValue?
    private var calls = 0
    private var unanswered = 0
    private var runEnded = false

    // Under `lock`.
    private let lock = NSLock()
    private var result: MicroAppRunResult?
    private var continuation: CheckedContinuation<MicroAppRunResult, Never>?
    private var tasks: [Int32: Task<Void, Never>] = [:]
    private var output = MicroAppScriptOutput()
    private var console = ""
    private var consoleCut = false
    private var questionOpen = false
    /// The time limit counts only while no question waits for the person.
    private var timeLeft: TimeInterval
    private var countingSince: TimeInterval = 0
    private var timer: DispatchWorkItem?

    init(app: MicroApp, runner: MicroAppRunner) {
        self.app = app
        file = app.id + "." + MicroAppJavaScript.fileExtension
        self.runner = runner
        timeLeft = runner.timeLimit(for: app)
    }

    // MARK: Start and end

    func start(_ continuation: CheckedContinuation<MicroAppRunResult, Never>) {
        // The task can be cancelled before it gets here.
        let ended = lock.withLock { () -> MicroAppRunResult? in
            if let result { return result }
            self.continuation = continuation
            startTimer()
            return nil
        }
        if let ended { return continuation.resume(returning: ended) }
        queue.async { self.boot() }
    }

    /// The first end counts. It answers the caller at once, whatever JavaScript is doing: from here on
    /// no message of the script is read and no answer reaches it.
    func end(_ end: End) {
        let (continuation, tasks) = lock.withLock { () -> (CheckedContinuation<MicroAppRunResult, Never>?, [Task<Void, Never>]) in
            guard result == nil else { return (nil, []) }
            let log = consoleCut ? console + "… (console cut)" : console
            switch end {
            case .success: result = .script(output)
            case .failed(let message): result = .scriptFailed(MicroAppRunOutput(stdout: log, stderr: message))
            case .timeout: result = .timeout(MicroAppRunOutput(stdout: log))
            case .cancelled: result = .cancelled(MicroAppRunOutput(stdout: log))
            }
            timer?.cancel()
            timer = nil
            defer { self.continuation = nil; self.tasks = [:] }
            return (self.continuation, Array(self.tasks.values))
        }
        tasks.forEach { $0.cancel() }
        if let result = lock.withLock({ self.result }) { continuation?.resume(returning: result) }
        // After the JavaScript that runs now; never, when that is an endless loop.
        queue.async {
            self.bridge = nil
            self.context = nil
        }
    }

    private var hasEnded: Bool { lock.withLock { result != nil } }

    /// Under `lock`.
    private func startTimer() {
        countingSince = ProcessInfo.processInfo.systemUptime
        let timer = DispatchWorkItem { [weak self] in self?.end(.timeout) }
        self.timer = timer
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + max(0, timeLeft), execute: timer)
    }

    // MARK: JavaScript, on `queue`

    private func boot() {
        guard !hasEnded else { return }
        guard let context = JSContext() else { return end(.failed("JavaScript could not start")) }
        context.name = file
        self.context = context

        let send: @convention(block) (Int32, String, String) -> Void = { [weak self] id, method, json in
            self?.receive(id, method: method, json: json)
        }
        let log: @convention(block) (String) -> Void = { [weak self] text in self?.log(text) }
        let finish: @convention(block) (Bool, String) -> Void = { [weak self] ok, json in
            guard let self else { return }
            if ok { self.runEnded = true } else { self.end(.failed(self.failure(json))) }
        }
        let prelude = context.evaluateScript(MicroAppJavaScriptEngine.prelude, withSourceURL: URL(string: "ting-prelude.js"))
        guard let bridge = prelude?.call(withArguments: [unsafeBitCast(send, to: AnyObject.self), unsafeBitCast(log, to: AnyObject.self)]),
              context.exception == nil, bridge.isObject else {
            return end(.failed("JavaScript could not start: \(context.exception?.toString() ?? "no bridge")"))
        }
        self.bridge = bridge

        // The whole file: the metadata is a comment, so the lines of an error are those of the file.
        context.evaluateScript(app.source, withSourceURL: URL(string: file))
        if let exception = context.exception {
            context.exception = nil
            let json = bridge.invokeMethod("describe", withArguments: [exception])?.toString() ?? ""
            return end(.failed(failure(json)))
        }
        guard !hasEnded else { return }
        bridge.invokeMethod("start", withArguments: [unsafeBitCast(finish, to: AnyObject.self)])
        turnEnded()
    }

    /// JavaScript is idle now: every promise it could settle itself is settled. A script has no timers
    /// or events, so only an answer of Ting can wake it again.
    private func turnEnded() {
        guard unanswered == 0, !hasEnded else { return }
        end(runEnded ? .success : .failed("`run` never ends: it waits for something that is not a `ting` call"))
    }

    /// A message of the prelude, while JavaScript runs.
    private func receive(_ id: Int32, method: String, json: String) {
        guard !hasEnded else { return }
        calls += 1
        guard calls <= MicroAppJavaScriptEngine.maxCalls else {
            return end(.failed("the script made more than \(MicroAppJavaScriptEngine.maxCalls) calls"))
        }
        unanswered += 1
        let request: MicroAppScriptRequest
        do {
            guard unanswered <= MicroAppJavaScriptEngine.maxPendingCalls else {
                throw MicroAppScriptError(.limitExceeded, "more than \(MicroAppJavaScriptEngine.maxPendingCalls) calls at once; `await` some of them first")
            }
            guard json.utf8.count <= runner.outputLimit else {
                throw MicroAppScriptError(.limitExceeded, "the argument of `\(method.prefix(40))` is too large")
            }
            request = try .parse(method: method, json: json, permissions: app.script?.permissions ?? [], title: app.shownName)
            // The panel holds one question; a second one would leave the first without an answer. Claimed
            // here and not in the task, so of two questions the first one asked is the one shown.
            if case .interact = request, !openQuestion() {
                throw MicroAppScriptError(.limitExceeded, "another question is open; `await` it before the next `ask` or `choose`")
            }
        } catch {
            // Later, as every other answer: never into JavaScript that is running.
            queue.async { self.answer(id, .failure(Self.scriptError(error))) }
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let json = try await self.perform(request)
                try Task.checkCancellation()
                self.queue.async { self.answer(id, .success(json)) }
            } catch is CancellationError {
                // The person stopped the run, or its panel is gone.
                self.end(.cancelled)
            } catch {
                let failure = Self.scriptError(error)
                self.queue.async { self.answer(id, .failure(failure)) }
            }
        }
        let ended = lock.withLock { () -> Bool in
            guard result == nil else { return true }
            tasks[id] = task
            return false
        }
        if ended { task.cancel() }
    }

    private static func scriptError(_ error: Error) -> MicroAppScriptError {
        error as? MicroAppScriptError ?? MicroAppScriptError(.failed, "\(error)")
    }

    private func answer(_ id: Int32, _ answer: Result<String, MicroAppScriptError>) {
        guard !hasEnded, let context, let bridge else { return }
        lock.withLock { tasks[id] = nil }
        unanswered -= 1
        switch answer {
        case .success(let json):
            bridge.invokeMethod("settle", withArguments: [id, true, json])
        case .failure(let error):
            // `run` is over, so nobody can handle this error: the script did not wait for the call.
            if runEnded { return end(.failed(error.message)) }
            let json = "{\"code\":\(MicroAppJSON.quote(error.code.rawValue)),\"message\":\(MicroAppJSON.quote(error.message))}"
            bridge.invokeMethod("settle", withArguments: [id, false, json])
        }
        context.exception = nil
        turnEnded()
    }

    /// The text of a failure from what `describe` of the prelude gave: `file:line: message`.
    private func failure(_ json: String) -> String {
        let info = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
        let message = String((info["message"] as? String ?? "unknown error").prefix(8000))
        var line: Int?
        // The first place in the file itself; the frames above it can be those of the prelude.
        let stack = info["stack"] as? String ?? ""
        if let place = stack.range(of: NSRegularExpression.escapedPattern(for: file) + ":[0-9]+", options: .regularExpression) {
            line = Int(stack[place].dropFirst(file.count + 1))
        } else if (info["source"] as? String) == file, let number = info["line"] as? Int, number > 0 {
            line = number
        }
        guard let line else { return message }
        return "\(file):\(line): " + (MicroAppJavaScriptSyntax.moduleHint(app.source, line: line, message: message) ?? message)
    }

    // MARK: Calls

    /// Carries out a checked request and gives the answer as JSON; empty for `undefined`.
    private func perform(_ request: MicroAppScriptRequest) async throws -> String {
        try Task.checkCancellation()
        func unavailable(_ what: String) -> MicroAppScriptError {
            MicroAppScriptError(.unavailable, "\(what) is available only in the Ting app")
        }
        switch request {
        case .builtin(let builtin):
            guard let handler = runner.builtin else { throw unavailable("Lingva") }
            let text = try await handler(builtin)
            return builtin.answersJSON ? text : MicroAppJSON.quote(text)
        case .readClipboard:
            guard let handler = runner.readClipboard else { throw unavailable("the clipboard") }
            let text = try await handler()
            guard text.utf8.count <= runner.outputLimit else {
                throw MicroAppScriptError(.limitExceeded, "the clipboard text is too large")
            }
            return MicroAppJSON.quote(text)
        case .writeClipboard(let text):
            guard let handler = runner.writeClipboard else { throw unavailable("the clipboard") }
            try await handler(text)
            return ""
        case .interact(let question):
            // `receive` opened it.
            defer { closeQuestion() }
            guard let handler = runner.interact else { throw unavailable("a question") }
            let answer = try question.validate(try await handler(question))
            if case .choose = question { return answer }
            return MicroAppJSON.quote(answer)
        case .show(let text, let style):
            lock.withLock { output = MicroAppScriptOutput(text: text, style: style) }
            return ""
        case .notify(let title, let message):
            try await runner.notify(title, message)
            return ""
        }
    }

    /// Stops the clock of the time limit; false when a question is open already.
    private func openQuestion() -> Bool {
        lock.withLock {
            guard !questionOpen else { return false }
            questionOpen = true
            timer?.cancel()
            timer = nil
            timeLeft -= ProcessInfo.processInfo.systemUptime - countingSince
            return true
        }
    }

    private func closeQuestion() {
        lock.withLock {
            questionOpen = false
            if result == nil { startTimer() }
        }
    }

    private func log(_ text: String) {
        lock.withLock {
            guard result == nil, !consoleCut else { return }
            let room = MicroAppJavaScriptEngine.consoleLimit - console.utf8.count
            if text.utf8.count < room {
                console += text + "\n"
            } else {
                console += String(decoding: text.utf8.prefix(max(0, room)), as: UTF8.self)
                consoleCut = true
            }
        }
    }
}

/// The JavaScript syntax check of `ting-micro check` and `Ting --check`. It parses and runs nothing.
package enum MicroAppJavaScriptSyntax {
    package static func issue(_ source: String, _ file: String) -> MicroAppIssue? {
        guard let context = JSContext(), let script = JSStringCreateWithCFString(source as CFString),
              let url = JSStringCreateWithCFString(file as CFString) else { return nil }
        defer {
            JSStringRelease(script)
            JSStringRelease(url)
        }
        var exception: JSValueRef?
        if JSCheckScriptSyntax(context.jsGlobalContextRef, script, url, 1, &exception) { return nil }
        guard let exception, let error = JSValue(jsValueRef: exception, in: context) else {
            return MicroAppIssue(file: file, line: 1, message: "JavaScript syntax error")
        }
        let line = max(1, Int(error.forProperty("line")?.toInt32() ?? 1))
        let message = error.toString() ?? "JavaScript syntax error"
        return MicroAppIssue(file: file, line: line, message: moduleHint(source, line: line, message: message) ?? message)
    }

    /// A clearer message for a syntax error on a line with `import` or `export`: a script is one file.
    static func moduleHint(_ source: String, line: Int, message: String) -> String? {
        guard message.hasPrefix("SyntaxError") else { return nil }
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.indices.contains(line - 1),
              lines[line - 1].range(of: #"^[ \t]*(import|export)\b"#, options: .regularExpression) != nil else { return nil }
        return "a JavaScript micro-app is one file: `import` and `export` are not available"
    }
}
