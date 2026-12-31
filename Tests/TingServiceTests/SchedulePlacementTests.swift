import AppKit
import BobukUI
import TingCore
import XCTest
@testable import Ting

/// Where My Schedule opens after its header was dragged. The real panel, never on a screen.
@MainActor
final class SchedulePlacementTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!
    private var scale: CGFloat = 1
    private var save: ((Double) -> Void)?
    private let screen = NSRect(x: 0, y: 0, width: 1_600, height: 1_000)

    override func setUp() async throws {
        _ = NSApplication.shared
        suite = "ting.schedule.place.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        (scale, save) = (PanelTextScale.ting.value, PanelTextScale.save)
        PanelTextScale.save = { _ in }
        PanelTextScale.ting.value = 1
    }

    override func tearDown() async throws {
        PanelTextScale.ting.value = scale
        PanelTextScale.save = save
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    private func make() -> (ScheduleController, SchedulePanel) {
        let controller = ScheduleController(model: ScheduleModel(service: MockScheduleService()), presentsWindow: false,
                                            canOpenAppURL: { _ in false }, openURL: { _ in false }, defaults: defaults)
        controller.visibleFrame = { [screen] _ in screen }
        let panel = controller.makePanel()
        controller.place(panel, in: screen)
        panel.contentView?.layoutSubtreeIfNeeded()
        return (controller, panel)
    }

    private func areas(in view: NSView?) -> [ScheduleDragArea.Area] {
        guard let view else { return [] }
        return (view as? ScheduleDragArea.Area).map { [$0] } ?? view.subviews.flatMap { areas(in: $0) }
    }

    private func mouse(_ type: NSEvent.EventType, _ panel: NSPanel, clicks: Int = 1) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                         context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
    }

    func testTheHeaderIsTheDragAreaExceptForItsTabs() throws {
        let (_, panel) = make()
        let area = try XCTUnwrap(areas(in: panel.contentView).first), content = try XCTUnwrap(panel.contentView)
        let frame = area.convert(area.bounds, to: nil)
        XCTAssertEqual(frame.width, panel.frame.width, accuracy: 0.5)
        XCTAssertEqual(frame.maxY, panel.frame.height, accuracy: 0.5)
        func hit(_ x: CGFloat, fromTop y: CGFloat) -> NSView? { content.hitTest(NSPoint(x: x, y: panel.frame.height - y)) }
        XCTAssertTrue(hit(40, fromTop: 28) is ScheduleDragArea.Area, "the title")
        XCTAssertTrue(hit(300, fromTop: 8) is ScheduleDragArea.Area, "above the header")
        XCTAssertFalse(hit(panel.frame.width - 40, fromTop: 28) is ScheduleDragArea.Area, "a tab")
        XCTAssertFalse(hit(40, fromTop: 300) is ScheduleDragArea.Area, "the list")
    }

    func testADragMovesThePanelAndASlipDoesNot() throws {
        let (_, panel) = make()
        let area = try XCTUnwrap(areas(in: panel.contentView).first)
        var moved = 0, reset = 0
        panel.onMoved = { moved += 1 }
        panel.onResetPlace = { reset += 1 }
        var pointer = NSPoint(x: 700, y: 800)
        area.pointer = { pointer }
        let start = panel.frame

        area.mouseDown(with: try mouse(.leftMouseDown, panel))
        pointer.x += 2
        area.mouseDragged(with: try mouse(.leftMouseDragged, panel))
        area.mouseUp(with: try mouse(.leftMouseUp, panel))
        XCTAssertEqual(panel.frame, start)
        XCTAssertEqual(moved, 0)

        area.mouseDown(with: try mouse(.leftMouseDown, panel))
        for _ in 0..<3 {
            pointer.x -= 50
            pointer.y -= 20
            area.mouseDragged(with: try mouse(.leftMouseDragged, panel))
        }
        area.mouseUp(with: try mouse(.leftMouseUp, panel))
        XCTAssertEqual(panel.frame, start.offsetBy(dx: -150, dy: -60))
        XCTAssertEqual(moved, 1)

        area.mouseDown(with: try mouse(.leftMouseDown, panel, clicks: 2))
        area.mouseUp(with: try mouse(.leftMouseUp, panel, clicks: 2))
        XCTAssertEqual([moved, reset], [1, 1])
    }

    func testThePlaceIsKeptAndReset() {
        let (controller, panel) = make()
        let own = panel.frame
        panel.setFrameOrigin(NSPoint(x: own.minX - 200, y: own.minY - 50))
        controller.panelDidMove(panel, in: screen)
        let dragged = panel.frame

        // ⌘+ keeps the top center and widens the panel around it.
        PanelTextScale.ting.value = 1.2
        controller.place(panel, in: screen)
        XCTAssertEqual(panel.frame.midX, dragged.midX, accuracy: 0.5)
        XCTAssertEqual(panel.frame.maxY, dragged.maxY, accuracy: 0.5)
        XCTAssertGreaterThan(panel.frame.width, dragged.width)
        PanelTextScale.ting.value = 1

        // The next start of Ting, then the same shift on another screen.
        let (next, reopened) = make()
        XCTAssertEqual(reopened.frame, dragged)
        next.place(reopened, in: screen.offsetBy(dx: 1_600, dy: 0))
        XCTAssertEqual(reopened.frame, dragged.offsetBy(dx: 1_600, dy: 0))

        next.resetPlace(reopened, in: screen)
        XCTAssertEqual(reopened.frame, own)
        XCTAssertEqual(make().1.frame, own)
    }

    func testAPanelMovedUpKeepsItsLargerHeight() {
        defaults.set([600.0, 900.0], forKey: "scheduleCardSize")
        let (controller, panel) = make()
        XCTAssertEqual(panel.frame.height, 820)
        panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: panel.frame.minY + 160))
        controller.panelDidMove(panel, in: screen)
        XCTAssertEqual(make().1.frame.height, 900)
    }

    func testABadStoredPlaceIsIgnored() {
        let own = make().1.frame
        for bad: Any in [[1.0], ["a", "b"], "x", [Double.nan, 0], [Double.infinity, 0]] {
            defaults.set(bad, forKey: "scheduleCardOffset")
            XCTAssertEqual(make().1.frame, own)
        }
    }

    // MARK: Window commands

    private let displays = [
        WindowDisplay(frame: NSRect(x: 0, y: 0, width: 1_600, height: 1_000), visibleFrame: NSRect(x: 0, y: 0, width: 1_600, height: 1_000)),
        WindowDisplay(frame: NSRect(x: 1_600, y: 0, width: 1_000, height: 700), visibleFrame: NSRect(x: 1_600, y: 0, width: 1_000, height: 700)),
    ]

    private func opened() -> (ScheduleController, SchedulePanel, (WindowCommand) -> Void) {
        let (controller, panel) = make()
        controller.model.setOpen(true)
        return (controller, panel, { [displays] in controller.run($0, gap: 0, displays: displays, strip: nil) })
    }

    func testWindowCommandsArrangeThePanelAndItReopensThatWay() {
        let expected: [(WindowCommand, NSRect)] = [
            (.maximize, screen),
            (.leftHalf, NSRect(x: 0, y: 0, width: 800, height: 1_000)),
            (.rightHalf, NSRect(x: 800, y: 0, width: 800, height: 1_000)),
            // A third is 533 points and half the height 500: the smallest panel, at the same edges.
            (.lastThird, NSRect(x: 1_000, y: 0, width: 600, height: 1_000)),
            (.bottomRightQuarter, NSRect(x: 800, y: 0, width: 800, height: 520)),
            (.topLeftQuarter, NSRect(x: 0, y: 480, width: 800, height: 520)),
        ]
        for (command, frame) in expected {
            let (controller, panel, run) = opened()
            run(command)
            XCTAssertEqual(panel.frame, frame, command.rawValue)
            XCTAssertEqual(controller.model.maxCardWidth, frame.width, command.rawValue)
            XCTAssertEqual(make().1.frame, frame, "\(command.rawValue), reopened")
        }
    }

    func testCommandsKeepTheGapAndTheStageManagerStrip() {
        let (controller, panel, _) = opened()
        controller.run(.maximize, gap: 10, displays: displays, strip: nil)
        XCTAssertEqual(panel.frame, screen.insetBy(dx: 10, dy: 10))
        controller.run(.maximize, gap: 0, displays: displays, strip: .left)
        let free = displays[0].reservingStageManager(.left).visibleFrame
        XCTAssertGreaterThan(free.minX, 0)
        XCTAssertEqual(panel.frame.minX, free.minX, accuracy: 1)
        XCTAssertEqual(panel.frame.maxX, free.maxX, accuracy: 1)
    }

    func testRestoreGoesBackToBeforeTheFirstCommand() {
        let (controller, panel, run) = opened()
        var messages: [String] = []
        controller.onToast = { message, _ in messages.append(message) }
        let own = panel.frame
        run(.restore)
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(panel.frame, own)

        run(.leftHalf)
        run(.nextDisplay)
        run(.maximize)
        XCTAssertEqual(panel.frame, displays[1].visibleFrame)
        run(.restore)
        XCTAssertEqual(panel.frame, own)
        XCTAssertEqual(make().1.frame, own, "nothing stays stored")

        // Closed in between: back to that size and place on the screen it is on now.
        run(.maximize)
        controller.close()
        controller.model.setOpen(true)
        controller.place(panel, in: displays[1].visibleFrame)
        run(.restore)
        XCTAssertEqual(panel.frame.width, own.width)
        XCTAssertTrue(displays[1].visibleFrame.contains(panel.frame))
        XCTAssertEqual(messages.count, 1)
    }

    /// Closes the panel and opens it with the pointer on the first display.
    private func reopen(_ controller: ScheduleController, _ panel: SchedulePanel) {
        controller.close()
        controller.model.setOpen(true)
        controller.place(panel, in: screen)
    }

    /// The next start of Ting: other objects over the same stored settings.
    private func restarted() throws -> (ScheduleController, SchedulePanel, (WindowCommand) -> Void) {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        return opened()
    }

    func testAManualChangeStartsANewRestore() throws {
        let changes: [(String, (SchedulePanel) throws -> Void)] = [
            ("drag", { [self] panel in
                let area = try XCTUnwrap(areas(in: panel.contentView).first)
                var pointer = NSPoint(x: 700, y: 800)
                area.pointer = { pointer }
                area.mouseDown(with: try mouse(.leftMouseDown, panel))
                pointer = NSPoint(x: 540, y: 750)
                area.mouseDragged(with: try mouse(.leftMouseDragged, panel))
                area.mouseUp(with: try mouse(.leftMouseUp, panel))
            }),
            ("resize", { panel in
                NotificationCenter.default.post(name: NSWindow.willStartLiveResizeNotification, object: panel)
                // The bottom left corner.
                let old = panel.frame
                panel.setFrame(NSRect(x: old.minX - 80, y: old.minY - 60, width: old.width + 80, height: old.height + 60),
                               display: false)
                NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: panel)
            }),
            ("double-click", { [self] panel in
                let area = try XCTUnwrap(areas(in: panel.contentView).first)
                area.mouseDown(with: try mouse(.leftMouseDown, panel, clicks: 2))
                area.mouseUp(with: try mouse(.leftMouseUp, panel, clicks: 2))
            }),
        ]
        for (name, change) in changes {
            defaults.removeObject(forKey: "scheduleCardSize")
            defaults.set([-100.0, 40.0], forKey: "scheduleCardOffset")
            let (controller, panel, run) = opened()
            var messages: [String] = []
            controller.onToast = { message, _ in messages.append(message) }
            let first = panel.frame
            run(.nextDisplay)
            reopen(controller, panel)
            XCTAssertEqual(panel.frame, first, name)

            try change(panel)
            let chosen = panel.frame
            XCTAssertNotEqual(chosen, first, name)
            run(.maximize)
            XCTAssertEqual(panel.frame, screen, name)
            run(.restore)
            XCTAssertEqual(panel.frame, chosen, name)
            XCTAssertEqual(make().1.frame, chosen, "\(name), reopened")
            XCTAssertEqual(messages, [], name)

            // The stored starting point goes too: the next start of Ting has nothing to restore.
            run(.maximize)
            try change(panel)
            let (next, last, runNext) = try restarted()
            next.onToast = { message, _ in messages.append(message) }
            let kept = last.frame
            runNext(.restore)
            XCTAssertEqual(messages, [WindowManagementError.noRestoreFrame.localizedDescription], name)
            XCTAssertEqual(last.frame, kept, name)
        }
    }

    func testRestoreSurvivesARestart() throws {
        let size = [700.0, 600.0], offset = [-150.0, 30.0]
        for (size, offset) in [(nil, nil), (size, nil), (nil, offset), (size, offset)] as [([Double]?, [Double]?)] {
            let name = "size \(String(describing: size)), offset \(String(describing: offset))"
            defaults.set(size, forKey: "scheduleCardSize")
            defaults.set(offset, forKey: "scheduleCardOffset")
            let (_, before, run) = opened()
            let original = before.frame
            run(.maximize)

            let (controller, panel, runNext) = try restarted()
            var messages: [String] = []
            controller.onToast = { message, _ in messages.append(message) }
            XCTAssertEqual(panel.frame, screen, name)
            // Neither Ting's own placement nor another command nor another opening is a new starting point.
            panel.onTextZoom?(1)
            panel.onTextZoom?(0)
            runNext(.leftHalf)
            reopen(controller, panel)
            runNext(.restore)
            XCTAssertEqual(panel.frame, original, name)
            XCTAssertEqual(messages, [], name)
            XCTAssertEqual(defaults.array(forKey: "scheduleCardSize") as? [Double], size, name)
            XCTAssertEqual(defaults.array(forKey: "scheduleCardOffset") as? [Double], offset, name)

            // Used up, also for the start after that.
            let (last, _, runLast) = try restarted()
            last.onToast = { message, _ in messages.append(message) }
            runLast(.restore)
            XCTAssertEqual(messages.count, 1, name)
        }
    }

    func testAnotherDisplayKeepsThePlaceAndIsNotStored() {
        let (_, panel, run) = opened()
        let own = panel.frame
        run(.nextDisplay)
        XCTAssertEqual(panel.frame.midX, 2_100)
        XCTAssertTrue(displays[1].visibleFrame.contains(panel.frame))
        run(.nextDisplay)
        XCTAssertEqual(panel.frame, own)
        run(.previousDisplay)
        XCTAssertEqual(panel.frame.midX, 2_100)
        XCTAssertEqual(make().1.frame, own)
    }

    func testOneDisplayHasNoNextOne() {
        let (controller, panel, _) = opened()
        var messages: [String] = []
        controller.onToast = { message, _ in messages.append(message) }
        let own = panel.frame
        controller.run(.nextDisplay, gap: 0, displays: [displays[0]], strip: nil)
        XCTAssertEqual(messages, ["There is no other display."])
        XCTAssertEqual(panel.frame, own)
    }
}
