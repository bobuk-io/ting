@testable import TingRuntime
import AppKit
import XCTest
import TingCore
@testable import Ting

/// Scripts in the real engine with fake handlers: no Lingva, no network, no notification and a private
/// pasteboard. Every script here ends by itself: a test must not leave an endless loop behind, because
/// nothing can stop it.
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

    private let calls = Calls()
    private let notes = Notes()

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
        let calls = self.calls, notes = self.notes
        var runner = MicroAppRunner()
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
        XCTAssertNil(MicroAppJavaScriptSyntax.issue(text, "translate-clipboard.js"))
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
        let broken = MicroAppJavaScriptSyntax.issue(Self.source("async function run(ting) {\n    let = = 1\n}\n"), "sample.js")
        XCTAssertEqual(broken?.line, 9)
        XCTAssertEqual(broken?.message.hasPrefix("SyntaxError"), true)
        let module = MicroAppJavaScriptSyntax.issue(Self.source("import { a } from './a.js'\nasync function run(ting) {}\n"), "sample.js")
        XCTAssertEqual(module?.line, 8)
        XCTAssertEqual(module?.message.contains("one file"), true)
        // Checking runs nothing: this throws only when it runs.
        XCTAssertNil(MicroAppJavaScriptSyntax.issue(Self.source("throw new Error('ran')\nasync function run(ting) {}\n"), "sample.js"))
    }

    func testTheConsoleToolRefusesToRunAScript() {
        XCTAssertThrowsError(try MicroAppCLI.load("sample.js")) { XCTAssertTrue("\($0)".contains("only in the Ting app"), "\($0)") }
    }

    // MARK: Time limit and cancel

    func testTheTimeLimitEndsAWaitingRunAndCancelsItsCall() async throws {
        let cancelled = expectation(description: "the call was cancelled")
        var runner = runner()
        runner.timeLimit = 0.2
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
        var runner = runner { _ in try await Task.sleep(for: .milliseconds(700)); return "slow" }
        runner.timeLimit = 0.5
        let text = try await shown("async function run(ting) { await ting.show(await ting.ask('x')) }", runner: runner)
        XCTAssertEqual(text, "slow")
    }

    /// The end does not wait for JavaScript, and what the script asks after it reaches nothing.
    func testABusyScriptIsCutOffAtTheTimeLimit() async throws {
        var runner = runner()
        runner.timeLimit = 0.2
        let start = Date()
        let result = try await run("""
        async function run(ting) {
            const end = Date.now() + 1500
            while (Date.now() < end) {}
            await ting.clipboard.write("late")
        }
        """, runner: runner)
        XCTAssertEqual(result, .timeout(MicroAppRunOutput()))
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.2)
        try await Task.sleep(for: .milliseconds(1700))
        XCTAssertEqual(calls.writes, [])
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
