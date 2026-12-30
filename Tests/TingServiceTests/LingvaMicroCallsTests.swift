import AppKit
import XCTest
import TingCore
import TingRuntime
@testable import Ting

/// Answers from a closure and records every request. No network and no Keychain.
@MainActor
private final class FakeEngine: LingvaEngine {
    struct Request: Equatable {
        var text: String
        var target: String
        var source: String?
    }

    private(set) var requests: [Request] = []
    private(set) var running = 0
    private(set) var mostRunning = 0
    private(set) var cancelled = 0
    var answer: @MainActor (Request) async throws -> LingvaResult = { LingvaResult(text: "[\($0.target)] \($0.text)", detected: "EN") }

    func translate(_ text: String, to target: LingvaLanguage, from source: LingvaLanguage?, key: String) async throws -> LingvaResult {
        let request = Request(text: text, target: target.code, source: source?.code)
        requests.append(request)
        running += 1
        mostRunning = max(mostRunning, running)
        defer { running -= 1 }
        do { return try await answer(request) } catch {
            if error is CancellationError { cancelled += 1 }
            throw error
        }
    }

    func translate(_ texts: [String], to target: LingvaLanguage, from source: LingvaLanguage?, key: String,
                   context: String?) async throws -> [String] {
        XCTFail("a micro-app call never asks for synonyms")
        return texts
    }
}

