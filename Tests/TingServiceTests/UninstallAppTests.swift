import Foundation
@testable import Ting
import TingCore
@testable import TingRuntime
import XCTest

/// The Uninstall Application gallery micro-app run by the real runner and python3. Its fixed folders
/// are moved into a temporary folder, and `brew`, `osascript` and `launchctl` are stubs that write to
/// one event log, so no real app, Homebrew, Finder or background item is touched.
final class UninstallAppTests: XCTestCase {
    private static let gallery = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/micro-apps/gallery")
    private static let filesPrompt = "What should move to the Trash?"
    private static let arm = "/opt/homebrew", intel = "/usr/local"

    private static func publishedYAML() throws -> String {
        try String(contentsOf: gallery.appendingPathComponent("uninstall-app.yaml"), encoding: .utf8)
    }

    private final class Box<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Value
        init(_ value: Value) { stored = value }
        var value: Value { lock.lock(); defer { lock.unlock() }; return stored }
        func update(_ change: (inout Value) -> Void) { lock.lock(); change(&stored); lock.unlock() }
    }

    private struct Fixture: Sendable {
        let root: String
        let app: MicroApp
        let runner: MicroAppRunner
        var home: String { root + "/home" }
        var demo: String { root + "/Applications/Demo.app" }
        /// Files that the manual path would take along with Demo.
        var leftovers: [String] {
            [home + "/Library/Preferences/com.example.demo.plist", home + "/Library/LaunchAgents/com.example.demo.agent.plist"]
        }
        /// What the stubs were asked to do, in order; the words of a call are joined by `|`.
        var events: [String] {
            ((try? String(contentsOfFile: root + "/events", encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }

        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

        func makeApp(_ path: String, bundle: String) throws {
            try FileManager.default.createDirectory(atPath: path + "/Contents", withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": bundle, "CFBundleShortVersionString": "1.0"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: URL(fileURLWithPath: path + "/Contents/Info.plist"))
        }

        func link(_ prefix: String, _ token: String, to target: String, version: String = "1.0", name: String = "Demo.app") throws {
            let folder = root + prefix + "/Caskroom/\(token)/\(version)"
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(atPath: folder + "/" + name, withDestinationPath: target)
        }

        func script(_ path: String, _ text: String) throws {
            let url = URL(fileURLWithPath: root + path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try ("#!/bin/sh\n" + text).write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }

        /// A `brew` that logs its own path and arguments, and then does `action`.
        func brew(_ prefix: String, _ action: String) throws {
            try script(prefix + "/bin/brew", """
                line="brew|$0"
                for word in "$@"; do line="$line|$word"; done
                echo "$line" >> "$TEST_ROOT/events"
                \(action)
                """)
        }
    }

    private static let removes = #"echo "==> Purging files"; mv "$TEST_ROOT/Applications/Demo.app" "$TEST_ROOT/removed-by-brew""#

    private func fixture(brewTimeout: Int? = nil) async throws -> Fixture {
        guard await MicroAppRunner.hasCommandLineTools() else { throw XCTSkip("python3 needs the Command Line Tools") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ting-uninstall-\(UUID())").path
        addTeardownBlock { try FileManager.default.removeItem(atPath: root) }

        var yaml = try Self.publishedYAML()
        func redirect(_ old: String, _ new: String) {
            XCTAssertTrue(yaml.contains(old), "The micro-app no longer has \(old)")
            yaml = yaml.replacingOccurrences(of: old, with: new)
        }
        redirect("HOME + \"/", "HOME + \"<home>/")
        for folder in ["/Applications", "/System/Applications", "/Library", Self.arm, Self.intel] {
            redirect("\"" + folder, "\"" + root + folder)
        }
        redirect("<home>", "")
        redirect("\"/usr/bin/osascript\"", "\"\(root)/stubs/osascript\"")
        redirect("\"/bin/launchctl\"", "\"\(root)/stubs/launchctl\"")
        XCTAssertFalse(yaml.contains("/usr/bin/osascript") || yaml.contains("/bin/launchctl\""), "a real tool could run")
        if let brewTimeout { redirect("BREW_TIMEOUT = 200", "BREW_TIMEOUT = \(brewTimeout)") }

        var runner = MicroAppRunner()
        runner.environment = ["HOME": root + "/home", "TMPDIR": root + "/tmp", "TEST_ROOT": root,
                              "TING_CONFIG": root + "/config.json"]
        runner.path = { "/usr/bin:/bin" }
        runner.workingDirectory = root
        let fixture = Fixture(root: root, app: try MicroAppChecker.check(yaml, fileName: "uninstall-app.yaml").get(), runner: runner)

        for folder in ["/tmp", "/Trash", "/home/Library/Preferences", "/home/Library/LaunchAgents"] {
            try FileManager.default.createDirectory(atPath: root + folder, withIntermediateDirectories: true)
        }
        try fixture.makeApp(fixture.demo, bundle: "com.example.demo")
        for path in fixture.leftovers {
            try PropertyListSerialization.data(fromPropertyList: ["Label": "com.example.demo.agent"], format: .xml, options: 0)
                .write(to: URL(fileURLWithPath: path))
        }
        try fixture.script("/stubs/launchctl", #"echo "launchctl|$1" >> "$TEST_ROOT/events""#)
        try fixture.script("/stubs/osascript", #"""
            [ "$1" = -l ] && shift 2
            code=$2
            shift 2
            case "$code" in
                *runningApplications*) echo "quit|$1" >> "$TEST_ROOT/events"; echo gone; exit ;;
                *trashItemAtURL*) kind=trash; echo '{}' ;;
                *'tell application "Finder"'*) kind=finder ;;
                *) echo "unknown script" >> "$TEST_ROOT/events"; exit 1 ;;
            esac
            for path in "$@"; do
                echo "$kind|$path" >> "$TEST_ROOT/events"
                mv "$path" "$TEST_ROOT/Trash/"
            done
            """#)
        return fixture
    }

    /// Runs the micro-app, picks Demo, and gives the second question to `answer` as the panel model.
    private func run(_ fixture: Fixture, answer: @escaping @MainActor @Sendable (MicroAppInteractionModel) throws -> String?)
        async throws -> (result: MicroAppRunResult, question: MicroAppInteraction) {
        let questions = Box<[MicroAppInteraction]>([])
        var runner = fixture.runner
        runner.interact = { request in
            questions.update { $0.append(request) }
            if questions.value.count == 1 { return fixture.demo }
            XCTAssertEqual(fixture.events, [], "nothing may happen before the answer")
            guard let text = try await answer(MicroAppInteractionModel(request)) else { throw CancellationError() }
            return text
        }
        let result = await runner.run(fixture.app)
        XCTAssertEqual(questions.value.count, 2, "\(result)")
        return (result, try XCTUnwrap(questions.value.last))
    }

    /// Selects «Uninstall with Homebrew», the second option, and presses Return.
    @MainActor private static func confirm(_ model: MicroAppInteractionModel) -> String? {
        XCTAssertEqual(model.choices.map(\.title), ["Cancel", "Uninstall with Homebrew"])
        model.move(1)
        return model.answer()
    }

    private func assertNothingMovedByHand(_ fixture: Fixture, appStays: Bool = true, line: UInt = #line) throws {
        XCTAssertEqual(fixture.exists(fixture.demo), appStays, line: line)
        for path in fixture.leftovers { XCTAssertTrue(fixture.exists(path), path, line: line) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: fixture.root + "/Trash"), [], line: line)
        XCTAssertTrue(fixture.events.allSatisfy { $0.hasPrefix("brew|") }, "\(fixture.events)", line: line)
    }

    private func failure(_ result: MicroAppRunResult, line: UInt = #line) throws -> String {
        guard case .stepFailed(let failure) = result else {
            XCTFail("expected an error, got \(result)", line: line)
            throw CancellationError()
        }
        XCTAssertEqual(failure.output.stdout, "", line: line)
        return failure.output.stderr
    }

    // MARK: - The Homebrew path

    func testConfirmationRunsTheBrewOfTheMatchingPrefixOnce() async throws {
        for prefix in [Self.arm, Self.intel] {
            let fixture = try await fixture()
            for each in [Self.arm, Self.intel] { try fixture.brew(each, Self.removes) }
            try fixture.link(prefix, "demo-app@beta", to: fixture.demo)
            // Another cask of the other prefix has nothing to do with Demo.
            try fixture.link(prefix == Self.arm ? Self.intel : Self.arm, "other", to: "/nowhere/Demo.app")

            let (result, question) = try await run(fixture, answer: { Self.confirm($0) })
            XCTAssertEqual(question.prompt, "Demo was installed by Homebrew (cask demo-app@beta). Uninstall it with Homebrew?")
            guard case .choose(_, let choices, true, _, _) = question else { return XCTFail("\(question)") }
            for choice in choices {
                let detail = try XCTUnwrap(choice.detail)
                for fact in [fixture.demo, "`demo-app@beta`", "`\(fixture.root)\(prefix)`", "brew uninstall --cask demo-app@beta"] {
                    XCTAssertTrue(detail.contains(fact), "\(choice.title): \(fact)")
                }
            }
            guard case .success(let output) = result else { return XCTFail("\(result)") }
            XCTAssertTrue(output.stdout.hasPrefix("**Homebrew uninstalled Demo**"), output.stdout)
            XCTAssertTrue(output.stdout.contains("==> Purging files"), output.stdout)
            XCTAssertEqual(fixture.events, ["brew|\(fixture.root)\(prefix)/bin/brew|uninstall|--cask|demo-app@beta"])
            try assertNothingMovedByHand(fixture, appStays: false)
        }
    }

    func testOneCaskStaysUniqueWithOldVersionsARenamedLinkAndAnAlias() async throws {
        let fixture = try await fixture()
        try fixture.brew(Self.arm, Self.removes)
        try fixture.link(Self.arm, "demo", to: fixture.demo, version: "0.9")
        try fixture.link(Self.arm, "demo", to: fixture.demo, version: "1.0/Folder", name: "Original Name.app")
        try FileManager.default.createSymbolicLink(atPath: fixture.root + Self.arm + "/Caskroom/old-demo", withDestinationPath: "demo")
        let (result, _) = try await run(fixture, answer: { Self.confirm($0) })
        guard case .success = result else { return XCTFail("\(result)") }
        XCTAssertEqual(fixture.events, ["brew|\(fixture.root)\(Self.arm)/bin/brew|uninstall|--cask|demo"])
    }

    func testCancellationIsTheDefaultAndChangesNothing() async throws {
        let answers: [(String, @MainActor @Sendable (MicroAppInteractionModel) -> String?)] = [
            ("Return", { $0.answer() }),
            ("both marked", { $0.markAndMoveOn(); $0.markAndMoveOn(); return $0.answer() }),
            ("Esc", { _ in nil }),
        ]
        for (name, answer) in answers {
            let fixture = try await fixture()
            try fixture.brew(Self.arm, Self.removes)
            try fixture.link(Self.arm, "demo", to: fixture.demo)
            let (result, _) = try await run(fixture, answer: answer)
            switch result {
            case .success(let output):
                XCTAssertNotEqual(name, "Esc")
                XCTAssertEqual(output.stdout, "Cancelled. Nothing was changed.", name)
            case .cancelled: XCTAssertEqual(name, "Esc")
            default: XCTFail("\(name): \(result)")
            }
            XCTAssertEqual(fixture.events, [], name)
            try assertNothingMovedByHand(fixture)
        }
    }

    func testAMatchThatChangedBeforeConfirmationRunsNothing() async throws {
        let changes: [(String, @Sendable (Fixture) throws -> Void)] = [
            ("cask gone", { try FileManager.default.removeItem(atPath: $0.root + Self.arm + "/Caskroom/demo") }),
            ("another token", {
                try FileManager.default.moveItem(atPath: $0.root + Self.arm + "/Caskroom/demo", toPath: $0.root + Self.arm + "/Caskroom/demo2")
            }),
            ("second cask", { try $0.link(Self.intel, "demo", to: $0.demo) }),
        ]
        for (name, change) in changes {
            let fixture = try await fixture()
            for prefix in [Self.arm, Self.intel] { try fixture.brew(prefix, Self.removes) }
            try fixture.link(Self.arm, "demo", to: fixture.demo)
            let (result, _) = try await run(fixture) { model in
                try change(fixture)
                return Self.confirm(model)
            }
            XCTAssertTrue(try failure(result).contains("has changed, so nothing was removed"), name)
            XCTAssertEqual(fixture.events, [], name)
            try assertNothingMovedByHand(fixture)
        }
    }

    func testAMissingBrewEndsTheRun() async throws {
        for executable in [true, false] {
            let fixture = try await fixture()
            try fixture.link(Self.arm, "demo", to: fixture.demo)
            // The brew of the other prefix must not stand in.
            try fixture.brew(Self.intel, Self.removes)
            if !executable {
                try fixture.brew(Self.arm, Self.removes)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fixture.root + Self.arm + "/bin/brew")
            }
            let (result, _) = try await run(fixture, answer: { Self.confirm($0) })
            XCTAssertTrue(try failure(result).contains("Homebrew was not found at \(fixture.root)\(Self.arm)/bin/brew"))
            XCTAssertEqual(fixture.events, [])
            try assertNothingMovedByHand(fixture)
        }
    }

    func testAFailedBrewShowsItsErrorAndMovesNothing() async throws {
        for (action, expected) in [
            ("echo 'Error: sudo needs a password' >&2; exit 3", ["could not uninstall demo (exit 3)", "Error: sudo needs a password"]),
            ("echo 'Warning: demo is pinned'", ["the app is still there", "Warning: demo is pinned"]),
        ] {
            let fixture = try await fixture()
            try fixture.brew(Self.arm, action)
            try fixture.link(Self.arm, "demo", to: fixture.demo)
            let (result, _) = try await run(fixture, answer: { Self.confirm($0) })
            let message = try failure(result)
            for text in expected + ["Ting itself removed nothing", "in Terminal: brew uninstall --cask demo"] {
                XCTAssertTrue(message.contains(text), message)
            }
            XCTAssertEqual(fixture.events.count, 1, "one try only")
            try assertNothingMovedByHand(fixture)
        }
    }

    func testABrewThatHangsIsStoppedWithItsHelpers() async throws {
        let fixture = try await fixture(brewTimeout: 1)
        try fixture.brew(Self.arm, #"echo "Waiting for Demo"; sleep 60 & echo "$$ $!" > "$TEST_ROOT/pids"; wait"#)
        try fixture.link(Self.arm, "demo", to: fixture.demo)
        let started = Date()
        let (result, _) = try await run(fixture, answer: { Self.confirm($0) })
        let message = try failure(result)
        XCTAssertTrue(message.contains("did not finish in 1 seconds and was stopped"), message)
        XCTAssertTrue(message.contains("Waiting for Demo"), message)
        XCTAssertLessThan(Date().timeIntervalSince(started), 30)
        let pids = try String(contentsOfFile: fixture.root + "/pids", encoding: .utf8).split(whereSeparator: \.isWhitespace).compactMap { pid_t($0) }
        XCTAssertEqual(pids.count, 2)
        for pid in pids {
            for _ in 0..<50 where kill(pid, 0) == 0 { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertNotEqual(kill(pid, 0), 0, "process \(pid) still runs")
        }
        XCTAssertEqual(fixture.events.count, 1)
        try assertNothingMovedByHand(fixture)
    }

    // MARK: - The manual path

    func testWithoutOneExactCaskTheFilesAreOffered() async throws {
        let setups: [(String, @Sendable (Fixture) throws -> Void)] = [
            ("no Homebrew", { _ in }),
            ("another copy with the same name", {
                try $0.makeApp($0.home + "/Applications/Demo.app", bundle: "com.example.demo2")
                try $0.link(Self.arm, "demo", to: $0.home + "/Applications/Demo.app")
            }),
            ("a broken link", { try $0.link(Self.arm, "demo", to: $0.root + "/gone/Demo.app") }),
            ("a copy inside the Caskroom", { try $0.makeApp($0.root + Self.arm + "/Caskroom/demo/1.0/Demo.app", bundle: "com.example.demo") }),
            ("two casks", {
                try $0.link(Self.arm, "demo", to: $0.demo)
                try $0.link(Self.arm, "demo-beta", to: $0.demo)
            }),
            ("one token in both prefixes", {
                try $0.link(Self.arm, "demo", to: $0.demo)
                try $0.link(Self.intel, "demo", to: $0.demo)
            }),
            ("an option as a token", { try $0.link(Self.arm, "--force", to: $0.demo) }),
            ("shell signs in a token", { try $0.link(Self.arm, "demo;id", to: $0.demo) }),
            ("a line break in a token", { try $0.link(Self.arm, "demo\n", to: $0.demo) }),
            ("a safe and an unsafe token", {
                try $0.link(Self.arm, "demo", to: $0.demo)
                try $0.link(Self.arm, "-demo", to: $0.demo)
            }),
        ]
        for (name, setup) in setups {
            let fixture = try await fixture()
            for prefix in [Self.arm, Self.intel] where name != "no Homebrew" { try fixture.brew(prefix, Self.removes) }
            try setup(fixture)
            let (result, question) = try await run(fixture) { _ in nil }
            guard case .cancelled = result else { return XCTFail("\(name): \(result)") }
            guard case .choose(Self.filesPrompt, let choices, true, true, _) = question else { return XCTFail("\(name): \(question)") }
            XCTAssertEqual(choices.prefix(2).map(\.title), ["Everything", "Demo.app"], name)
            XCTAssertEqual(fixture.events, [], name)
        }
    }

    func testTheOrdinarySelectionStillMovesTheFilesInOrder() async throws {
        let fixture = try await fixture()
        try fixture.brew(Self.arm, Self.removes)
        // The old hint looked for this name after the removal.
        try fixture.link(Self.arm, "demo", to: fixture.root + "/gone/Demo.app")
        let (result, question) = try await run(fixture) { $0.answer() }
        XCTAssertEqual(question.prompt, Self.filesPrompt)
        guard case .success(let output) = result else { return XCTFail("\(result)") }
        let events = fixture.events
        XCTAssertEqual(events.prefix(3), ["quit|" + fixture.demo, "launchctl|bootout", "finder|" + fixture.demo])
        XCTAssertEqual(Set(events.dropFirst(3)), Set(fixture.leftovers.map { "trash|" + $0 }))
        for path in [fixture.demo] + fixture.leftovers { XCTAssertFalse(fixture.exists(path), path) }
        XCTAssertTrue(output.stdout.contains("**Moved to the Trash: 3**"), output.stdout)
        XCTAssertFalse(output.stdout.lowercased().contains("brew"), output.stdout)
    }

    func testAppleAppsTingAndLinkedAppsAreNotListed() async throws {
        let fixture = try await fixture()
        for (name, bundle) in [("Pages", "com.apple.iWork.Pages"), ("Ting", "io.bobuk.ting")] {
            let path = fixture.root + "/Applications/\(name).app"
            try fixture.makeApp(path, bundle: bundle)
            try fixture.link(Self.arm, name.lowercased(), to: path, name: name + ".app")
        }
        try FileManager.default.createSymbolicLink(atPath: fixture.root + "/Applications/Link.app", withDestinationPath: fixture.demo)
        let titles = Box<[String]>([])
        var runner = fixture.runner
        runner.interact = { request in
            if case .choose(_, let choices, _, _, _) = request { titles.update { $0 += choices.map(\.title) } }
            throw CancellationError()
        }
        guard case .cancelled = await runner.run(fixture.app) else { return XCTFail("the list should be cancelled") }
        XCTAssertEqual(titles.value, ["Demo"])
    }

    // MARK: - The published files

    func testThePublishedFileHasNoForceAndOneCaskSearch() throws {
        let yaml = try Self.publishedYAML()
        for word in ["--force", "--zap", "sudo"] { XCTAssertFalse(yaml.contains(word), word) }
        // The check before the start must be the same as the one before the question.
        let searches = yaml.components(separatedBy: "      def cask_of(app):\n").dropFirst()
            .map { $0.components(separatedBy: "else None\n")[0] }
        XCTAssertEqual(searches.count, 2)
        XCTAssertEqual(Set(searches).count, 1, "both copies of cask_of must stay equal")
    }

    func testCatalogAndGuideDescribeThePublishedFile() throws {
        let catalog = try MicroAppGallery.decode(Data(contentsOf: Self.gallery.appendingPathComponent("catalog.json")))
        let listing = try XCTUnwrap(catalog.listings.first { $0.id == "uninstall-app" })
        let yaml = try Self.publishedYAML()
        XCTAssertNoThrow(try listing.validate(Data(yaml.utf8)))
        XCTAssertEqual(listing.sha256, MicroAppApprovals.hash(Data(yaml.utf8)))
        XCTAssertEqual(listing.minimumTingVersion, "0.9.1", "`sort` is the newest key of the file")
        XCTAssertEqual(try MicroAppChecker.check(yaml, fileName: listing.fileName).get().description, listing.description)
        let guide = try String(contentsOf: Self.gallery.appendingPathComponent("README.md"), encoding: .utf8)
        for text in [listing.description, listing.dataAccess, listing.requirements, guide] { XCTAssertTrue(text.contains("Homebrew"), text) }
        XCTAssertTrue(guide.contains("brew uninstall --cask <token>"))
        XCTAssertFalse(guide.contains("--force"))
    }
}
