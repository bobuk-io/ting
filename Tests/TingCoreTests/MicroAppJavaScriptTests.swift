import Foundation
import Testing
@testable import TingCore

private func script(_ metadata: String = "", permissions: String = "[]", body: String = "async function run(ting) {}\n") -> String {
    "/*---\nformat: ting.app/1\nname: Sample\ndescription: A sample.\npermissions: \(permissions)\n\(metadata)---*/\n\(body)"
}

private func check(_ text: String, file: String = "sample.js") -> Result<MicroApp, MicroAppFailure> {
    MicroAppChecker.check(text, fileName: file)
}

private func issues(_ text: String, file: String = "sample.js") -> [MicroAppIssue] {
    if case .failure(let failure) = check(text, file: file) { return failure.issues }
    return []
}

@Suite struct MicroAppJavaScriptTests {
    // MARK: File

    @Test func readsTheMetadata() throws {
        let text = script("icon: globe\ntimeout: 5\n", permissions: "[clipboard.read, lingva:translate]")
        let app = try check(text, file: "translate-clipboard.js").get()
        #expect(app.id == "translate-clipboard")
        #expect(app.name == "Sample")
        #expect(app.icon == .symbol("globe"))
        #expect(app.timeLimit == 5)
        #expect(app.script?.permissions == [.clipboardRead, .lingvaTranslate])
        #expect(app.steps.isEmpty)
        #expect(app.source == text)
        #expect(app.approvalText == text, "The person reviews the whole file")
    }

    @Test func readsWindowsLineEnds() throws {
        #expect(try check(script().replacingOccurrences(of: "\n", with: "\r\n")).get().id == "sample")
    }

    private static let brokenFiles: [(String, Int, String)] = [
        ("// x\n" + script(), 1, "must start with"),
        ("/*---\nformat: ting.app/1\n", 1, "no closing"),
        (script("icon: */ evil()\n"), 6, "ends the metadata comment"),
        // One Character with the `*` in Swift, but not in JavaScript.
        (script("icon: \u{0600}*/ evil()\n"), 6, "ends the metadata comment"),
        (script("color: red\n"), 6, "unknown key `color`"),
        (script(permissions: "[clipboard]"), 5, "`clipboard` is not a permission"),
        (script(permissions: "[notify, notify]"), 5, "listed twice"),
        (script(permissions: "notify"), 5, "must be a list"),
        (script("timeout: 0\n"), 6, "`timeout`"),
        (script("timeout: 9999\n"), 6, "`timeout`"),
        (script("icon: \"two words\"\n"), 6, "`icon`"),
        (script("name: Again\n"), 6, ""),
        (script(body: "function main() {}\n"), 1, "async function run(ting)"),
        (script().replacingOccurrences(of: "ting.app/1", with: "ting.app/2"), 2, "`format` must be"),
        (script().replacingOccurrences(of: "permissions: []\n", with: ""), 1, "`permissions: []`"),
    ]

    @Test(arguments: brokenFiles)
    func refusesWithTheLineOfTheFile(_ text: String, _ line: Int, _ message: String) {
        let found = issues(text)
        #expect(found.contains { $0.line == line && (message.isEmpty || $0.message.contains(message)) }, "\(found)")
    }

    @Test func theFileNameIsTheID() {
        #expect(issues(script(), file: "Sample App.js").contains { $0.message.contains("kebab-case") })
        #expect(issues(script("id: other\n")).contains { $0.message.contains("unknown key `id`") })
    }

    // MARK: Catalog and gates

    private let yaml = "format: ting.microapp/2\ndescription: d\ninput: none\ncommand: echo hi\n"

    @Test func aYAMLFileKeepsItsIDBesideANewScript() {
        // "sample.js" sorts before "sample.yaml".
        let catalog = MicroAppCatalog.load([("sample.js", script()), ("sample.yaml", yaml)])
        #expect(catalog.apps.count == 1)
        #expect(catalog.apps.first?.script == nil)
        #expect(catalog.issues.map(\.file) == ["sample.js"])
        #expect(catalog.issues.first?.message.contains("`sample.yaml` already uses it") == true)
    }

    @Test func everyChangeAndEveryEngineAsksAgain() throws {
        func hash(_ text: String, _ engine: LingvaSettings.Engine?) throws -> String {
            let entry = try #require(MicroAppCatalog.load([("sample.js", text)]).entries.first)
            #expect(entry.issues.isEmpty)
            return entry.approvalHash(translationEngine: engine)
        }
        let plain = script()
        #expect(try check(plain).get().usesBuiltinCalls, "Launcha's widget approval leaves every script out")
        #expect(try hash(plain, .deepl) == hash(plain, .google))
        #expect(try hash(plain, .deepl) != hash(plain + " ", .deepl))
        #expect(try hash(plain, .deepl) != hash(script(permissions: "[notify]"), .deepl))
        let translating = script(permissions: "[lingva:translate]")
        #expect(try hash(translating, .deepl) != hash(translating, .google))
        #expect(try hash(translating, nil).isEmpty, "An unknown engine is never approved")
    }

    @Test func theCheckCommandTakesScripts() {
        let files = ["sample.js": script(), "bad.js": script("color: red\n"), "libs/tool.js": script()]
        func run(_ path: String, syntax: (String, String) -> MicroAppIssue? = { _, _ in nil }) -> MicroAppCheckCommand.Outcome {
            MicroAppCheckCommand.run(["--check", path], read: { Data(files[$0]!.utf8) }, syntax: syntax)
        }
        #expect(run("sample.js").output == ["sample.js: ok"])
        #expect(run("bad.js").output.first?.hasPrefix("bad.js:6: unknown key") == true)
        #expect(run("bad.js").exitCode == MicroAppCheckCommand.exitProblems)
        #expect(run("libs/tool.js").exitCode == MicroAppCheckCommand.exitProblems)
        let broken = run("sample.js") { _, file in MicroAppIssue(file: file, line: 9, message: "SyntaxError") }
        #expect(broken.output == ["sample.js:9: SyntaxError"])
    }

