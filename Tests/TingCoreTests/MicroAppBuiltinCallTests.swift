import Foundation
import Testing
@testable import TingCore

private func check(_ steps: String, libraries: [MicroAppLibrarySource] = []) -> Result<MicroApp, MicroAppFailure> {
    MicroAppChecker.check("format: ting.microapp/2\ndescription: d\ninput: clipboard\nsteps:\n" + steps, fileName: "app.yaml",
                          libraries: MicroAppLibraries(libraries))
}

private func issues(_ steps: String) -> [MicroAppIssue] {
    if case .failure(let failure) = check(steps) { return failure.issues }
    return []
}

@Suite struct MicroAppJSONShapeTests {
    private func apply(_ options: String, _ json: String, path: String = ".", limit: Int = 10_000) throws -> String {
        let app = try check("  - json: \(path)\n" + options).get()
        guard case .json(let path, let shape?) = app.steps[0].action else { throw CocoaError(.featureUnsupported) }
        return try shape.apply(to: Data(json.utf8), at: path, limit: limit)
    }

    @Test func plainStepsHaveNoShape() throws {
        for options in ["", "    entries: false\n"] {
            #expect(try check("  - json: a.0\n" + options).get().steps[0].action == .json(MicroAppJSONPath(segments: ["a", "0"]), shape: nil))
        }
    }

    @Test func mapTakesOneValueOrAnObjectAndKeepsTypes() throws {
        let list = #"{"items":[{"n":"a/b","v":1,"ok":true},{"n":"\"q\"","v":2.5,"ok":null}]}"#
        #expect(try apply("    map: n\n", list, path: "items") == #"["a/b","\"q\""]"#)
        #expect(try apply("    map:\n      z: v\n      a: ok\n      all: .\n", list, path: "items")
                == #"[{"z":1,"a":true,"all":{"n":"a/b","ok":true,"v":1}},{"z":2.5,"a":null,"all":{"n":"\"q\"","ok":null,"v":2.5}}]"#)
        #expect(try apply("    map: n\n", "[]") == "[]")
    }

    @Test func entriesAreSortedAndRunBeforeMap() throws {
        let object = #"{"ru":"Привет","en":"Hello"}"#
        #expect(try apply("    entries: true\n", object) == #"[{"key":"en","value":"Hello"},{"key":"ru","value":"Привет"}]"#)
        let mapped = try apply("    entries: true\n    map:\n      title: value\n      value: key\n", object)
        let choices = try MicroAppInteraction.choices(from: mapped)
        #expect(choices.map(\.title) == ["Hello", "Привет"])
        #expect(choices.map(\.value) == ["en", "ru"])
    }

    @Test func wrongShapesNameTheProblem() {
        for (options, json, fragment) in [
            ("    map: a\n", "{}", "needs a JSON list"),
            ("    entries: true\n", "[]", "needs a JSON object"),
            ("    map: a\n", #"[{"a":1},{"b":2}]"#, "item 1 has no `a`"),
        ] {
            #expect { try apply(options, json) } throws: { "\($0)".contains(fragment) }
        }
        #expect(throws: MicroAppJSONPath.PickError.self) { try apply("    map: a\n", "nope") }
    }

    /// 2000 items with 20 copies of the whole item each: refused at the limit, not after building it.
    @Test func repeatedValuesStopAtTheLimit() {
        let item = "\"" + String(repeating: "x", count: 500) + "\""
        let json = "[" + Array(repeating: item, count: 2000).joined(separator: ",") + "]"
        let map = "    map:\n" + (0..<20).map { "      k\($0): .\n" }.joined()
        #expect { try apply(map, json, limit: 1_048_576) } throws: { "\($0)".contains("larger than") }
    }

    @Test(arguments: [
        ("  - json: .\n    map:\n", 6, "must be a path"),
        ("  - json: .\n    map: [a]\n", 6, "must be a path"),
        ("  - json: .\n    map:\n      a: b..c\n", 7, "joined by `.`"),
        ("  - json: .\n    entries: maybe\n", 6, "must be `true` or `false`"),
        ("  - text: x\n    map: a\n", 6, "unknown key `map`"),
    ] as [(String, Int, String)])
    func badOptions(_ steps: String, _ line: Int, _ fragment: String) {
        let found = issues(steps)
        #expect(found.contains { $0.line == line && $0.message.contains(fragment) }, "\(found)")
    }
}

@Suite struct MicroAppBuiltinCallTests {
    @Test func callsAreCheckedWithoutALibrary() throws {
        let app = try check("  - call: lingva:languages\n  - call: lingva:translate\n    params:\n      from: EN\n      to: zh-Hant\n").get()
        #expect(app.steps.map(\.builtinCall) == [.lingvaLanguages, .lingvaTranslate])
        #expect(app.steps.map(\.kind) == [.call, .call])
        #expect(app.libraries.isEmpty)
    }

