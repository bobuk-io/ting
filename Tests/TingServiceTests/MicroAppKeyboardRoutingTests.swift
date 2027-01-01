import AppKit
import XCTest
import TingCore
@testable import Ting

/// Where the keyboard sends its key presses: the keyboard focus, or the target's process when
/// macOS does not let Ting post to the focus (#160). Every system call is a fake.
@MainActor
final class MicroAppKeyboardRoutingTests: XCTestCase {
    private var pasteboard: NSPasteboard!
    private let target = MicroAppTarget(pid: 4242, bundleID: "com.example.Editor", name: "Editor")
    private let pasteKey = Hotkey(string: "cmd+v")!

    override func setUp() async throws {
        _ = NSApplication.shared
        pasteboard = NSPasteboard(name: NSPasteboard.Name("io.bobuk.ting.tests." + UUID().uuidString))
        pasteboard.clearContents()
        pasteboard.setString("old", forType: .string)
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
    }

    private func pids(mayPostToFocus: Bool) async throws -> [pid_t?] {
        var pids: [pid_t?] = []
        let keyboard = MicroAppKeyboard(pasteboard: pasteboard, gate: AppReplacementGate.shared, system: MicroAppKeyboardSystem(
            isTrusted: { true }, isSecureInput: { false },
            frontmostPID: { [target] in target.pid }, hasKeyWindow: { false },
            mayPostToFocus: { mayPostToFocus },
            post: { _, _, pid in pids.append(pid) }))
        try await keyboard.send(.keys([pasteKey]), to: target)
        try await keyboard.send(.paste("text", keepOnClipboard: false), to: target)
        try await keyboard.pressPaste(in: target)
        _ = await keyboard.copySelection(from: target)
        try await keyboard.pasteKeepingPanel("text", in: target)
        return pids
    }

    func testKeysGoToTheFocusWhenMacOSAllowsIt() async throws {
        let pids = try await pids(mayPostToFocus: true)
        XCTAssertEqual(pids, [nil, nil, nil, nil, target.pid], "the panel paste always goes to the target")
    }

    func testKeysGoToTheTargetWhenOnlyChosenAppsMayGetThem() async throws {
        let pids = try await pids(mayPostToFocus: false)
        XCTAssertEqual(pids, Array(repeating: target.pid, count: 5))
    }
}
