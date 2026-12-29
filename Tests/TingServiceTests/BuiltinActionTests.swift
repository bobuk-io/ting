import AppKit
import TingCore
import XCTest
@testable import Ting

/// Built-in actions from the config file to what opens: launcha lists what the config enables, and selecta and
/// launcha run each one the same way. A temporary `TING_CONFIG` and fake sources: no window is shown, no hotkey
/// is registered, no agent starts.
@MainActor
final class BuiltinActionTests: XCTestCase {
    private var dir: URL!
    private var savedConfig: String?
    private var file: URL { dir.appendingPathComponent("config.json") }

    override func setUp() async throws {
        _ = NSApplication.shared
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ting-builtin-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        savedConfig = ProcessInfo.processInfo.environment["TING_CONFIG"]
        setenv("TING_CONFIG", file.path, 1)
    }

    override func tearDown() async throws {
        if let savedConfig { setenv("TING_CONFIG", savedConfig, 1) } else { unsetenv("TING_CONFIG") }
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Fixtures

    private func write(clipbawd: Bool, lingva: Bool) throws {
        var config = Config()
        config.clipbawd.enabled = clipbawd
        config.lingva.enabled = lingva
        // The direct API chat connects only when a message is sent: Chatta starts no agent here.
        config.chatta.chatProvider = .openAICompatible
        try ConfigCodec.encode(config).write(to: file)
    }

    private func appModel(toasts: MicroAppRetentionTests.NoToasts? = nil) -> AppModel {
        let home = dir!
        let model = AppModel(presentsWindows: false, store: ConfigStore(url: file),
                             hotkeys: HotkeyService(register: { _, _ in .active }), scheduleService: QuietSchedule(),
                             openWindows: FakeOpenWindows([]), accessibilityCheck: { true }, toastPresenter: toasts ?? MicroAppRetentionTests.NoToasts(),
                             launchaServices: { policy in
                                 .init(index: LaunchaAppIndex(home: home, protectedFolders: policy, roots: []),
                                       spotlight: LaunchaSpotlight(home: home, protectedFolders: policy, debounce: .zero) { _ in [] })
                             })
        model.start()
        return model
    }

    private func closeAll(_ model: AppModel) {
        model.leader.close()
        model.launcha.close()
        model.clipbawdPanel.close()
        model.schedule.close()
        model.emojja.close()
        model.lingva.close()
        model.scratchpad.close()
        model.windowSwitch.close()
        model.gallery.close()
        model.poppa.stop()
    }

    /// What is open now. Without windows Chatta's controller has no open state, so it is not in the list.
    private func open(in model: AppModel) -> [BuiltinAction] {
        let states: [(BuiltinAction, Bool)] = [
            (.clipbawd, model.clipbawdPanel.isOpen), (.schedule, model.schedule.isOpen),
            (.chattaWithoutHistory, model.chattaWithoutHistory != nil), (.emojja, model.emojja.isOpen),
            (.lingva, model.lingva.isOpen), (.scratchpad, model.scratchpad.isOpen), (.poppa, model.poppa.isFiring),
            (.windows, model.windowSwitch.isOpen), (.launcha, model.launcha.isOpen), (.gallery, model.gallery.isOpen),
        ]
        return states.filter(\.1).map(\.0)
    }

    /// Selecta opens its action on the next turn of the main queue.
    private func nextTurn() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    private func finds(_ action: BuiltinAction, for query: String, in model: AppModel) -> Bool {
        model.launchaModel.query = query
        return model.launchaModel.rows.contains { $0.kind == .builtin(action) }
    }

    // MARK: The list

    /// launcha stays open while the file changes under it.
    func testReloadChangesWhatLaunchaFinds() throws {
        let clipboard = ["clipboard history", "clipboard", "pasteboard", "Clipbawd"], translate = ["translate", "Lingva"]
        try write(clipbawd: true, lingva: false)
        let model = appModel()
        defer { closeAll(model) }
        model.openLauncha()
        for query in clipboard {
            XCTAssertTrue(finds(.clipbawd, for: query, in: model), query)
            XCTAssertEqual(model.launchaModel.rows.first?.id, "ting:clipbawd", query)
        }
        for query in translate { XCTAssertFalse(finds(.lingva, for: query, in: model), query) }

        try write(clipbawd: false, lingva: true)
        model.reload()
        XCTAssertTrue(model.launcha.isOpen)
        XCTAssertEqual(model.launchaModel.rows.first?.id, "ting:lingva", "the open list follows the config")
        for query in clipboard { XCTAssertFalse(finds(.clipbawd, for: query, in: model), query) }
        for query in translate {
            XCTAssertTrue(finds(.lingva, for: query, in: model), query)
            XCTAssertEqual(model.launchaModel.rows.first?.id, "ting:lingva", query)
        }
    }

    // MARK: Dispatch

    func testSelectaAndLaunchaOpenTheSame() async throws {
        try write(clipbawd: true, lingva: true)
        for action in BuiltinAction.allCases {
            // Chatta itself is not seen here (see `open`), only that nothing else opens.
            let expected = action == .chatta ? [] : [action]
            if BuiltinAction.bindingChoices.contains(action) {
                let model = appModel()
                model.leader.onRun?(.open("x", "", action))
                XCTAssertEqual(open(in: model), [], "\(action): only after selecta handed the keyboard back")
                await nextTurn()
                XCTAssertEqual(open(in: model), expected, "selecta: \(action)")
                closeAll(model)
            }
            if action != .launcha {
                let model = appModel()
                model.openLauncha()
                XCTAssertTrue(finds(action, for: action.title, in: model), action.title)
                model.launchaModel.select("ting:" + action.rawValue)
                let outcome = await model.launchaModel.activateSelection()
                XCTAssertNil(outcome, "a built-in action is no counted launch")
                XCTAssertEqual(open(in: model), expected, "launcha: \(action)")
                closeAll(model)
            }
        }
    }

    func testABindingToADisabledActionSaysHowToTurnItOn() async throws {
        try write(clipbawd: false, lingva: false)
        let toasts = MicroAppRetentionTests.NoToasts()
        let model = appModel(toasts: toasts)
        defer { closeAll(model) }
        model.leader.onRun?(.open("l", "", .lingva))
        model.leader.onRun?(.open("c", "", .clipbawd))
        await nextTurn()
        XCTAssertEqual(open(in: model), [])
        XCTAssertEqual(toasts.messages, ["Lingva is off. Turn it on in Settings › Lingva.",
                                         "Clipbawd is off. Turn it on in Settings › Clipbawd."])
    }
}