    @Test(arguments: [
        ("  - call: lingva:speak\n", 5, "no built-in call `lingva:speak`; it has: lingva:languages, lingva:translate"),
        ("  - call: lingva:languages\n    params:\n      to: en\n", 7, "it takes no params"),
        ("  - call: lingva:translate\n    params:\n      target: en\n", 7, "its params: text, from, to"),
        ("  - call: lingva:translate\n    params:\n      to: en-garbage\n", 7, "not a language code"),
        ("  - call: lingva:translate\n    params:\n      to: English\n", 7, "not a language code"),
        ("  - call: lingva:translate\n    params:\n      from: \"\"\n", 7, "not a language code"),
        ("  - call: lingva:translate\n    params:\n      to: ${steps.nope}\n", 7, "is not an earlier step"),
    ] as [(String, Int, String)])
    func problems(_ steps: String, _ line: Int, _ fragment: String) {
        let found = issues(steps)
        #expect(found.contains { $0.line == line && $0.message.contains(fragment) }, "\(found)")
    }

    @Test func languageCodesAreExact() {
        for (text, code) in [("en", "en"), (" UK ", "uk"), ("zh-hant", "zh-Hant"), ("zh-Hans", "zh-Hans"), ("fil", "fil")] {
            #expect(LingvaLanguage(validating: text)?.code == code, "\(text)")
        }
        for text in ["", " ", "zh", "en-US", "en-garbage", "en garbage", "english", "xx", "en\nru"] {
            #expect(LingvaLanguage(validating: text) == nil, "\(text)")
        }
    }

    @Test func requestTellsLeftOutFromEmpty() throws {
        let call = MicroAppBuiltinCall.lingvaTranslate
        #expect(try call.request(arguments: [:], input: "hi") == .lingvaTranslate(text: "hi", from: nil, to: nil))
        #expect(try call.request(arguments: ["text": "yo", "from": "en", "to": "ru"], input: "hi") == .lingvaTranslate(text: "yo", from: .en, to: .ru))
        for arguments in [["to": ""], ["from": " "], ["text": "\n"]] {
            #expect(throws: MicroAppBuiltinCall.InvalidArgument.self) { try call.request(arguments: arguments, input: "hi") }
        }
    }

    // MARK: Approval

    private func entry(_ steps: String, libraries: [MicroAppLibrarySource] = []) throws -> MicroAppEntry {
        try MicroAppEntry(file: "app.yaml", app: check(steps, libraries: libraries).get(), issues: [], contentHash: "abc")
    }

    @Test func approvalIsBoundToTheEngineOnlyWhenTextIsTranslated() throws {
        for steps in ["  - text: x\n", "  - call: lingva:languages\n"] {
            let plain = try entry(steps)
            #expect(plain.approvalHash(translationEngine: .deepl) == "abc")
            #expect(plain.approvalHash(translationEngine: nil) == "abc")
        }
        let library = MicroAppLibrarySource(name: "tr", file: "libs/tr.yaml",
                                            text: "format: ting.microlib/1\ndescription: d\nsteps:\n  - call: lingva:translate\n")
        for translating in [try entry("  - call: lingva:translate\n"), try entry("  - call: tr\n", libraries: [library])] {
            #expect(translating.app?.translates == true)
            let hashes = LingvaSettings.Engine.allCases.map { translating.approvalHash(translationEngine: $0) }
            #expect(Set(hashes + ["abc"]).count == hashes.count + 1)
            #expect(translating.approvalHash(translationEngine: nil).isEmpty, "An unknown engine is never approved")
        }
    }

    @Test func anotherEngineAsksAgain() throws {
        let text = "format: ting.microapp/2\nid: tr\ndescription: d\ninput: clipboard\nsteps:\n  - call: lingva:translate\n"
        let catalog = MicroAppCatalog.load([(name: "tr.yaml", text: text)])
        var approvals = MicroAppApprovals()
        guard case .approve(let app, let hash) = MicroAppStartStep.first(id: "tr", catalog: catalog, approvals: approvals, folder: "f",
                                                                        translationEngine: .deepl) else {
            Issue.record("not asked"); return
        }
        approvals.approve(id: "tr", hash: hash)
        #expect(MicroAppStartStep.first(id: "tr", catalog: catalog, approvals: approvals, folder: "f", translationEngine: .deepl) == .run(app))
        let others: [LingvaSettings.Engine?] = [.google, .apple, nil]
        for engine in others {
            guard case .approve = MicroAppStartStep.first(id: "tr", catalog: catalog, approvals: approvals, folder: "f",
                                                          translationEngine: engine) else {
                Issue.record("ran with \(String(describing: engine))"); return
            }
        }
    }

    @Test func failureSummariesLeaveOutTheServersWords() {
        let deepl = LingvaDeepL.failure(status: 400, body: Data(#"{"message":"bad text: my secret"}"#.utf8))
        #expect(deepl.description.contains("my secret"))
        #expect(deepl.summary == "DeepL: HTTP 400")
        let google = LingvaGoogle.failure(status: 400, body: Data(#"{"error":{"message":"bad text: my secret"}}"#.utf8))
        #expect(google.summary == "Google: HTTP 400")
        #expect(LingvaDeepL.failure(status: 456, body: Data()).summary == "DeepL: quota used up (456)")
    }
}
