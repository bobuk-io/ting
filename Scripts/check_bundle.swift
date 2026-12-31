#!/usr/bin/env swift
import Foundation

// Read-only release validation. This never launches Ting and never reads the user's config.
func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fputs("Bundle check failed: \(message)\n", stderr); exit(1) }
}
// --jsmicro also validates the helper of JavaScript micro-apps: signatures, linkage and a real run.
let checksJavaScript = CommandLine.arguments.count == 3 && CommandLine.arguments[2] == "--jsmicro"
guard CommandLine.arguments.count == 2 || checksJavaScript else {
    fputs("Usage: swift Scripts/check_bundle.swift /path/to/Ting.app [--jsmicro]\n", stderr)
    exit(1)
}
let appURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
guard let app = Bundle(url: appURL), let resources = app.resourceURL, let info = app.infoDictionary else {
    fputs("Bundle check failed: app bundle is missing or unreadable\n", stderr)
    exit(1)
}
func string(_ key: String) -> String? { info[key] as? String }

require(app.bundleIdentifier == "io.bobuk.ting", "unexpected bundle identifier")
require(string("CFBundleExecutable") == "Ting", "unexpected executable name")
require(info["LSUIElement"] as? Bool == true, "Ting must be a menu-bar app (LSUIElement)")
require(string("LSMinimumSystemVersion") == "14.0", "unexpected minimum macOS version")

// The version must match version.env next to the scripts.
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
if let env = try? String(contentsOf: root.appendingPathComponent("version.env"), encoding: .utf8) {
    var values: [String: String] = [:]
    for line in env.split(separator: "\n") {
        let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
        if parts.count == 2 { values[parts[0]] = parts[1] }
    }
    require(string("CFBundleShortVersionString") == values["MARKETING_VERSION"], "marketing version differs from version.env")
    require(string("CFBundleVersion") == values["BUILD_NUMBER"], "build number differs from version.env")
}

// Each native helper must match the app architectures.
func architectures(_ binary: URL) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/lipo")
    process.arguments = ["-archs", binary.path]
    let pipe = Pipe()
    process.standardOutput = pipe
    do { try process.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { return "" }
    return String(decoding: data, as: UTF8.self).split(whereSeparator: \.isWhitespace).sorted().joined(separator: " ")
}
let appArchitectures = architectures(appURL.appendingPathComponent("Contents/MacOS/Ting"))
for name in ["ting-micro", "ting-widgets"] {
    let binary = appURL.appendingPathComponent("Contents/MacOS/\(name)")
    require(FileManager.default.isExecutableFile(atPath: binary.path), "\(name) executable is missing")
    require(!appArchitectures.isEmpty && architectures(binary) == appArchitectures, "\(name) architectures differ from Ting")
}

// Micro-apps read the Finder selection and the browser tab with Apple Events.
require(!(string("NSAppleEventsUsageDescription") ?? "").isEmpty, "NSAppleEventsUsageDescription is missing")
// My Schedule reads macOS Calendar through EventKit.
require(!(string("NSCalendarsFullAccessUsageDescription") ?? "").isEmpty,
        "NSCalendarsFullAccessUsageDescription is missing")
func entitlements(_ app: URL) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    process.arguments = ["-d", "--entitlements", "-", "--xml", app.path]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}
let signedEntitlements = entitlements(appURL)
require(signedEntitlements.contains("com.apple.security.automation.apple-events"), "the Apple Events entitlement is missing")
// Without it the hardened runtime refuses Calendar access silently and macOS never asks.
require(signedEntitlements.contains("com.apple.security.personal-information.calendars"),
        "the Calendars entitlement is missing")

// App icon.
require(string("CFBundleIconFile") == "Icon", "unexpected app icon reference")
guard let icon = try? Data(contentsOf: resources.appendingPathComponent("Icon.icns")) else {
    fputs("Bundle check failed: app icon is missing\n", stderr)
    exit(1)
}
require(icon.count > 8 && icon.prefix(4) == Data("icns".utf8), "invalid ICNS icon")

// Sparkle: feed, key and the embedded framework.
require(string("SUFeedURL") == "https://bobuk.io/apps/ting/appcast.xml", "unexpected Sparkle feed URL")
require(string("SUPublicEDKey") == "AJCnH5OGe+uet2nuKtN2kzn5nxrCHoGo85K6b3OabA4=", "unexpected Sparkle public key")
let sparkle = appURL.appendingPathComponent("Contents/Frameworks/Sparkle.framework")
require(Bundle(url: sparkle)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == "2.10.1",
        "Sparkle 2.10.1 framework is missing")

