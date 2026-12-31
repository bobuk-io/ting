import Foundation
import Testing
@testable import TingCore

private let script = "/*---\nformat: ting.app/1\nname: Script\ndescription: d\npermissions: []\n---*/\nasync function run(ting) {}\n"
private let malformed = "/*---\nformat: ting.app/1\n"

private func yaml(id: String? = nil, broken: Bool = false) -> String {
    "format: ting.microapp/2\n" + (id.map { "id: \($0)\n" } ?? "") + "name: Pipeline\ndescription: d\ninput: none\n"
        + (broken ? "" : "command: echo hi\n")
}

private let bindings = [Item(key: "s", label: "Bound", action: .micro("sample"))]

/// A script whose id a YAML file has is ignored: it cannot be started or found, only read about.
@Suite struct MicroAppScriptShadowingTests {
    private static let cases: [(String, String?, String)] = [
        ("sample.yaml", nil, script),
        ("sample.yaml", nil, malformed),
        ("another.yaml", "sample", script),
        ("another.yaml", "sample", malformed),
        // Sorts after the script.
        ("zeta.yaml", "sample", script),
    ]

    @Test(arguments: cases)
    func aWorkingYAMLFileIsTheOnlyOneToStart(_ yamlFile: String, _ id: String?, _ text: String) {
        let catalog = MicroAppCatalog.load([("sample.js", text), (yamlFile, yaml(id: id))])

        let candidates = catalog.launchaCandidates(bindings: bindings)
        #expect(candidates.map(\.file) == [yamlFile])
        #expect(candidates.map(\.start) == [.id("sample")])
        #expect(candidates.map(\.candidate.name) == ["Bound"])
        guard case .working(let app, let entry) = catalog.resolve("sample") else {
            Issue.record("the binding does not work")
            return
        }
        #expect(app.script == nil)
        #expect(entry.file == yamlFile)
        #expect(catalog.bindingChoices().map(\.id) == ["sample"])

        // Settings lists the entries; the log and the check print the issues.
        let ignored = catalog.entries.first { $0.file == "sample.js" }
        #expect(ignored?.shadowedBy == yamlFile)
        #expect(ignored?.issues.first?.message.contains("`\(yamlFile)` already uses it, so Ting ignores this script") == true)
        #expect(catalog.logText.hasPrefix("sample.js:1: duplicate id `sample`"))
        if text == malformed { #expect(catalog.logText.contains("no closing"), "Its own problems stay") }
    }

    @Test func aBrokenYAMLFileDoesNotHandItsBindingToAScript() {
        for (file, id) in [("sample.yaml", nil), ("another.yaml", "sample")] as [(String, String?)] {
            let catalog = MicroAppCatalog.load([("sample.js", script), (file, yaml(id: id, broken: true))])
            #expect(catalog.apps.isEmpty)
            #expect(catalog.launchaCandidates(bindings: []).map(\.start) == [.file(file)])
            guard case .broken(let entry) = catalog.resolve("sample") else {
                Issue.record("the binding does not find the YAML file")
                continue
            }
            #expect(entry.file == file)
        }
    }

    /// `sample.yaml` is the micro-app `other`, so the id `sample` is free.
    @Test func aYAMLFileWithAnotherIDLeavesTheScriptAlone() {
        let catalog = MicroAppCatalog.load([("sample.js", script), ("sample.yaml", yaml(id: "other"))])
        #expect(catalog.issues.isEmpty)
        #expect(catalog.launchaCandidates(bindings: []).map(\.start) == [.id("sample"), .id("other")])
    }

    @Test func twoYAMLFilesWithOneIDAreBothListedAsBefore() {
        let catalog = MicroAppCatalog.load([("a.yaml", yaml(id: "same")), ("b.yaml", yaml(id: "same"))])
        #expect(catalog.launchaCandidates(bindings: []).map(\.start) == [.id("same"), .file("b.yaml")])
        #expect(catalog.entries.allSatisfy { $0.shadowedBy == nil })
        #expect(catalog.issues.first?.message == "duplicate id `same`: `a.yaml` already uses it; rename one of the files")
    }

    @Test func theCheckCommandNamesTheIgnoredScript() {
        let files = ["dir/sample.js": script, "dir/sample.yaml": yaml()]
        let outcome = MicroAppCheckCommand.run(["--check"] + files.keys.sorted(), read: { Data(files[$0]!.utf8) })
        #expect(outcome.exitCode == MicroAppCheckCommand.exitProblems)
        #expect(outcome.output.first?.hasPrefix("dir/sample.js:1: duplicate id `sample`: `sample.yaml` already uses it") == true)
        #expect(outcome.output.last == "dir/sample.yaml: ok")
    }

    @Test func aDuplicateKeyNamesBothLinesOfTheFile() {
        let text = script.replacingOccurrences(of: "name: Script\n", with: "name: Script\nname: Again\n")
        guard case .failure(let failure) = MicroAppChecker.check(text, fileName: "sample.js") else {
            Issue.record("accepted")
            return
        }
        #expect(failure.issues == [MicroAppIssue(file: "sample.js", line: 4, message: "duplicate key `name` (first on line 3)")])
    }
}