@MainActor
final class LingvaMicroCallsTests: XCTestCase {
    private var directory: URL!
    private var store: LingvaStore!
    private var engine: FakeEngine!
    private var calls: LingvaMicroCalls!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ting-lingva-calls-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = LingvaStore(keys: LingvaMemoryKeys(), configFolder: directory)
        _ = store.setKey("secret-key", for: .deepl)
        let engine = FakeEngine()
        self.engine = engine
        calls = LingvaMicroCalls(store: store) { _, _ in engine }
        configure(["en", "ru"])
    }

    override func tearDown() async throws {
        calls = nil
        store = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func configure(_ languages: [String], engine: LingvaSettings.Engine = .deepl, enabled: Bool = true) {
        var settings = LingvaSettings()
        settings.enabled = enabled
        settings.engine = engine
        settings.languages = languages.map { LingvaLanguage($0) }
        store.apply(settings)
    }

    private func translate(_ text: String, from: LingvaLanguage? = nil, to: LingvaLanguage? = nil,
                           approved: LingvaSettings.Engine? = .deepl) async throws -> String {
        try await calls.run(.lingvaTranslate(text: text, from: from, to: to), approvedEngine: approved)
    }

    private func failure(_ body: () async throws -> String, file: StaticString = #filePath, line: UInt = #line) async -> String {
        do {
            let result = try await body()
            XCTFail("no failure: \(result)", file: file, line: line)
            return ""
        } catch { return "\(error)" }
    }

    func testLanguagesInRowOrder() async throws {
        configure(["ru", "en"])
        let json = try await calls.run(.lingvaLanguages, approvedEngine: nil)
        let items = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: String]])
        XCTAssertEqual(items.map { $0["code"] }, ["ru", "en"])
        XCTAssertEqual(items.map { $0["name"] }, [LingvaLanguage.ru.name, LingvaLanguage.en.name])
        XCTAssertEqual(engine.requests, [])
    }

    func testAllLanguagesKeepTheDetectedRowAsGiven() async throws {
        let json = try await translate("Helo \"you\"")
        XCTAssertEqual(json, #"{"en":"Helo \"you\"","ru":"[ru] Helo \"you\""}"#)
        XCTAssertEqual(Set(engine.requests.map(\.target)), ["en", "ru"])
        XCTAssertTrue(engine.requests.allSatisfy { $0.source == nil }, "The engine detects; no local guess is sent")
    }

    /// Only English is configured and the text is Russian: the local guess can only say English.
    func testOneConfiguredRowIsTranslatedNotGuessed() async throws {
        configure(["en"])
        engine.answer = { _ in LingvaResult(text: "Hello", detected: "RU") }
        let single = try await translate("Привет", to: .en)
        XCTAssertEqual(single, "Hello")
        let all = try await translate("Привет")
        XCTAssertEqual(all, #"{"en":"Hello"}"#)
        XCTAssertEqual(engine.requests.map(\.source), [nil, nil])
    }

    func testExplicitSourceAndUnlistedTarget() async throws {
        let german = try await translate("Hello", from: .en, to: LingvaLanguage("de"))
        XCTAssertEqual(german, "[de] Hello")
        XCTAssertEqual(engine.requests, [.init(text: "Hello", target: "de", source: "en")])
        let all = try await translate("Hello", from: .en)
        XCTAssertEqual(all, #"{"en":"Hello","ru":"[ru] Hello"}"#)
        XCTAssertEqual(engine.requests.count, 2, "The row of `from` needs no request")
    }

    func testDetectedChineseWithoutAScriptKeepsTheTranslation() async throws {
        engine.answer = { _ in LingvaResult(text: "简体", detected: "ZH") }
        let result = try await translate("簡體", to: LingvaLanguage("zh-Hans"))
        XCTAssertEqual(result, "简体")
    }

    func testAppleGetsASourceThatIsNotLimitedToTheRows() async throws {
        configure(["en"], engine: .apple)
        engine.answer = { _ in LingvaResult(text: "Hello", detected: "ru") }
        _ = try await translate("Привет, как у тебя сегодня дела? Мы давно не виделись.", to: .en, approved: .apple)
        XCTAssertEqual(engine.requests.map(\.source), ["ru"])
    }

    func testNothingIsSentWhenOffWithoutAKeyOrWithAnotherEngine() async throws {
        configure(["en", "ru"], enabled: false)
        let off = await failure { try await self.translate("hi") }
        XCTAssertTrue(off.contains("Lingva is off"), off)
        configure(["en", "ru"], engine: .google)
        let changed = await failure { try await self.translate("hi") }
        XCTAssertTrue(changed.contains("engine changed"), changed)
        let unknown = await failure { try await self.translate("hi", approved: nil) }
        XCTAssertTrue(unknown.contains("engine changed"), unknown)
        let noKey = await failure { try await self.translate("hi", approved: .google) }
        XCTAssertTrue(noKey.contains("needs an API key"), noKey)
        XCTAssertEqual(engine.requests, [])
    }

    func testWrongConfiguredCodeAndTooManyLanguages() async throws {
        configure(["en", "english"])
        let list = await failure { try await self.calls.run(.lingvaLanguages, approvedEngine: nil) }
        XCTAssertTrue(list.contains("wrong code"), list)
        let all = await failure { try await self.translate("hi") }
        XCTAssertTrue(all.contains("wrong code"), all)
        XCTAssertEqual(engine.requests, [])
        let single = try await translate("hi", to: .ru)
        XCTAssertEqual(single, "[ru] hi", "One explicit language does not need the list")

        configure(LingvaLanguage.all.prefix(LingvaMicroCalls.maxLanguages + 1).map(\.code))
        let many = await failure { try await self.translate("hi") }
        XCTAssertTrue(many.contains("more than"), many)
        XCTAssertEqual(engine.requests.count, 1)
    }

    /// `LingvaGuess.guess` needs a language: with no valid row, Apple and the mock guess with the target.
    func testOnlyWrongConfiguredCodesStillTranslateIntoAnExplicitLanguage() async throws {
        configure(["english", "russian"], engine: .mock)
        let real = LingvaMicroCalls(store: store)
        let text = try await real.run(.lingvaTranslate(text: "zzz", from: nil, to: .ru), approvedEngine: .mock)
        XCTAssertEqual(text, "zzz")

        configure(["english", "russian"], engine: .apple)
        // Too short to be sure of: either answer is fine, as long as the guess has a language to give.
        do { _ = try await translate("hm", to: .ru, approved: .apple) } catch { XCTAssertTrue(error is LingvaFailure, "\(error)") }
    }

    func testRequestsAreBounded() async throws {
        let codes = ["en", "ru", "pl", "de", "fr", "es", "it", "uk", "cs", "nl"]
        configure(codes)
        engine.answer = { request in
            try await Task.sleep(for: .milliseconds(20))
            return LingvaResult(text: request.target, detected: nil)
        }
        let json = try await translate("hi")
        XCTAssertEqual(json, "{" + codes.map { "\"\($0)\":\"\($0)\"" }.joined(separator: ",") + "}")
        XCTAssertEqual(engine.requests.count, codes.count)
        XCTAssertEqual(engine.mostRunning, LingvaMicroCalls.maxConcurrent)
    }

    /// The engine changes in Settings while the first requests are on their way: no more are sent.
    func testEngineChangeStopsTheRemainingRequests() async throws {
        let codes = ["en", "ru", "pl", "de", "fr", "es"]
        configure(codes)
        engine.answer = { [unowned self] request in
            configure(codes, engine: .google)
            return LingvaResult(text: request.target, detected: nil)
        }
        let message = await failure { try await self.translate("hi") }
        XCTAssertTrue(message.contains("engine changed"), message)
        XCTAssertLessThanOrEqual(engine.requests.count, LingvaMicroCalls.maxConcurrent)
    }

    func testOneFailureCancelsTheOthersAndHidesTheServersWords() async throws {
        configure(["en", "ru", "pl"])
        engine.answer = { request in
            if request.target == "ru" {
                // The others are waiting by then, so their cancellation is seen.
                try await Task.sleep(for: .milliseconds(50))
                throw LingvaFailure("DeepL: cannot read `hi there`", summary: "DeepL: HTTP 400")
            }
            try await Task.sleep(for: .seconds(30))
            return LingvaResult(text: "late", detected: nil)
        }
        let message = await failure { try await self.translate("hi there") }
        XCTAssertEqual(message, "DeepL: HTTP 400")
        XCTAssertEqual(engine.cancelled, 2)
        engine.answer = { _ in throw NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "secret-key hi there"]) }
        let other = await failure { try await self.translate("hi there", to: .ru) }
        XCTAssertEqual(other, "DeepL could not translate the text")
    }

    func testCancellationIsNotAnError() async throws {
        let started = expectation(description: "a request started")
        started.expectedFulfillmentCount = 2
        engine.answer = { _ in
            started.fulfill()
            try await Task.sleep(for: .seconds(30))
            return LingvaResult(text: "late", detected: nil)
        }
        let task = Task { try await self.translate("hi") }
        await fulfillment(of: [started], timeout: 10)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("not cancelled")
        } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        engine.answer = { _ in throw URLError(.cancelled) }
        do {
            _ = try await translate("hi", to: .ru)
            XCTFail("not cancelled")
        } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
    }

    // MARK: Approval in the launch flow

    private func makeFlow(engine current: @escaping () -> LingvaSettings.Engine) -> (MicroAppFlowController, URL) {
        let url = directory.appendingPathComponent("approvals.json")
        let flow = MicroAppFlowController(approvals: MicroAppApprovalStore(url: url),
                                          values: MicroAppValueStore(url: directory.appendingPathComponent("values.json")),
                                          pasteboard: NSPasteboard(name: .init("io.bobuk.ting.tests." + UUID().uuidString)),
                                          presentsWindow: false, frontmost: { nil })
        addTeardownBlock { @MainActor in flow.close() }
        let text = "format: ting.microapp/2\nid: tr\ndescription: d\ninput: none\nsteps:\n  - call: lingva:translate\n    params:\n      text: hi\noutput:\n  to: [panel]\n"
        flow.setCatalog(MicroAppCatalog.load([(name: "tr.yaml", text: text)]))
        flow.translationEngine = current
        return (flow, url)
    }

    func testEngineChangeDuringTheReviewShowsItAgain() throws {
        var current = LingvaSettings.Engine.deepl
        let (flow, url) = makeFlow { current }
        flow.start(id: "tr")
        guard case .approval = flow.session.state else { return XCTFail("no approval") }
        XCTAssertEqual(flow.session.approvalEngine, .deepl)
        current = .google
        flow.handle(.commandEnter)
        guard case .approval = flow.session.state else { return XCTFail("ran with an engine that was not reviewed") }
        XCTAssertEqual(flow.session.approvalEngine, .google)
        XCTAssertEqual(MicroAppApprovalStore(url: url).approvals, MicroAppApprovals())
    }

    func testRunCarriesTheApprovedEngine() async throws {
        let (flow, _) = makeFlow { .deepl }
        let called = expectation(description: "the call")
        var seen: LingvaSettings.Engine?
        flow.builtin = { _, engine in
            seen = engine
            called.fulfill()
            return "ok"
        }
        flow.execute = { runner, app, values, stdin, context, progress in
            // The person's login shell is not read in tests.
            var runner = runner
            runner.path = { "/usr/bin:/bin" }
            runner.environment = [:]
            return await runner.run(app, values: values, stdin: stdin, context: context, progress: progress)
        }
        flow.start(id: "tr")
        flow.handle(.commandEnter)
        await fulfillment(of: [called], timeout: 10)
        XCTAssertEqual(seen, .deepl)
    }
}