// License texts ship with every binary.
for notice in ["LICENSE", "THIRD_PARTY_NOTICES.md"] {
    require(FileManager.default.fileExists(atPath: resources.appendingPathComponent(notice).path), "\(notice) is missing")
}
// All guides referenced by the agent prompt must match this build.
for path in ["docs/micro-apps/FORMAT.md", "docs/CONFIGURING.md", "docs/widgets/WIDGETS.md"] {
    let name = (path as NSString).lastPathComponent
    guard let source = try? Data(contentsOf: root.appendingPathComponent(path)) else {
        fputs("Bundle check failed: \(path) is unreadable\n", stderr)
        exit(1)
    }
    require(FileManager.default.contents(atPath: resources.appendingPathComponent(name).path) == source,
            "\(name) is missing or differs from \(path)")
}
if checksJavaScript { checkJavaScriptHelper() }
print("BUNDLE_CHECK_PASSED: \(string("CFBundleShortVersionString") ?? "?") (\(string("CFBundleVersion") ?? "?"))")

// MARK: --jsmicro

/// Runs a tool to its end and gives both of its output streams together.
func output(_ tool: String, _ arguments: [String], allowFailure: Bool = false, in directory: URL? = nil,
            environment: [String: String]? = nil) -> (text: String, status: Int32) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    process.currentDirectoryURL = directory
    if let environment { process.environment = environment }
    let pipe = Pipe()
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = pipe
    do { try process.run() } catch { require(false, "\(tool) did not start: \(error)") }
    let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    require(allowFailure || process.terminationStatus == 0, "\(tool) \(arguments.joined(separator: " ")) failed: \(text)")
    return (text, process.terminationStatus)
}

func checkJavaScriptHelper() {
    let programs = appURL.appendingPathComponent("Contents/MacOS")
    let helper = programs.appendingPathComponent("ting-micro").path

    // Developer ID and the hardened runtime, in both architectures.
    let developerID = "=anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
        + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
    for path in [appURL.path, helper] {
        _ = output("/usr/bin/codesign", ["--verify", "--strict", "--deep", "--all-architectures", "-R", developerID, path])
        for arch in ["arm64", "x86_64"] {
            let signature = output("/usr/bin/codesign", ["-d", "--verbose=4", "--arch", arch, path]).text
            require(signature.contains("Authority=Developer ID Application: "), "no Developer ID signature (\(arch)): \(path)")
            require(signature.range(of: #"flags=0x[0-9a-f]+\([^)]*\bruntime\b"#, options: .regularExpression) != nil,
                    "no hardened runtime (\(arch)): \(path)")
        }
    }
    print("Signatures: Developer ID and hardened runtime of Ting.app and ting-micro")

    // The engine is in the helper only, and nothing is loaded from a build folder.
    for name in ["Ting", "ting-widgets", "ting-micro"] {
        let binary = programs.appendingPathComponent(name)
        require(architectures(binary) == "arm64 x86_64", "\(name) must have arm64 and x86_64")
        for arch in ["arm64", "x86_64"] {
            let symbols = Set(output("/usr/bin/nm", ["-j", "-arch", arch, binary.path]).text.split(separator: "\n"))
            require(symbols.contains("_main") || symbols.contains("__mh_execute_header"), "\(name) (\(arch)) shows no symbols")
            let engine = symbols.filter { $0.hasPrefix("_JS_") || $0.hasPrefix("_ting_js_") || $0.hasPrefix("_lre_") }
            if name == "ting-micro" {
                require(engine.contains("_JS_NewRuntime") && engine.contains("_ting_js_start"), "ting-micro (\(arch)) has no QuickJS")
            } else {
                require(engine.isEmpty, "\(name) (\(arch)) contains QuickJS: \(engine.sorted().prefix(5))")
            }
            let libraries = output("/usr/bin/otool", ["-L", "-arch", arch, binary.path]).text.split(separator: "\n")
                .filter { $0.hasPrefix("\t") }.map { $0.dropFirst().split(separator: " ")[0] }
            require(!libraries.isEmpty, "\(name) (\(arch)) lists no libraries")
            for library in libraries {
                require(["/usr/lib/", "/System/Library/", "@rpath/", "@executable_path/", "@loader_path/"].contains { library.hasPrefix($0) },
                        "\(name) (\(arch)) loads \(library)")
                require(!library.lowercased().contains("quickjs"), "\(name) (\(arch)) loads \(library)")
            }
            let commands = output("/usr/bin/otool", ["-l", "-arch", arch, binary.path]).text.components(separatedBy: "\n")
            for (index, line) in commands.enumerated() where line.contains("cmd LC_RPATH") {
                let path = commands[index + 2].trimmingCharacters(in: .whitespaces)
                require(path.hasPrefix("path "), "\(name) (\(arch)) has an unreadable rpath: \(path)")
                require(![root.path, "/.build", "/Users/", "/DerivedData/", "/var/", "/tmp/"].contains { path.contains($0) },
                        "\(name) (\(arch)) looks for libraries in a build folder: \(path)")
            }
        }
    }
    print("Linkage: QuickJS is in ting-micro only; no build folders; arm64 and x86_64")

    // The packaged helper by itself: an empty home and configuration, and a working folder outside the build.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ting-jsmicro-" + UUID().uuidString)
    do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) } catch { require(false, "\(error)") }
    // `require` exits, so a failure leaves this small folder to the system.
    defer { try? FileManager.default.removeItem(at: folder) }
    let environment = ["HOME": folder.path, "TING_CONFIG": folder.appendingPathComponent("config.json").path]
    let header = "/*---\nformat: ting.app/1\nname: Sample\ndescription: d\npermissions: [clipboard.read, clipboard.write, lingva:translate]\n---*/\n"
    let source = header + """
    async function run(ting) {
        const text = await ting.clipboard.read()
        const translated = await ting.lingva.translate({ text, to: "de" })
        const chosen = await ting.choose({ items: [text, translated].map(title => ({ title, value: title })) })
        await ting.clipboard.write(chosen)
    }

    """
    for (name, text, expected, status) in [("good.js", source, "good.js: ok\n", Int32(0)),
                                           ("bad.js", source + "let = = 1\n", "bad.js:13: SyntaxError", 1)] {
        do { try text.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8) } catch { require(false, "\(error)") }
        let check = output(helper, ["check", name], allowFailure: true, in: folder, environment: environment)
        require(check.status == status && check.text.hasPrefix(expected), "`ting-micro check \(name)`: exit \(check.status), \(check.text)")
    }
    print("Syntax check: accepts a good script and names the line of a bad one")
    runMockScript(helper, source: source, in: folder, environment: environment)
    print("Script: clipboard, Lingva and a question with mock answers")
    print("JSMICRO_CHECK_PASSED: \(appURL.path)")
}

