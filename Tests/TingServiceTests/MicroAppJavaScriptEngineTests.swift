@testable import TingRuntime
import AppKit
import XCTest
import TingCore
@testable import Ting

/// Scripts in the real `ting-micro js-host` with fake handlers: no Lingva, no network, no notification
/// and a private pasteboard. After each test no helper may be left, whatever its script did.
@MainActor
final class MicroAppJavaScriptEngineTests: XCTestCase {
    private static let example = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/micro-apps/javascript/translate-clipboard.js")

    /// What the fake handlers were asked. Used on the main actor only.
    @MainActor
    private final class Calls {
        var clipboard = "Hello"
        var writes: [String] = []
        var requests: [MicroAppBuiltinRequest] = []
        var questions: [MicroAppInteraction] = []
    }

    private final class Notes: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String] = []
        func add(_ value: String) { lock.withLock { values.append(value) } }
        var all: [String] { lock.withLock { values } }
    }

    private struct Failure: Error, CustomStringConvertible { var description: String }

    private final class Helpers: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [pid_t] = []
        func add(_ value: pid_t) { lock.withLock { values.append(value) } }
        var all: [pid_t] { lock.withLock { values } }
    }

    private let calls = Calls()
    private let notes = Notes()
    private let helpers = Helpers()

    private static var tingMicro: URL {
        Bundle(for: MicroAppJavaScriptEngineTests.self).bundleURL.deletingLastPathComponent().appendingPathComponent("ting-micro")
    }

    override func tearDown() async throws {
        try await assertNoHelperIsLeft()
    }

    /// A killed process needs a moment to end. It is gone when no process has its number any more.
    private func assertNoHelperIsLeft(file: StaticString = #filePath, line: UInt = #line) async throws {
        let end = Date().addingTimeInterval(3)
        func left() -> [pid_t] { helpers.all.filter { kill($0, 0) == 0 || errno != ESRCH } }
        while !left().isEmpty, Date() < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(left(), [], "helpers still run", file: file, line: line)
    }

    /// `body` starts on line 8 of the file.
    private static func source(_ body: String, permissions: [MicroAppPermission] = MicroAppPermission.allCases, timeout: Int = 20) -> String {
        """
        /*---
        format: ting.app/1
        name: Sample
        description: d
        permissions: [\(permissions.map(\.rawValue).joined(separator: ", "))]
        timeout: \(timeout)
        ---*/

        """ + body
    }

    private func app(_ body: String, permissions: [MicroAppPermission] = MicroAppPermission.allCases) throws -> MicroApp {
        try MicroAppChecker.check(Self.source(body, permissions: permissions), fileName: "sample.js").get()
    }

    private func runner(answer: @escaping @Sendable (MicroAppInteraction) async throws -> String = { _ in "0" }) -> MicroAppRunner {
        let calls = self.calls, notes = self.notes, helpers = self.helpers
        var runner = MicroAppRunner()
        runner.javaScriptHelper = Self.tingMicro
        runner.javaScriptStarted = { helpers.add($0) }
        runner.path = { XCTFail("a script needs no PATH"); return "" }
        runner.builtin = { request in
            calls.requests.append(request)
            switch request {
            case .lingvaLanguages: return #"[{"code":"en","name":"English"},{"code":"de","name":"German"}]"#
            case .lingvaTranslate(let text, _, let to):
                if text == "fail" { throw Failure(description: "no engine") }
                return to.map { "[\($0.code)] \"\(text)\"" } ?? #"{"en":"Hello","de":"Hallo"}"#
            }
        }
        runner.readClipboard = { calls.clipboard }
        runner.writeClipboard = { calls.writes.append($0) }
        runner.notify = { notes.add("\($0): \($1)") }
        runner.interact = { question in
            await MainActor.run { calls.questions.append(question) }
            return try await answer(question)
        }
        return runner
    }

    private func run(_ body: String, permissions: [MicroAppPermission] = MicroAppPermission.allCases,
                     runner: MicroAppRunner? = nil) async throws -> MicroAppRunResult {
        await (runner ?? self.runner()).run(try app(body, permissions: permissions))
    }

    private func shown(_ body: String, permissions: [MicroAppPermission] = MicroAppPermission.allCases,
                       runner: MicroAppRunner? = nil, file: StaticString = #filePath, line: UInt = #line) async throws -> String? {
        let result = try await run(body, permissions: permissions, runner: runner)
        guard case .script(let output) = result else {
            XCTFail("\(result)", file: file, line: line)
            return nil
        }
        return output.text
    }

    private func error(_ body: String, permissions: [MicroAppPermission] = MicroAppPermission.allCases,
                       runner: MicroAppRunner? = nil, file: StaticString = #filePath, line: UInt = #line) async throws -> String {
        let result = try await run(body, permissions: permissions, runner: runner)
        guard case .scriptFailed(let output) = result else {
            XCTFail("\(result)", file: file, line: line)
            return ""
        }
        return output.stderr
    }

    // MARK: Calls

    func testTheExampleTranslatesIntoAllLanguagesThenCopiesTheChosenText() async throws {
        let text = try String(contentsOf: Self.example, encoding: .utf8)
        let app = try MicroAppChecker.check(text, fileName: "translate-clipboard.js").get()
        XCTAssertNil(MicroAppJavaScriptSyntax.issue(text, "translate-clipboard.js", helper: Self.tingMicro))
        let result = await runner { _ in "1" }.run(app)
        XCTAssertEqual(result, .script(MicroAppScriptOutput()), "Nothing is shown after the copy")
        XCTAssertEqual(calls.requests, [.lingvaTranslate(text: "Hello", from: nil, to: nil)])
        guard case .choose(_, let choices, _, _, _)? = calls.questions.first else { return XCTFail("no question") }
        XCTAssertEqual(choices.map(\.title), ["Hello", "Hallo"])
        XCTAssertEqual(choices.map(\.subtitle), ["en", "de"])
        XCTAssertEqual(calls.writes, ["Hallo"])
        XCTAssertEqual(notes.all, [])
    }

    func testAnswersHaveTheirTypes() async throws {
        let text = try await shown("""
        async function run(ting) {
            const languages = await ting.lingva.languages()
            const all = await ting.call("lingva:translate", { text: "x" })
            const one = await ting.lingva.translate({ text: "a\\nб", to: "de" })
            const nothing = await ting.clipboard.write("w")
            await ting.show(JSON.stringify([languages[1].name, all.de, one, nothing === undefined]))
        }
        """)
        XCTAssertEqual(text, #"["German","Hallo","[de] \"a\nб\"",true]"#)
    }

    func testChooseGivesBackAnyValueAndAskTheText() async throws {
        let runner = runner { question in if case .ask = question { return "typed" }; return "1" }
        let text = try await shown("""
        async function run(ting) {
            const same = { deep: [1] }
            const items = [{ title: "A", value: 1 }, { title: "A", value: same }]
            const picked = await ting.choose({ title: "Pick", items })
            await ting.show({ text: `${picked === same} ${await ting.ask("Name")}`, style: "text" })
        }
        """, runner: runner)
        XCTAssertEqual(text, "true typed")
    }

    func testTheLastShowWinsAndNotifyUsesTheName() async throws {
        let text = try await shown("async function run(ting) { await ting.show('a'); await ting.notify('hi'); await ting.show('b') }")
        XCTAssertEqual(text, "b")
        XCTAssertEqual(notes.all, ["Sample: hi"])
    }

    func testAMissingPermissionReachesNoHandler() async throws {
        let text = try await shown("""
        async function run(ting) {
            const codes = []
            for (const call of [() => ting.clipboard.read(), () => ting.clipboard.write("x"), () => ting.notify("x"),
                                () => ting.lingva.languages(), () => ting.call("lingva:translate", { text: "x" })]) {
                try { await call() } catch (error) { codes.push(error.code) }
            }
            await ting.show(codes.join())
        }
        """, permissions: [])
        XCTAssertEqual(text, Array(repeating: "permission_denied", count: 5).joined(separator: ","))
        XCTAssertEqual(calls.requests, [])
        XCTAssertEqual(calls.writes, [])
        XCTAssertEqual(notes.all, [])
    }

    func testASecondQuestionIsRefusedWhileOneIsOpen() async throws {
        let runner = runner { _ in try await Task.sleep(for: .milliseconds(50)); return "first" }
        let text = try await shown("""
        async function run(ting) {
            const answers = await Promise.allSettled([ting.ask("One"), ting.ask("Two")])
            await ting.show(answers.map(a => a.value ?? a.reason.code).sort().join())
        }
        """, runner: runner)
        XCTAssertEqual(text, "first,limit_exceeded")
        XCTAssertEqual(calls.questions.map(\.prompt), ["One"])
    }

    func testTooManyCallsAtOnceAndInAll() async throws {
        let refused = try await shown("""
        async function run(ting) {
            const all = await Promise.allSettled(Array.from({ length: 20 }, () => ting.clipboard.read()))
            await ting.show(String(all.filter(a => a.reason?.code === "limit_exceeded").length))
        }
        """)
        XCTAssertEqual(refused, "4")
        let endless = try await error("async function run(ting) { for (;;) await ting.show('x') }")
        XCTAssertTrue(endless.contains("more than 1000 calls"), endless)
    }

    func testARefusedCallNobodyWaitedForFailsTheRun() async throws {
        let message = try await error("async function run(ting) { for (let i = 0; i < 17; i++) ting.clipboard.write(String(i)) }")
        XCTAssertEqual(message, "more than 16 calls at once; `await` some of them first")
    }

    func testAsManyCallsAsAllowedNeedNoAwait() async throws {
        let result = try await run("async function run(ting) { for (let i = 0; i < 16; i++) ting.clipboard.write(String(i)) }")
        XCTAssertEqual(result, .script(MicroAppScriptOutput()))
        XCTAssertEqual(Set(calls.writes), Set((0..<16).map(String.init)))
        XCTAssertEqual(calls.writes.count, 16)
    }

    /// Far more refusals than the helper takes from Ting at once, and room for new calls afterwards.
    func testABurstOfRefusedCallsCanBeHandled() async throws {
        let text = try await shown("""
        async function run(ting) {
            const counts = []
            for (let round = 0; round < 2; round++) {
                const all = await Promise.allSettled(Array.from({ length: 400 }, () => ting.clipboard.read()))
                counts.push(all.filter(a => a.status === "fulfilled").length, all.filter(a => a.reason?.code === "limit_exceeded").length)
            }
            await ting.show(counts.join())
        }
        """)
        XCTAssertEqual(text, "16,384,16,384")
    }

    // MARK: Isolation

    func testEachRunStartsFreshAndHasNoOtherAPI() async throws {
        let body = """
        globalThis.count = (globalThis.count ?? 0) + 1
        async function run(ting) {
            const names = ["require", "process", "fetch", "XMLHttpRequest", "setTimeout", "window", "document", "ting", "send"]
            let imported = "imported"
            try { await import("./other.js") } catch { imported = "refused" }
            await ting.show([count, names.filter(name => name in globalThis).length, imported].join())
        }
        """
        for _ in 0..<2 {
            let text = try await shown(body)
            XCTAssertEqual(text, "1,0,refused")
        }
    }

    // MARK: Failures

    func testAnErrorNamesItsLineAndBringsTheConsole() async throws {
        let result = try await run("async function run(ting) {\n    console.log('step', { a: 1 })\n    throw new Error('no')\n}\n")
        guard case .scriptFailed(let output) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(output.stderr, "sample.js:10: Error: no")
        XCTAssertEqual(output.stdout, "step {\"a\":1}\n")
    }

    func testAFailedCallNamesTheLineThatAsked() async throws {
        let message = try await error("async function run(ting) {\n    await ting.clipboard.read()\n    await ting.lingva.translate({ text: 'fail' })\n}\n")
        XCTAssertEqual(message, "sample.js:10: no engine")
    }

    func testAFailedCallNobodyWaitedForFailsTheRun() async throws {
        let message = try await error("async function run(ting) { ting.lingva.translate({ text: 'fail' }) }")
        XCTAssertEqual(message, "no engine")
        // One that works is finished before the run ends.
        _ = try await run("async function run(ting) { ting.clipboard.write('late') }")
        XCTAssertEqual(calls.writes, ["late"])
    }

    func testARunThatWaitsForNothingEndsAtOnce() async throws {
        let message = try await error("async function run(ting) { await new Promise(() => {}) }")
        XCTAssertTrue(message.contains("never ends"), message)
    }

    func testSyntaxErrorsHaveALineAndImportsAHint() throws {
        let broken = MicroAppJavaScriptSyntax.issue(Self.source("async function run(ting) {\n    let = = 1\n}\n"), "sample.js", helper: Self.tingMicro)
        XCTAssertEqual(broken?.line, 9)
        XCTAssertEqual(broken?.message.hasPrefix("SyntaxError"), true)
        let module = MicroAppJavaScriptSyntax.issue(Self.source("import { a } from './a.js'\nasync function run(ting) {}\n"), "sample.js", helper: Self.tingMicro)
        XCTAssertEqual(module?.line, 8)
        XCTAssertEqual(module?.message.contains("one file"), true)
        // Checking runs nothing: this throws only when it runs.
        XCTAssertNil(MicroAppJavaScriptSyntax.issue(Self.source("throw new Error('ran')\nasync function run(ting) {}\n"), "sample.js", helper: Self.tingMicro))
        // Deep nesting ends as an error of the parser, not as a crash of the helper.
        let deep = Self.source("async function run(ting) { return " + String(repeating: "(", count: 100_000) + " }")
        let nested = MicroAppJavaScriptSyntax.issue(deep, "sample.js", helper: Self.tingMicro)
        XCTAssertNotNil(nested)
        XCTAssertEqual(nested?.message.contains("not checked"), false, nested?.message ?? "")
    }

    func testACheckThatCannotRunIsNotAGoodFile() {
        let source = Self.source("async function run(ting) {}\n")
        for helper in ["/nonexistent/ting-micro", "/usr/bin/true"] {
            let issue = MicroAppJavaScriptSyntax.issue(source, "sample.js", helper: URL(fileURLWithPath: helper))
            XCTAssertEqual(issue?.message.contains("was not checked"), true, helper)
        }
    }

    func testTheConsoleToolRefusesToRunAScript() {
        XCTAssertThrowsError(try MicroAppCLI.load("sample.js")) { XCTAssertTrue("\($0)".contains("only in the Ting app"), "\($0)") }
    }

    // MARK: Time limit and cancel

    func testTheTimeLimitEndsAWaitingRunAndCancelsItsCall() async throws {
        let cancelled = expectation(description: "the call was cancelled")
        var runner = runner()
        // Long enough for the helper to start on a busy Mac.
        runner.timeLimit = 1.5
        runner.builtin = { _ in
            do { try await Task.sleep(for: .seconds(30)) } catch { cancelled.fulfill(); throw error }
            return "[]"
        }
        let result = try await run("async function run(ting) { console.log('asked'); await ting.lingva.languages(); await ting.clipboard.write('late') }",
                                   runner: runner)
        XCTAssertEqual(result, .timeout(MicroAppRunOutput(stdout: "asked\n")))
        await fulfillment(of: [cancelled], timeout: 5)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(calls.writes, [])
    }

    func testAnOpenQuestionDoesNotCount() async throws {
        var runner = runner { _ in try await Task.sleep(for: .milliseconds(2000)); return "slow" }
        runner.timeLimit = 1.5
        let text = try await shown("async function run(ting) { await ting.show(await ting.ask('x')) }", runner: runner)
        XCTAssertEqual(text, "slow")
    }

    /// The limit of the whole run comes before that of the processor time here.
    func testTheTimeLimitKillsAnEndlessLoop() async throws {
        let loops = ["while (true) {}", "for (;;) { try { while (true) {} } catch {} finally { continue } }", "for (;;) await null",
                     "Array.prototype.indexOf.call({ length: Number.MAX_SAFE_INTEGER }, 1)"]
        for loop in loops {
            var runner = runner()
            runner.timeLimit = 1.5
            let start = Date()
            let result = try await run("async function run(ting) { await ting.clipboard.write('in'); \(loop) }", runner: runner)
            XCTAssertEqual(result, .timeout(MicroAppRunOutput()), loop)
            XCTAssertLessThan(Date().timeIntervalSince(start), 4, loop)
            try await assertNoHelperIsLeft()
        }
        XCTAssertEqual(calls.writes, Array(repeating: "in", count: loops.count), "Every loop was reached")
        XCTAssertEqual(helpers.all.count, loops.count)
    }

    func testCancelKillsAnEndlessLoop() async throws {
        let app = try app("async function run(ting) { await ting.clipboard.write('in'); while (true) {} }")
        let task = Task { [runner = runner()] in await runner.run(app) }
        try await waitUntil { calls.writes == ["in"] }
        try await Task.sleep(for: .milliseconds(100))
        let start = Date()
        task.cancel()
        let result = await task.value
        XCTAssertEqual(result, .cancelled(MicroAppRunOutput()))
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
        XCTAssertEqual(helpers.all.count, 1)
        try await assertNoHelperIsLeft()
    }

    func testCancelBeforeOrDuringTheStartLeavesNothing() async throws {
        let app = try app("async function run(ting) { while (true) {} }")
        for delay in [0, 1, 5, 20] {
            let task = Task { [runner = runner()] in await runner.run(app) }
            if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
            task.cancel()
            let result = await task.value
            XCTAssertEqual(result, .cancelled(MicroAppRunOutput()), "\(delay) ms")
        }
    }

    /// A shell stands for Ting: it starts the helper and is killed while the script loops. Its end alone must
    /// stop the helper, with standard input still open in this test, and so must the end of the input alone.
    func testTheHelperExitsWhenItsParentIsGone() async throws {
        for parentIsKilled in [true, false] {
            let shell = Process(), input = Pipe(), output = Pipe()
            shell.executableURL = URL(fileURLWithPath: "/bin/sh")
            // A background job of a shell reads /dev/null unless its input is named. The first line is its number.
            shell.arguments = ["-c", #"exec 3<&0; "$0" js-host <&3 3<&- & echo $!; exec 3<&- </dev/null; wait"#, Self.tingMicro.path]
            shell.environment = [:]
            shell.standardInput = input
            shell.standardOutput = output
            try shell.run()
            defer { if shell.isRunning { kill(shell.processIdentifier, SIGKILL) } }
            let source = "async function run(ting) { console.log('in'); while (true) {} }"
            XCTAssertTrue(MicroAppJavaScriptHelper.write(MicroAppJavaScriptHelper.start("run", file: "sample.js", source: source),
                                                         to: input.fileHandleForWriting.fileDescriptor))
            var seen = ""
            while !seen.contains(#""text":"in""#) {
                let data = output.fileHandleForReading.availableData
                guard !data.isEmpty else { return XCTFail("the helper ended early: \(seen)") }
                seen += String(decoding: data, as: UTF8.self)
            }
            let helper = try XCTUnwrap(seen.split(separator: "\n").compactMap { pid_t($0) }.first)
            helpers.add(helper)
            XCTAssertEqual(kill(helper, 0), 0, "The script loops")
            // Much sooner than the limit of the processor time would end it.
            if parentIsKilled { kill(shell.processIdentifier, SIGKILL) } else { try input.fileHandleForWriting.close() }
            try await assertNoHelperIsLeft()
            try? input.fileHandleForWriting.close()
        }
    }

    func testTheProcessorTimeOfAScriptIsLimited() async throws {
        let start = Date()
        let message = try await error("async function run(ting) { for (;;) { try { while (true) {} } catch {} } }")
        XCTAssertEqual(message, "the script used more than 5 seconds of processor time")
        XCTAssertGreaterThan(Date().timeIntervalSince(start), 4)
        try await assertNoHelperIsLeft()
    }

    // MARK: Memory and size limits

    func testMemoryIsLimited() async throws {
        let message = try await error("async function run(ting) {\n    const all = []\n    for (;;) all.push(new Array(1000).fill(all.length))\n}\n")
        XCTAssertTrue(message.contains("memory"), message)
        // The engine lets no `catch` handle this, before the first answer and after it.
        for start in ["", "await ting.show('x')"] {
            let message = try await error("""
            async function run(ting) {
                \(start)
                try { new Uint8Array(100 * 1024 * 1024) } catch {}
                await ting.clipboard.write("went on")
            }
            """)
            XCTAssertEqual(message, "sample.js:10: InternalError: out of memory")
        }
        XCTAssertEqual(calls.writes, [])
        // Small values fill the heap to its end, where even the report of the error can get lost.
        for value in ["{ x: all.length }", "'abc' + all.length"] {
            let message = try await error("async function run(ting) { await ting.show('x'); const all = []; while (true) all.push(\(value)) }")
            XCTAssertTrue(message.contains("memory"), "\(value): \(message)")
        }
        // The engine throws `null` when the heap is full. One of the script is still called what it is.
        let null = try await error("async function run(ting) { throw null }")
        XCTAssertTrue(null.contains("threw `null`"), null)
    }

    func testAnErrorInAMicrotaskFailsTheRun() async throws {
        let message = try await error("async function run(ting) {\n    queueMicrotask(() => { throw new Error('late') })\n    await ting.show('x')\n}\n")
        XCTAssertEqual(message, "sample.js:9: Error: late")
    }

    /// Only the two known requests may reach the engine: anything else must not run the file.
    func testTheHelperRefusesAnUnknownRequest() throws {
        let source = "console.log('ran'); async function run(ting) {}"
        func answer(_ request: Data) throws -> String {
            let running = try MicroAppJavaScriptHelper.launch(Self.tingMicro)
            helpers.add(running.process.processIdentifier)
            XCTAssertTrue(MicroAppJavaScriptHelper.write(request, to: running.input.fileDescriptor))
            let output = String(decoding: running.output.readDataToEndOfFile(), as: UTF8.self)
            try? running.input.close()
            running.process.waitUntilExit()
            return output
        }
        let good = String(decoding: MicroAppJavaScriptHelper.start("run", file: "sample.js", source: source), as: UTF8.self)
        let ran = try answer(Data(good.utf8))
        XCTAssertTrue(ran.contains(#""text":"ran""#) && ran.contains(#""method":"finished""#), ran)
        let checked = try answer(MicroAppJavaScriptHelper.start("check", file: "sample.js", source: source))
        XCTAssertTrue(checked.contains(#""method":"finished""#) && !checked.contains("ran"), checked)
        for (part, other) in [(#""method":"run""#, #""method":"bogus""#), (#""method":"run""#, #""method":"Run""#),
                              (#""jsonrpc":"2.0""#, #""jsonrpc":"1.0""#), (#""jsonrpc":"2.0","#, ""),
                              (#""version":1"#, #""version":0"#)] {
            let bad = good.replacingOccurrences(of: part, with: other)
            XCTAssertNotEqual(bad, good)
            let refused = try answer(Data(bad.utf8))
            XCTAssertTrue(refused.contains(#""method":"failed""#) && !refused.contains(#""text":"ran""#), "\(other): \(refused)")
        }
    }

    func testEndlessRecursionIsAnError() async throws {
        let message = try await error("function deeper(n) { return deeper(n + 1) + 1 }\nasync function run(ting) { deeper(0) }\n")
        XCTAssertTrue(message.lowercased().contains("stack"), message)
    }

    func testTooLargeMessagesFailTheirCallOnly() async throws {
        // Short enough as text, but each of these characters takes six bytes in JSON.
        calls.clipboard = String(repeating: "\u{1}", count: 300_000)
        let text = try await shown("""
        async function run(ting) {
            const codes = []
            for (const call of [() => ting.show("x".repeat(1024 * 1024)), () => ting.clipboard.read(), () => ting.show("\\ud83d")]) {
                try { await call() } catch (error) { codes.push(error.code) }
            }
            await ting.show(codes.join())
        }
        """)
        XCTAssertEqual(text, "limit_exceeded,limit_exceeded,invalid_argument")
    }

    /// The error repeats the wrong name, which must not make the answer larger than a message.
    /// Each call just fits, and its error would not.
    func testAnErrorAboutAHugeNameCanBeCaught() async throws {
        let wrong = ["ting.call('x'.repeat(1048476))", "ting.call('\\u0001'.repeat(174745))", "ting.show({ ['x'.repeat(1048500)]: 1 })"]
        for call in wrong {
            let text = try await shown("""
            async function run(ting) {
                let seen = "nothing"
                try { await \(call) } catch (error) { seen = [error.code, error.message.length < 1048576].join() }
                await ting.show(seen)
            }
            """)
            XCTAssertEqual(text, "invalid_argument,true", call)
        }
    }

    func testAFailureAnswerIsShortenedOnlyWhenItMust() throws {
        func message(_ text: String) throws -> String {
            let line = MicroAppJavaScriptHelper.answer(1, .failure(.init(.failed, text)))
            XCTAssertLessThanOrEqual(line.count, MicroAppJavaScriptHelper.messageLimit)
            let error = try XCTUnwrap((JSONSerialization.jsonObject(with: line) as? [String: Any])?["error"] as? [String: Any])
            XCTAssertEqual((error["data"] as? [String: Any])?["code"] as? String, "failed")
            return try XCTUnwrap(error["message"] as? String)
        }
        let fitting = String(repeating: "x", count: 1_000_000)
        XCTAssertEqual(try message(fitting), fitting)
        // One Character of a million scalars: a prefix of Characters would shorten nothing.
        let marks = "e" + String(repeating: "\u{301}", count: 1_000_000)
        XCTAssertEqual(try message(marks).unicodeScalars.count, 8001)
    }

    /// Ting reads the argument inside a message, so one level deeper than the script wrote it.
    func testTooDeepNestingCanBeCaught() async throws {
        for depth in [509, 510, 511, 512, 5000] {
            let text = try await shown("""
            async function run(ting) {
                let value = 1
                for (let i = 0; i < \(depth); i++) value = [value]
                let seen = "nothing"
                try { await ting.show({ text: value }) } catch (error) { seen = error.code }
                await ting.show(seen)
            }
            """)
            XCTAssertEqual(text, "invalid_argument", "\(depth)")
        }
    }

    func testTextAndTheOrderOfKeysArriveUnchanged() async throws {
        let sample = "a\u{0}\u{2028}\u{85}\r\n\t\"\\ 👩‍👩‍👧 é"
        calls.clipboard = sample
        var runner = runner()
        runner.builtin = { _ in "{\"zu\": \"1\",\n \"en\": \"2\", \"de\": \"3\"}" }
        let text = try await shown("""
        async function run(ting) {
            const text = await ting.clipboard.read()
            await ting.clipboard.write(text)
            await ting.show(Object.keys(await ting.lingva.translate({ text: "x" })).join())
        }
        """, runner: runner)
        XCTAssertEqual(text, "zu,en,de")
        XCTAssertEqual(calls.writes.map { Array($0.utf8) }, [Array(sample.utf8)])
    }

    func testTheConsoleIsCut() async throws {
        let result = try await run("async function run(ting) { for (let i = 0; i < 5000; i++) console.log('x'.repeat(100)); throw new Error('no') }")
        guard case .scriptFailed(let output) = result else { return XCTFail("\(result)") }
        XCTAssertTrue(output.stdout.hasSuffix("… (console cut)"))
        XCTAssertLessThan(output.stdout.utf8.count, MicroAppJavaScriptEngine.consoleLimit + 100)
        XCTAssertTrue(output.stderr.hasSuffix("Error: no"), output.stderr)
    }

    // MARK: A broken helper

    func testABrokenHelperFailsTheRun() async throws {
        // `true` ends at once, also while Ting still writes the file to it; `echo` answers with other text.
        for (helper, expected) in [("/nonexistent/ting-micro", "could not start"), ("/usr/bin/true", "stopped unexpectedly"),
                                   ("/bin/echo", "cannot read")] {
            var runner = runner()
            runner.javaScriptHelper = URL(fileURLWithPath: helper)
            let message = try await error("async function run(ting) {}\n//" + String(repeating: "x", count: 200_000), runner: runner)
            XCTAssertTrue(message.contains(expected), "\(helper): \(message)")
        }
    }

    func testCancelEndsTheRunBeforeALateAnswer() async throws {
        let started = expectation(description: "the call started")
        var runner = runner()
        // Ignores the cancel, as a careless service would.
        runner.builtin = { _ in
            started.fulfill()
            await withCheckedContinuation { done in DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { done.resume() } }
            return "[]"
        }
        let app = try app("async function run(ting) { await ting.lingva.languages(); await ting.clipboard.write('late') }")
        let task = Task { [runner] in await runner.run(app) }
        await fulfillment(of: [started], timeout: 5)
        task.cancel()
        let result = await task.value
        XCTAssertEqual(result, .cancelled(MicroAppRunOutput()))
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(calls.writes, [])
    }

    // MARK: The flow

    private func flow(_ body: String, approve: Bool = true) throws -> MicroAppFlowController {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ting-script-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let catalog = MicroAppCatalog.load([("sample.js", Self.source(body))])
        let entry = try XCTUnwrap(catalog.entries.first)
        XCTAssertEqual(entry.issues, [])
        let approvals = MicroAppApprovalStore(url: directory.appendingPathComponent("approvals.json"))
        if approve { try approvals.approve(id: "sample", hash: entry.approvalHash(translationEngine: .deepl)) }
        let pasteboard = NSPasteboard(name: .init("io.bobuk.ting.tests." + UUID().uuidString))
        addTeardownBlock { @MainActor in pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("before", forType: .string)
        let flow = MicroAppFlowController(approvals: approvals,
                                          values: MicroAppValueStore(url: directory.appendingPathComponent("values.json")),
                                          runner: runner(), pasteboard: pasteboard, presentsWindow: false, frontmost: { nil })
        addTeardownBlock { @MainActor in flow.close() }
        flow.runningPanelDelay = .zero
        flow.translationEngine = { .deepl }
        flow.onToast = { [notes] message, _, _ in notes.add("toast \(message)") }
        flow.setCatalog(catalog)
        return flow
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let end = Date().addingTimeInterval(20)
        while !condition(), Date() < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), "timed out")
    }

    func testAScriptWaitsForApprovalOfItsWholeFile() async throws {
        let flow = try flow("async function run(ting) { await ting.show('ran') }", approve: false)
        flow.start(id: "sample")
        guard case .approval(let app, let file) = flow.session.state else { return XCTFail("no approval") }
        XCTAssertTrue(file.hasSuffix("/sample.js"), file)
        XCTAssertTrue(app.approvalText.hasPrefix("/*---"))
        XCTAssertEqual(flow.session.approvalEngine, .deepl)
        flow.handle(.commandEnter)
        try await waitUntil { if case .result = flow.session.state { true } else { false } }
        guard case .result(let content) = flow.session.state else { return }
        XCTAssertEqual(content.text, "ran")
    }

    func testAskThenAClipboardWriteEndsWithoutAMessage() async throws {
        let flow = try flow("async function run(ting) { await ting.clipboard.write(await ting.clipboard.read() + ' ' + await ting.ask('Add')) }")
        flow.start(id: "sample")
        try await waitUntil { flow.session.interaction != nil }
        flow.session.interaction?.text = "after"
        flow.handle(.enter)
        try await waitUntil { flow.session.state == .closed }
        XCTAssertEqual(flow.pasteboard.string(forType: .string), "before after")
        XCTAssertEqual(notes.all, [])
    }

    func testEscInAQuestionStopsTheScript() async throws {
        let flow = try flow("async function run(ting) { try { await ting.ask('x') } finally { await ting.clipboard.write('late') } }")
        flow.start(id: "sample")
        try await waitUntil { flow.session.interaction != nil }
        flow.handle(.escape)
        XCTAssertEqual(flow.session.state, .closed)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(flow.pasteboard.string(forType: .string), "before")
        XCTAssertEqual(flow.session.state, .closed)
    }
}
