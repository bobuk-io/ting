// Runs a JavaScript micro-app: starts one `ting-micro js-host` for the run and carries out what the
// script asks for.
//
// The helper has the JavaScript engine; Ting has none. A script reaches nothing but the `ting` object,
// whose every call comes to `MicroAppScriptSession.receive` as a message and is checked there against
// the permissions of the approved file. The services, the questions and the time limit stay here.
//
// Ting stops a run by killing the helper, so a loop that never ends stops as well. The helper is a
// process of its own and not a sandbox: `SECURITY.md` says what that means.
import Darwin
import Foundation
import TingCore

package enum MicroAppJavaScriptEngine {
    /// Calls of one run, so a loop of quick calls ends as an error and not at the time limit.
    package static let maxCalls = 1000
    /// Calls of one run that wait for an answer at the same time.
    package static let maxPendingCalls = 16
    /// UTF-8 bytes of the console that a failure shows.
    package static let consoleLimit = 64 * 1024

    /// Cancelling the task ends the run at once with `.cancelled`.
    static func run(_ app: MicroApp, runner: MicroAppRunner) async -> MicroAppRunResult {
        let session = MicroAppScriptSession(app: app, runner: runner)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { session.start($0) }
        } onCancel: {
            session.cancel()
        }
    }
}

/// One run. Everything happens on `queue`, which nothing blocks: the helper is read when it has written,
/// and written to on `writer`. So a helper that waits for Ting to read never stops Ting from writing.
private final class MicroAppScriptSession: @unchecked Sendable {
    private enum End {
        case success
        case failed(String)
        case timeout
        case cancelled
    }

    private let app: MicroApp
    private let file: String
    private let runner: MicroAppRunner
    private let queue = DispatchQueue(label: "io.bobuk.ting.micro-app-script", qos: .userInitiated)
    private let writer = DispatchQueue(label: "io.bobuk.ting.micro-app-script.write", qos: .userInitiated)

    /// A cancel counts from the moment it is asked for, not from its turn on `queue`.
    private let lock = NSLock()
    private var cancelled = false
    private var isCancelled: Bool { lock.withLock { cancelled } }