/// Plays Ting for one run: each call must be the expected one and gets a mock answer.
func runMockScript(_ helper: String, source: String, in directory: URL, environment: [String: String]) {
    let process = Process(), input = Pipe(), output = Pipe()
    process.executableURL = URL(fileURLWithPath: helper)
    process.arguments = ["js-host"]
    process.currentDirectoryURL = directory
    process.environment = environment
    process.standardInput = input
    process.standardOutput = output
    do { try process.run() } catch { require(false, "ting-micro js-host did not start: \(error)") }
    // The end of the helper ends the reading below.
    DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
    func send(_ message: [String: Any]) {
        guard var line = try? JSONSerialization.data(withJSONObject: message.merging(["jsonrpc": "2.0"]) { $1 }) else { return }
        line.append(0x0A)
        try? input.fileHandleForWriting.write(contentsOf: line)
    }
    send(["method": "run", "params": ["version": 1, "file": "good.js", "source": source]])
    var expected: [(method: String, params: [String: Any], answer: Any)] = [
        ("clipboard.read", [:], "Hello"),
        ("call", ["name": "lingva:translate", "args": ["text": "Hello", "to": "de"]], "Hallo"),
        ("choose", ["items": [["title": "Hello"], ["title": "Hallo"]]], 1),
        ("clipboard.write", ["text": "Hallo"], NSNull()),
    ]
    var rest = Data(), finished = false
    while !finished {
        let data = output.fileHandleForReading.availableData
        require(!data.isEmpty, "the script ended early; still expected: \(expected.map(\.method))")
        rest += data
        while let end = rest.firstIndex(of: 0x0A) {
            let line = Data(rest[..<end])
            rest = Data(rest[(end + 1)...])
            let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] ?? [:]
            let shown = String(decoding: line, as: UTF8.self)
            guard let id = message["id"] as? Int else {
                require(message["method"] as? String == "finished" && expected.isEmpty, "unexpected message of the script: \(shown)")
                finished = true
                break
            }
            require(!expected.isEmpty, "unexpected call of the script: \(shown)")
            let next = expected.removeFirst()
            require(message["method"] as? String == next.method
                    && (message["params"] as? NSDictionary)?.isEqual(to: next.params) == true, "unexpected call of the script: \(shown)")
            send(["id": id, "result": next.answer])
        }
    }
    process.waitUntilExit()
    require(process.terminationReason == .exit && process.terminationStatus == 0, "ting-micro js-host did not end well")
}
