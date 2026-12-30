import Foundation
import Testing
@testable import TingCore

private func source(_ name: String, _ body: String) -> MicroAppLibrarySource {
    MicroAppLibrarySource(name: name, file: MicroAppLibraries.file(for: name), text: "format: ting.microlib/1\n" + body)
}

@Suite struct MicroAppCallsTests {
    @Test func descriptorsAndTheCheckerAgree() {
        for call in MicroAppBuiltinCall.allCases {
            for param in call.descriptor.params {
                func check(_ value: String) -> Bool {
                    let text = "format: ting.microapp/2\ndescription: d\ninput: none\nsteps:\n  - call: \(call.rawValue)\n    params:\n      \(param.name): \(value)\n"
                    if case .success = MicroAppChecker.check(text, fileName: "app.yaml") { return true }
                    return false
                }
                #expect(check("en"), "\(call.rawValue) \(param.name)")
                #expect(check("not a code") == (param.kind != .language), "\(call.rawValue) \(param.name)")
            }
        }
    }

    @Test func listHoldsOnlyGroupedNames() {
        let step = "description: d\nsteps:\n  - text: x\n"
        let calls = MicroAppCalls(libraries: .init([source("zeta", step), source("alpha", step), source("broken", "description: d\n")]))
        #expect(calls.textLines == ["Built-in:", "  lingva:languages", "  lingva:translate", "", "Libraries:", "  alpha", "  zeta"])
        #expect(!calls.problems.isEmpty)
        #expect(calls.problems.allSatisfy { $0.file == "libs/broken.yaml" })
        #expect(MicroAppCalls(libraries: .init()).textLines.last == "Libraries:")
    }

    @Test func accessCoversNestedLibrariesWithoutTheirContent() throws {
        let inner = source("inner", """
        description: Inner.
        tools: [jq]
        context: [app]
        steps:
          - command: 'echo RAWCODE'
            env:
              APP: ${context.app.name}
              OLD: ${clipboard[-2]}
          - url: https://example.com/PRIVATEPATH
            headers:
              Authorization: Bearer ${keychain.service-one}
              X-Token: ${MY_TOKEN}
          - ai: PROMPTTEXT ${input}
            provider: openai
            model: m
          - call: lingva:translate

        """)
        let outer = source("outer", """
        description: Outer.
        params:
          - name: mode
            type: choice
            required: false
            default: a
            choices: [a, b]
            prompt: Which mode?
        steps:
          - text: ${params.mode}
          - call: inner

        """)
        let calls = MicroAppCalls(libraries: .init([inner, outer]))
        #expect(calls.problems.isEmpty, "\(calls.problems)")
        let call = try #require(calls.libraries.last)
        #expect(call.name == "outer")
        #expect(call.params == [.init(name: "mode", type: "choice", required: false, defaultValue: "a", choices: ["a", "b"], summary: "Which mode?")])
        #expect(call.access.steps == ["command", "url", "ai", "text"])
        #expect(call.access.builtinCalls == ["lingva:translate"])
        #expect(call.access.tools == ["jq"])
        #expect(call.access.context == ["app"])
        // OPENAI_API_KEY is not written in the file: an `ai` step without `key` reads it.
        #expect(call.access.environment == ["MY_TOKEN", "OPENAI_API_KEY"])
        #expect(call.access.keychain == ["service-one"])
        #expect(call.access.clipboardHistory)
        #expect(call.access.notes.contains { $0.contains("full rights") })
        #expect(call.access.notes.contains { $0.contains("Settings › Lingva") })

        let shown = call.textLines.joined(separator: "\n") + String(decoding: try JSONEncoder().encode(calls), as: UTF8.self)
        for content in ["RAWCODE", "PRIVATEPATH", "PROMPTTEXT", "Bearer"] { #expect(!shown.contains(content), "\(content)") }
    }

    @Test func textCannotDriveTheTerminal() throws {
        let library = source("odd", "description: \"a\\u001b[2Jb\"\nsteps:\n  - text: x\n")
        let call = try #require(MicroAppCalls(libraries: .init([library])).libraries.first)
        #expect(call.description.contains("\u{1B}"))
        #expect(call.textLines[1] == "a [2Jb")
    }
}