    // MARK: Requests

    private func request(_ method: String, _ json: String, _ permissions: [MicroAppPermission] = MicroAppPermission.allCases) throws -> MicroAppScriptRequest {
        try .parse(method: method, json: json, permissions: permissions, title: "Sample")
    }

    private func code(_ method: String, _ json: String, _ permissions: [MicroAppPermission] = MicroAppPermission.allCases) -> MicroAppScriptError.Code? {
        do { _ = try request(method, json, permissions); return nil } catch { return (error as? MicroAppScriptError)?.code }
    }

    @Test func everyProtectedCallNeedsItsPermission() {
        let calls: [(String, String, MicroAppPermission)] = [
            ("call", #"{"name":"lingva:translate","args":{"text":"hi"}}"#, .lingvaTranslate),
            ("call", #"{"name":"lingva:languages"}"#, .lingvaLanguages),
            ("clipboard.read", "{}", .clipboardRead),
            ("clipboard.write", #"{"text":"x"}"#, .clipboardWrite),
            ("notify", #"{"message":"x"}"#, .notify),
        ]
        #expect(Set(calls.map(\.2)) == Set(MicroAppPermission.allCases))
        for (method, json, permission) in calls {
            #expect(code(method, json, [permission]) == nil)
            #expect(code(method, json, MicroAppPermission.allCases.filter { $0 != permission }) == .permissionDenied)
        }
    }

    @Test func readsTheArguments() throws {
        #expect(try request("call", #"{"name":"lingva:translate","args":{"text":"hi","to":"de"}}"#)
            == .builtin(.lingvaTranslate(text: "hi", from: nil, to: LingvaLanguage("de"))))
        #expect(try request("ask", #"{"title":"Name"}"#)
            == .interact(.ask(prompt: "Name", defaultValue: "", placeholder: "", multiline: false, required: true)))
        #expect(try request("choose", #"{"items":[{"title":"A"},{"title":"A","subtitle":"s"}]}"#)
            == .interact(.choose(prompt: "", choices: [.init(id: 0, title: "A", value: "0"), .init(id: 1, title: "A", subtitle: "s", value: "1")])))
        #expect(try request("show", #"{"text":"x"}"#) == .show(text: "x", style: .markdown))
        #expect(try request("notify", #"{"message":"x"}"#) == .notify(title: "Sample", message: "x"))
    }

    private static let wrongArguments: [(String, String)] = [
        ("shell", "{}"), ("ask", "null"), ("ask", "[]"), ("ask", "{}"), ("ask", #"{"title":"x","multiline":1}"#),
        ("choose", #"{"items":[]}"#), ("choose", #"{"items":["a"]}"#), ("choose", #"{"items":[{"title":" "}]}"#),
        ("choose", #"{"items":[{"title":"a","icon":"globe"}]}"#),
        ("show", #"{"text":1}"#), ("show", #"{"text":"x","style":"html"}"#), ("clipboard.write", "{}"),
        ("call", #"{"name":"translate"}"#), ("call", #"{"name":"clipboard.read"}"#),
        ("call", #"{"name":"lingva:translate"}"#), ("call", #"{"name":"lingva:translate","args":{"text":"x","to":"German!"}}"#),
        ("call", #"{"name":"lingva:translate","args":{"text":"x","key":"y"}}"#),
        ("call", #"{"name":"lingva:translate","args":{"text":5}}"#),
    ]

    @Test(arguments: wrongArguments)
    func refusesWrongArguments(_ method: String, _ json: String) {
        #expect(code(method, json) == .invalidArgument)
    }

    // MARK: Approval

    /// The approval panel and the documents promise the same limits. The numbers of the engine itself are
    /// those of `JavaScriptHost` and `MicroAppJavaScriptHelper`, which the engine tests run into.
    @Test func theApprovalWarningAndTheDocumentsStateTheSameLimits() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var texts = ["MicroAppApprovalWarning.swift": MicroAppApprovalWarning.script.text]
        for path in ["SECURITY.md", "README.md", "docs/micro-apps/JAVASCRIPT.md"] {
            texts[path] = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        for (name, text) in texts {
            // The documents wrap their lines.
            let flat = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            for fact in ["separate helper process", "5 seconds of processor time", "64 MiB JavaScript heap", "1 MiB stack",
                         "independent time limit", "not a sandbox"] {
                #expect(flat.contains(fact), "\(name) does not say: \(fact)")
            }
        }
    }

    // MARK: Result

    @Test func onlyShowLeavesAPanel() throws {
        let app = try check(script()).get()
        #expect(MicroAppResultPlan.make(app: app, result: .script(.init())) == MicroAppResultPlan(show: .nothing))
        #expect(MicroAppResultPlan.make(app: app, result: .script(.init(text: "hi", style: .text)))
            == MicroAppResultPlan(show: .panel(.init(title: "Sample", text: "hi", style: .text, isError: false))))
        let failed = MicroAppResultPlan.make(app: app, result: .scriptFailed(.init(stdout: "log", stderr: "sample.js:9: Error: no")))
        #expect(failed == MicroAppResultPlan(show: .panel(.init(title: "Sample", text: "sample.js:9: Error: no\n\nlog", style: .console,
                                                                isError: true, notes: ["script failed"]))))
    }
}