    // Only on `queue`.
    private var continuation: CheckedContinuation<MicroAppRunResult, Never>?
    private var result: MicroAppRunResult?
    /// Holds the session through its termination handler until the helper has ended.
    private var helper: MicroAppJavaScriptHelper.Running?
    private var reader: DispatchSourceRead?
    private var lines = MicroAppLineBuffer()
    private var exit: (signal: Int32?, code: Int32)?
    private var callCount = 0
    private var calls: [Int: (method: String, task: Task<Void, Never>)] = [:]
    private var output = MicroAppScriptOutput()
    private var console = ""
    private var consoleCut = false
    /// The call whose question is open. The time limit counts only while there is none.
    private var question: Int?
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
        queue.async { [self] in
            // The task can be cancelled before it gets here.
            if let result { return continuation.resume(returning: result) }
            self.continuation = continuation
            startTimer()
            launch()
        }
    }

    func cancel() {
        lock.withLock { cancelled = true }
        queue.async { self.end(.cancelled) }
    }

    /// The first end counts. From here on no message of the script is read and no answer reaches it.
    private func end(_ end: End) {
        guard result == nil else { return }
        let log = consoleCut ? console + "… (console cut)" : console
        let result: MicroAppRunResult = switch end {
        case .success: .script(output)
        case .failed(let message): .scriptFailed(MicroAppRunOutput(stdout: log, stderr: message))
        case .timeout: .timeout(MicroAppRunOutput(stdout: log))
        case .cancelled: .cancelled(MicroAppRunOutput(stdout: log))
        }
        self.result = result
        timer?.cancel()
        timer = nil
        calls.values.forEach { $0.task.cancel() }
        calls = [:]
        if let helper {
            // SIGKILL, because nothing in the helper can delay it. A helper that has finished is exiting anyway.
            if helper.process.isRunning { kill(helper.process.processIdentifier, SIGKILL) }
            // After a write that still waits: the end of the helper has just made it fail.
            writer.async { try? helper.input.close() }
        }
        reader?.cancel()
        reader = nil
        continuation?.resume(returning: result)
        continuation = nil
    }

    private func startTimer() {
        countingSince = ProcessInfo.processInfo.systemUptime
        let timer = DispatchWorkItem { [weak self] in self?.end(.timeout) }
        self.timer = timer
        queue.asyncAfter(deadline: .now() + max(0, timeLeft), execute: timer)
    }

    // MARK: The helper

    private func launch() {
        // `app.source` is the text that was approved. The file is not read again.
        let request = MicroAppJavaScriptHelper.start(MicroAppJavaScriptHelper.runMethod, file: file, source: app.source)
        guard request.count <= MicroAppJavaScriptHelper.messageLimit else { return end(.failed("the file is too large to run")) }
        let helper: MicroAppJavaScriptHelper.Running
        do {
            helper = try MicroAppJavaScriptHelper.launch(runner.javaScriptHelper) { signal, code in
                self.queue.async { self.exited(signal: signal, code: code) }
            }
        } catch {
            return end(.failed("JavaScript could not start: `ting-micro` is missing or did not start"))
        }
        self.helper = helper
        runner.javaScriptStarted?(helper.process.processIdentifier)
        let descriptor = helper.output.fileDescriptor
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        let reader = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        reader.setEventHandler { [weak self] in self?.read(descriptor) }
        reader.setCancelHandler { try? helper.output.close() }
        self.reader = reader
        reader.resume()
        write(request)
    }

    private func write(_ line: Data) {
        guard let input = helper?.input else { return }
        // Keeps the handle, and not its number, which another file could get after a close.
        // An error means that the helper is gone, which `exited` reports.
        writer.async { _ = MicroAppJavaScriptHelper.write(line, to: input.fileDescriptor) }
    }

    private func read(_ descriptor: Int32) {
        var buffer = [UInt8](repeating: 0, count: 65536)
        let count = Darwin.read(descriptor, &buffer, buffer.count)
        if count < 0, errno == EAGAIN || errno == EINTR { return }
        guard count > 0 else {
            reader?.cancel()
            reader = nil
            return endWithoutMessage()
        }
        guard let complete = lines.feed(buffer[..<count]) else { return end(.failed("JavaScript sent a message that is too large")) }
        for line in complete where result == nil && !isCancelled { handle(line) }
    }

    private func exited(signal: Int32?, code: Int32) {
        helper = nil
        exit = (signal, code)
        endWithoutMessage()
    }

    /// The last messages can still be in the pipe when the helper has ended, and the pipe can end before
    /// the reason is known. Only both together say that the helper left without a last message.
    private func endWithoutMessage() {
        guard reader == nil, let exit else { return }
        end(.failed(MicroAppJavaScriptHelper.failure(signal: exit.signal, code: exit.code)))
    }

    // MARK: Messages

    private func handle(_ line: Data) {
        guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              message["jsonrpc"] as? String == "2.0", let method = message["method"] as? String else { return unreadable() }
        if let id = message["id"] {
            guard let id = id as? Int, calls[id] == nil else { return unreadable() }
            return receive(id, method: method, argument: message["params"])
        }
        switch method {
        case "log":
            guard let text = (message["params"] as? [String: Any])?["text"] as? String else { return unreadable() }
            log(text)
        case "finished":
            end(.success)
        case "failed":
            let failure = MicroAppJavaScriptSyntax.Failure(message["params"], file: file, source: app.source)
            end(.failed(failure.line.map { "\(file):\($0): \(failure.message)" } ?? failure.message))
        default:
            unreadable()
        }
    }

    /// Not a mistake of the script: the helper itself is broken.
    private func unreadable() { end(.failed("JavaScript sent a message that Ting cannot read")) }

    private func receive(_ id: Int, method: String, argument: Any?) {
        callCount += 1
        // The prelude has the same two limits, so that a script gets its error at once. These count.
        guard callCount <= MicroAppJavaScriptEngine.maxCalls else {
            return end(.failed("the script made more than \(MicroAppJavaScriptEngine.maxCalls) calls"))
        }
        let request: MicroAppScriptRequest
        do {
            guard calls.count < MicroAppJavaScriptEngine.maxPendingCalls else {
                throw MicroAppScriptError(.limitExceeded, "more than \(MicroAppJavaScriptEngine.maxPendingCalls) calls at once; `await` some of them first")
            }
            request = try .parse(method: method, argument: argument, permissions: app.script?.permissions ?? [], title: app.shownName)
            // The panel holds one question; a second one would leave the first without an answer.
            if case .interact = request {
                guard question == nil else {
                    throw MicroAppScriptError(.limitExceeded, "another question is open; `await` it before the next `ask` or `choose`")
                }
                question = id
                timer?.cancel()
                timer = nil
                timeLeft -= ProcessInfo.processInfo.systemUptime - countingSince
            }
        } catch {
            return write(MicroAppJavaScriptHelper.answer(id, .failure(Self.scriptError(error))))
        }
        if case .show(let text, let style) = request {
            output = MicroAppScriptOutput(text: text, style: style)
            return write(MicroAppJavaScriptHelper.answer(id, .success("")))
        }
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let json = try await self.perform(request)
                try Task.checkCancellation()
                self.queue.async { self.answer(id, .success(json)) }
            } catch is CancellationError {
                // The person stopped the run, or its panel is gone.
                self.cancel()
            } catch {
                let failure = Self.scriptError(error)
                self.queue.async { self.answer(id, .failure(failure)) }
            }
        }
        calls[id] = (method, task)
    }

    private static func scriptError(_ error: Error) -> MicroAppScriptError {
        error as? MicroAppScriptError ?? MicroAppScriptError(.failed, "\(error)")
    }

    private func answer(_ id: Int, _ answer: Result<String, MicroAppScriptError>) {
        guard result == nil, !isCancelled, let call = calls.removeValue(forKey: id) else { return }
        if question == id {
            question = nil
            startTimer()
        }
        var line = MicroAppJavaScriptHelper.answer(id, answer)
        if line.count > MicroAppJavaScriptHelper.messageLimit {
            line = MicroAppJavaScriptHelper.answer(id, .failure(.init(.limitExceeded, "the answer of `\(call.method)` is too large")))
        }
        write(line)
    }

    // MARK: Calls

    /// Carries out a checked request and gives the answer as JSON; empty for `undefined`.
    private func perform(_ request: MicroAppScriptRequest) async throws -> String {
        try Task.checkCancellation()
        if isCancelled { throw CancellationError() }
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
            guard let handler = runner.interact else { throw unavailable("a question") }
            let answer = try question.validate(try await handler(question))
            if case .choose = question { return answer }
            return MicroAppJSON.quote(answer)
        case .show:
            // `receive` did it.
            return ""
        case .notify(let title, let message):
            try await runner.notify(title, message)
            return ""
        }
    }

    private func log(_ text: String) {
        guard !consoleCut else { return }
        let room = MicroAppJavaScriptEngine.consoleLimit - console.utf8.count
        if text.utf8.count < room {
            console += text + "\n"
        } else {
            console += String(decoding: text.utf8.prefix(max(0, room)), as: UTF8.self)
            consoleCut = true
        }
    }
}
