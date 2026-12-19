import AppKit
import XCTest
import TingCore
@testable import Ting

@MainActor
final class PoppaServiceTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ting-poppa-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    /// A temporary config and fake hotkeys: never the person's config, real hotkeys or confetti on screen.
    private func appModel() -> (AppModel, HotkeyService) {
        let hotkeys = HotkeyService(register: { _, _ in .active })
        let model = AppModel(presentsWindows: false, store: ConfigStore(url: dir.appendingPathComponent("config.json")),
                             hotkeys: hotkeys)
        return (model, hotkeys)
    }

    func testHotkeyFiresAndLeavesPanelsOpen() throws {
        let (model, hotkeys) = appModel()
        let key = try XCTUnwrap(Hotkey(string: "ctrl+option+f15"))
        model.setPoppaHotkey(key)
        XCTAssertEqual(hotkeys.status(.poppa), .active)
        model.openEmojja()
        model.hotkeyPressed(.poppa, at: 1)
        XCTAssertTrue(model.poppa.isFiring)
        XCTAssertTrue(model.emojja.isOpen)
        model.emojja.close()

        let controller = StatusItemController(model: model, makesStatusItem: false, openSettings: {}, openWelcome: {})
        let menu = NSMenu()
        controller.menuNeedsUpdate(menu)
        XCTAssertTrue(menu.items.contains { $0.title == "Fire Poppa (\(key.display))" })
    }

    func testEmojiPicturesAreTwiceThePieceSize() throws {
        for (scale, side) in [(1.0, 44), (3.0, 132), (1.0, 44)] {
            let image = try XCTUnwrap(PoppaPieces.image("🎄", size: scale))
            XCTAssertEqual(image.width, side)
            XCTAssertEqual(image.height, side)
        }
    }

    func testPausedTingFiresNothing() {
        let (model, _) = appModel()
        model.isPaused = true
        model.firePoppa()
        XCTAssertFalse(model.poppa.isFiring)
    }

    func testHotkeyConflictsWithEmojja() throws {
        let (model, hotkeys) = appModel()
        let key = try XCTUnwrap(Hotkey(string: "ctrl+option+f14"))
        model.setEmojjaHotkey(key)
        model.setPoppaHotkey(key)
        XCTAssertEqual(model.poppaHotkeyProblem, "\(key.display) already opens emojja.")
        XCTAssertNotEqual(hotkeys.status(.poppa), .active)
        XCTAssertTrue(model.needsAttention)
    }

    func testLaunchaFindsItAsConfetti() async {
        final class DummyOpener: LaunchaOpening {
            func openApp(at url: URL, name: String) async -> LaunchOutcome { .opened }
            func openFile(_ url: URL, name: String) async -> LaunchOutcome { .opened }
            func reveal(_ url: URL) -> LaunchOutcome { .revealed }
        }
        let model = LaunchaModel(
            opener: DummyOpener(),
            historyStore: LaunchaHistoryStore(url: dir.appendingPathComponent("history.json")),
            consent: LaunchaConsentStore(url: dir.appendingPathComponent("consent.json")),
            usageStore: LaunchaHistoryStore(url: dir.appendingPathComponent("usage.json")),
            lowkeySites: { [] },
            runningAppIDs: { LaunchaRunningApps() },
            makeServices: { _ in
                LaunchaModel.Services(index: LaunchaAppIndex(roots: []), spotlight: LaunchaSpotlight())
            }
        )
        var fired = false
        model.emojjaEnabled = true
        model.poppaEnabled = true
        model.onFirePoppa = { fired = true }
        model.open()
        for query in ["poppa", "confetti"] {
            model.query = query
            XCTAssertEqual(model.rows.first?.kind, .poppa, query)
        }
        _ = await model.activateSelection()
        XCTAssertTrue(fired)
        XCTAssertFalse(model.isOpen)
    }
}
