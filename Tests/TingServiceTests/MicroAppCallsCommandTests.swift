import Darwin
import Foundation
import TingCore
@testable import TingRuntime
import XCTest

/// `ting-micro calls` in temporary folders. `TING_CONFIG` is always set, so no test reads the real profile.
final class MicroAppCallsCommandTests: XCTestCase {
    private var root: URL!
    private var libs: URL!
    private var environment: [String: String] = [:]
    private let good = "format: ting.microlib/1\ndescription: Good.\nsteps:\n  - text: x\n"

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ting-calls-" + UUID().uuidString)
        libs = root.appendingPathComponent("config.json.micro/libs", isDirectory: true)
        try FileManager.default.createDirectory(at: libs, withIntermediateDirectories: true)
        environment = ["TING_CONFIG": root.appendingPathComponent("config.json").path]
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func write(_ name: String, _ text: String, in folder: URL? = nil) throws {
        try Data(text.utf8).write(to: (folder ?? libs).appendingPathComponent(name))
    }

    private func calls(_ args: String...) -> MicroAppCheckCommand.Outcome {
        MicroAppCallsCommand.run(args, environment: environment)
    }

    private func object(_ outcome: MicroAppCheckCommand.Outcome) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(outcome.output.joined(separator: "\n").utf8)) as? [String: Any])
    }

    func testListsTheActiveProfileOrTheGivenFolder() throws {
        try write("good.yaml", good)
        XCTAssertEqual(calls(), .init(output: ["Built-in:", "  lingva:languages", "  lingva:translate", "", "Libraries:", "  good"],
                                    errors: [], exitCode: 0))
        let other = root.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try write("elsewhere.yaml", good, in: other)
        XCTAssertEqual(calls("--libs", other.path).output.suffix(2), ["Libraries:", "  elsewhere"])
        XCTAssertEqual(calls("elsewhere", "--libs", other.path).exitCode, 0)
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: root.path).sorted(),
                       ["config.json.micro", "config.json.micro/libs", "config.json.micro/libs/good.yaml", "other", "other/elsewhere.yaml"])
    }

    func testAMissingFolderIsEmptyOnlyByDefault() throws {
        try FileManager.default.removeItem(at: libs)
        XCTAssertEqual(calls().exitCode, 0)
        XCTAssertEqual(calls().output.last, "Libraries:")
        let named = calls("--libs", libs.path)
        XCTAssertEqual(named.exitCode, 2)
        XCTAssertTrue(named.output.isEmpty)
        // A file where the folder should be is a problem, not an empty profile.
        try Data().write(to: URL(fileURLWithPath: libs.path, isDirectory: false))
        XCTAssertEqual(calls().exitCode, 2)
    }

    func testBuiltinCallsNeedNoProfile() throws {
        environment = ["TING_CONFIG": "/dev/null/none.json"]
        XCTAssertEqual(calls().exitCode, 2)
        for call in MicroAppBuiltinCall.allCases {
            let text = calls(call.rawValue)
            XCTAssertEqual(text.exitCode, 0)
            XCTAssertEqual(text.output.first, "\(call.rawValue) (built-in)")
            let json = try object(calls(call.rawValue, "--json"))
            XCTAssertEqual(json["kind"] as? String, "builtin")
            XCTAssertEqual(json["returns"] as? String, call.descriptor.returns)
            XCTAssertEqual((json["params"] as? [[String: Any]])?.compactMap { $0["name"] as? String }, call.descriptor.params.map(\.name))
        }
        // Apple's engine cannot detect a language, so the text must not promise that.
        for args in [["lingva:translate"], ["lingva:translate", "--json"]] {
            let shown = MicroAppCallsCommand.run(args, environment: environment).output.joined(separator: "\n")
            for part in ["When omitted, Ting tries to detect it; Apple's engine may ask for `from` when a short text is ambiguous.",
                         "With `to`, the translation as text. Without it, a JSON object keyed by language code"] {
                XCTAssertTrue(shown.contains(part), shown)
            }
        }
    }

    /// The library would leave a marker file and read the keychain. A real run does both; inspection does neither.
    func testInspectionRunsNothingAndReadsNoCredentials() async throws {
        let marker = root.appendingPathComponent("ran")
        let steps = "steps:\n  - command: 'touch \"$MARKER\"'\n    env:\n      MARKER: \(marker.path)\n"
            + "  - text: ${SYNTHETIC_TOKEN} ${keychain.ting-synthetic}\n"
        let head = "format: ting.microlib/1\ndescription: d\n"
        try write("probe.yaml", head + steps)
        try write("broken.yaml", head + steps + "  - call: absent\n")
        environment["SYNTHETIC_TOKEN"] = "synthetic-env-value"

        let reads = MicroAppStepsRunnerTests.Recorder()
        let refuse: @Sendable (String) throws -> String = { reads.add($0); throw MicroAppServiceError("read in a test") }
        try await MicroAppKeychain.$reader.withValue(refuse) {
            for args in [[], ["probe"], ["broken"], ["probe", "--libs", libs.path]] {
                for outcome in [args, args + ["--json"]].map({ MicroAppCallsCommand.run($0, environment: environment) }) {
                    let shown = (outcome.output + outcome.errors).joined(separator: "\n")
                    XCTAssertFalse(shown.isEmpty, "\(args)")
                    XCTAssertFalse(shown.contains("synthetic-env-value") || shown.contains("touch"), shown)
                }
            }
            XCTAssertEqual(reads.all, [])
            XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))

            let text = "format: ting.microapp/2\ndescription: d\ninput: none\nsteps:\n  - call: probe\n"
            let app = try MicroAppChecker.check(text, fileName: "app.yaml", libraries: MicroAppLibraries.read(folder: libs)).get()
            var runner = MicroAppRunner()
            runner.path = { "/usr/bin:/bin" }
            runner.environment = environment
            runner.workingDirectory = root.path
            _ = await runner.run(app)
            XCTAssertEqual(reads.all, ["ting-synthetic"])
            XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        }
    }

    func testABrokenLibraryIsReportedAndNotListed() throws {
        try write("good.yaml", good)
        try write("broken.yaml", "format: ting.microlib/1\ndescription: d\nsteps:\n  - call: absent\n")
        let list = calls()
        XCTAssertEqual(list.exitCode, 1)
        XCTAssertEqual(list.output.suffix(2), ["Libraries:", "  good"])
        XCTAssertTrue(list.errors.first?.hasPrefix("libs/broken.yaml:4: ") ?? false, "\(list.errors)")

        let json = calls("--json")
        XCTAssertEqual(json.exitCode, 1)
        let value = try object(json)
        XCTAssertEqual((value["libraries"] as? [[String: Any]])?.compactMap { $0["name"] as? String }, ["good"])
        XCTAssertEqual((value["builtin"] as? [Any])?.count, MicroAppBuiltinCall.allCases.count)
        XCTAssertEqual((value["problems"] as? [[String: Any]])?.first?["line"] as? Int, 4)

        XCTAssertEqual(calls("good").exitCode, 0)
        XCTAssertEqual(calls("good").errors, [])
        let named = calls("broken", "--json")
        XCTAssertEqual(named.exitCode, 1)
        XCTAssertTrue(named.output.isEmpty)
    }

    func testFilesThatCannotBeReadAreReportedWithoutBlocking() throws {
        XCTAssertEqual(mkfifo(libs.appendingPathComponent("pipe.yaml").path, 0o600), 0)
        try Data([0xFF, 0xFE]).write(to: libs.appendingPathComponent("bytes.yaml"))
        try write("large.yaml", String(repeating: "#", count: MicroAppChecker.maxFileSize + 1))
        try FileManager.default.createSymbolicLink(atPath: libs.appendingPathComponent("link.yaml").path, withDestinationPath: "absent")
        let list = calls()
        XCTAssertEqual(list.exitCode, 1)
        XCTAssertEqual(list.errors, [
            "libs/bytes.yaml:1: \(MicroAppChecker.notUTF8Message)",
            "libs/large.yaml:1: \(MicroAppChecker.tooLargeMessage)",
            "libs/link.yaml:1: the file does not exist; is it a broken link?",
            "libs/pipe.yaml:1: not a regular file",
        ])
        XCTAssertEqual(calls("pipe").exitCode, 1)
    }

    func testWrongCallsAndUnknownNames() throws {
        try write("good.yaml", good)
        for args in [["absent"], ["lingva:speak"], ["../good"], ["good.yaml"], ["Good"], [""], ["good", "good"], ["--wrong"],
                     ["--libs"], ["--libs", ""], ["--libs", libs.path, "--libs", libs.path]] {
            let outcome = MicroAppCallsCommand.run(args, environment: environment)
            XCTAssertEqual(outcome.exitCode, 2, "\(args)")
            XCTAssertTrue(outcome.output.isEmpty, "\(args)")
            XCTAssertEqual(outcome.errors.last, MicroAppCallsCommand.usage)
        }
    }

    func testLibsNeverTakesAnOptionAsItsFolder() throws {
        // A built-in call reads no folder, so it would otherwise succeed with the option lost.
        for args in [["lingva:languages", "--libs", "--json"], ["--libs", "--json"], ["--libs", "-name"]] {
            let outcome = MicroAppCallsCommand.run(args, environment: environment)
            XCTAssertEqual(outcome.exitCode, 2, "\(args)")
            XCTAssertTrue(outcome.output.isEmpty, "\(args)")
            XCTAssertTrue(outcome.errors.first?.contains("--libs needs a folder") ?? false, "\(outcome.errors)")
        }
        XCTAssertEqual(try MicroAppCallsCommand.parse(["--libs", "./-name", "--json"]), .init(json: true, libs: "./-name"))
    }

    func testTheLongestTimeoutComesFromTheConfig() throws {
        try write("slow.yaml", "format: ting.microlib/1\ndescription: d\ntimeout: 900\nsteps:\n  - text: x\n")
        XCTAssertEqual(calls("slow").exitCode, 1)
        try write("config.json", #"{"version": 1, "leader": "home", "microApps": {"maxTimeout": 1800}, "items": []}"#, in: root)
        XCTAssertEqual(calls("slow").exitCode, 0)
    }
}
