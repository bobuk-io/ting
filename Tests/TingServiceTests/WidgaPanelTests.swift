import AppKit
import BobukTestSupport
import BobukUI
import XCTest
import TingCore
import TingWidga
@testable import Ting

@MainActor final class WidgaPanelTests: XCTestCase {
    private static let layout = """
    format: ting.widga.layer/1
    widgets:
      - id: bar
        relativeTo: screen:top
        anchor: top
        selecta: true
        launcha: true
        content: [clock]
      - id: jobs
        relativeTo: screen:bottom
        anchor: bottom
        selecta: true
        desktop: false
        content: [jobs]
    """

    private static let clock = """
    format: ting.widga.block/1
    id: clock
    description: Local time
    source:
      system: clock
    view:
      text: "{time}"
    """

    private static let jobs = """
    format: ting.widga.block/1
    id: jobs
    description: Jobs
    source:
      micro: job-status
      interval: 1m
    view:
      text: "{state}"
    """

    private func panelLine(_ id: String, _ json: String) -> String {
        "{\"panelData\":{\"id\":\"\(id)\",\"data\":\"\(Data(json.utf8).base64EncodedString())\",\"at\":\"2026-12-20T10:15:00Z\"}}"
    }

    func testResidentBindsPanelDataOffTheMainThread() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let helper = try temp.executable("panel-helper", script: """
        echo '\(panelLine("clock", #"{"time":"10:15:00"}"#))'
        echo '\(panelLine("other", #"{"time":"secret"}"#))'
        exec /bin/sleep 10
        """)
        let resident = WidgetResident()
        defer { resident.stop() }
        resident.panelDefinitions.set(["clock": try WidgetDefinition.parse(Self.clock)])
        let received = expectation(description: "panel data")
        received.expectedFulfillmentCount = 2
        var items: [(WidgetPanelData, WidgetSnapshot?)] = []
        resident.onPanelData = { item, snapshot in
            items.append((item, snapshot))
            received.fulfill()
        }
        try resident.start(helper: helper, widgets: temp.url, micro: temp.url, maxTimeout: 300)
        // A busy machine starts the helper slowly; a miss fails the test instead of crashing the run.
        await fulfillment(of: [received], timeout: 15)
        XCTAssertEqual(items.map(\.0.id), ["clock", "other"])
        guard items.count == 2 else { return }
        XCTAssertEqual(items[0].1?.text, "10:15:00")
        XCTAssertEqual(items[0].0.at, ISO8601DateFormatter().date(from: "2026-12-20T10:15:00Z"))
        // No definition, no binding: Ting does not draw a block it does not know.
        XCTAssertNil(items[1].1)
    }

    func testRealResidentSendsOnlyMarkedBlocks() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let helper = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("ting-widgets")
        let folder = temp.url.appendingPathComponent("widgets")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Self.clock.write(to: folder.appendingPathComponent("clock.yaml"), atomically: true, encoding: .utf8)
        try Self.clock.replacingOccurrences(of: "id: clock", with: "id: quiet")
            .write(to: folder.appendingPathComponent("quiet.yaml"), atomically: true, encoding: .utf8)
        try """
        format: ting.widga.layer/1
        widgets:
          - id: bar
            relativeTo: screen:top
            anchor: top
            selecta: true
            desktop: false
            content: [clock]
          - id: plain
            relativeTo: screen:bottom
            anchor: bottom
            content: [quiet]
        """.write(to: folder.appendingPathComponent("layout.yaml"), atomically: true, encoding: .utf8)
        let resident = WidgetResident()
        defer { resident.stop() }
        resident.panelDefinitions.set(["clock": try WidgetDefinition.parse(Self.clock)])
        var items: [(WidgetPanelData, WidgetSnapshot?)] = []
        resident.onPanelData = { items.append(($0, $1)) }
        try resident.start(helper: helper, widgets: folder, micro: temp.url.appendingPathComponent("micro"), maxTimeout: 30,
                           approvals: temp.url.appendingPathComponent("approvals.json"))
        for _ in 0..<200 where items.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertGreaterThanOrEqual(items.count, 2)
        XCTAssertEqual(Set(items.map(\.0.id)), ["clock"])
        XCTAssertNotNil(items.first?.1?.text)
        // One line a second at most, and only changes.
        let times = items.map(\.0.at)
        XCTAssertEqual(Set(times).count, times.count)
    }

    func testPanelsReadTheCacheAndKeepItAcrossARestart() async throws {
        _ = NSApplication.shared
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let config = try temp.file("config.json")
        let folder = WidgaStore.folderURL(configURL: config)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Self.clock.write(to: folder.appendingPathComponent("clock.yaml"), atomically: true, encoding: .utf8)
        try Self.layout.replacingOccurrences(of: "content: [jobs]", with: "content: [clock]")
            .write(to: folder.appendingPathComponent("layout.yaml"), atomically: true, encoding: .utf8)
        let model = AppModel(presentsWindows: false, store: ConfigStore(url: config))
        model.update { $0.widga.enabled = true }
        // The first run sends data, then exits when asked; the restarted one stays quiet.
        let helper = try temp.executable("widget-helper", script: """
        if [ -e "$0.ran" ]; then exec /bin/sleep 15; fi
        touch "$0.ran"
        echo '{"clock":"visible"}'
        echo '\(panelLine("clock", #"{"time":"10:15:00"}"#))'
        while [ ! -e "$0.quit" ]; do /bin/sleep 0.05; done
        exit 1
        """)
        let controller = WidgaController(model: model, helper: helper)
        defer { controller.shutdown() }
        await model.widgaStore.pendingReload?.value
        // Up to 15 s: a busy machine starts the helper slowly.
        for _ in 0..<750 where model.widgaPanelData["clock"] == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(model.widgaPanelData["clock"]?.snapshot?.text, "10:15:00")

        // Opening a panel reads memory at once: Selecta gets both rows, Launcha the preview.
        var previews: [String: WidgetPanelRow] = [:]
        model.widgaPanels.onLaunchaPreviews = { previews = $0 }
        // As `AppModel.start()` wires it.
        model.widgaPanels.onSelectaRows = { [leader = model.leader] in leader.setWidgetRows($0) }
        model.widgaPanels.setSelectaOpen(true)
        model.widgaPanels.setLaunchaOpen(true)
        XCTAssertEqual(model.leader.session.widgetRows.map(\.id), ["bar", "jobs"])
        XCTAssertEqual(model.leader.session.widgetRows.first?.blocks.first?.snapshot?.text, "10:15:00")
        XCTAssertEqual(previews.keys.sorted(), ["bar"])

        // A crash keeps the data, dimmed until a new resident sends fresh records.
        try Data().write(to: helper.appendingPathExtension("quit"))
        for _ in 0..<750 where model.widgaPanelData["clock"]?.previousRun != true {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(model.widgaPanelData["clock"]?.previousRun, true)
        for _ in 0..<750 where model.leader.session.widgetRows.first?.isStale != true {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(model.leader.session.widgetRows.first?.isStale, true)

        // Widga off: no data and no section.
        model.update { $0.widga.enabled = false }
        for _ in 0..<100 where !model.leader.session.widgetRows.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(model.widgaPanelData.isEmpty)
        XCTAssertTrue(model.leader.session.widgetRows.isEmpty)
        XCTAssertTrue(previews.isEmpty)
        model.widgaPanels.setSelectaOpen(false)
        model.widgaPanels.setLaunchaOpen(false)
        model.widgaStore.stopWatching()
    }

    private func rows(states: [String: WidgetRuntimeState]) throws -> [WidgetPanelRow] {
        let definitions = ["clock": try WidgetDefinition.parse(Self.clock), "jobs": try WidgetDefinition.parse(Self.jobs)]
        return WidgetPanels.selectaRows(.init(layout: try WidgetLayout.parse(Self.layout), definitions: definitions, states: states))
    }

    private func controller(position: SelectaSchedulePosition) -> LeaderController {
        let controller = LeaderController(presentsWindow: false)
        var config = Config()
        config.items = [Item(key: "a", label: "a", action: .url("https://example.com/a")),
                        Item(key: "b", label: "b", action: .url("https://example.com/b"))]
        config.schedule.selectaPosition = position
        controller.configure(config)
        controller.leaderPressed(at: 1)
        controller.leaderReleased()
        return controller
    }

    private func press(_ code: UInt16, _ controller: LeaderController, flags: NSEvent.ModifierFlags = [.numericPad, .function]) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                     context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        controller.handleKeyDown(event)
    }

    func testArrowsReachOnlyLockedRowsAndReturnOpensTheApproval() throws {
        for position in [SelectaSchedulePosition.bottom, .top] {
            let controller = controller(position: position)
            var opened: [WidgetPanelRow] = []
            controller.onOpenWidgetRow = { opened.append($0) }
            controller.setWidgetRows(try rows(states: ["clock": .visible, "jobs": .needsApproval]))
            XCTAssertEqual(controller.session.widgetRows.map(\.id), ["bar", "jobs"])
            XCTAssertEqual(controller.session.selectableWidgetRows.map(\.id), ["jobs"])
            // Two bindings and one locked row: the live clock row takes no selection.
            XCTAssertEqual(controller.session.rowCount, 3)
            controller.session.selection = position == .top ? 1 : 0
            XCTAssertEqual(controller.session.selectedItem?.key, "a")
            press(position == .top ? 126 : 125, controller)
            if position == .bottom { press(125, controller) }
            XCTAssertEqual(controller.session.selectedWidgetRow?.id, "jobs")
            XCTAssertNil(controller.session.selectedItem)
            press(36, controller)
            XCTAssertEqual(opened.map(\.lock), [.approval(micro: "job-status")])
            XCTAssertFalse(controller.isOpen)
        }
    }

    /// The footer names what ↩ does on a locked row and runs it as the key does (#98).
    func testFooterOfALockedWidgetRowApprovesAndJumpsLikeTheKeys() throws {
        let controller = controller(position: .bottom)
        var opened: [WidgetPanelRow] = []
        controller.onOpenWidgetRow = { opened.append($0) }
        controller.setWidgetRows(try rows(states: ["clock": .visible, "jobs": .needsApproval]))
        func commands() -> [PanelFooterCommand] {
            LeaderMenuView.footerCommands(session: controller.session, onCommand: { controller.perform($0) })
        }
        /// The footer's and the actions menu's (#99), as `keys word`.
        func actions() -> [String] { controller.panelActions().map { "\($0.action.keys) \($0.action.label)" } }
        XCTAssertEqual(commands().map(\.text), ["↩ open", "esc close"], "the jumps are in the actions menu")
        XCTAssertEqual(actions(), ["↩ open", "⌘↑ bindings", "⌘↓ widgets", "esc close"])
        try XCTUnwrap(controller.panelActions().first { $0.action.keys == "⌘↓" }).perform()
        XCTAssertEqual(controller.session.selectedWidgetRow?.id, "jobs")
        XCTAssertEqual(commands().map(\.text), ["↩ approve", "esc close"])
        XCTAssertEqual(actions(), ["↩ approve", "⌘↑ bindings", "⌘↓ widgets", "esc close"])
        try XCTUnwrap(commands().first { $0.keys == "↩" }).perform()
        XCTAssertEqual(opened.map(\.lock), [.approval(micro: "job-status")])
        XCTAssertFalse(controller.isOpen)
    }

    func testSectionHidesInGroupsAndKeepsTheSelection() throws {
        let controller = controller(position: .bottom)
        controller.setWidgetRows(try rows(states: ["jobs": .needsApproval]))
        controller.session.selection = controller.session.selectionIndex(forWidgetRowID: "jobs")
        // Data changes keep the selected row.
        controller.setWidgetRows(try rows(states: ["clock": .visible, "jobs": .needsApproval]))
        XCTAssertEqual(controller.session.selectedWidgetRow?.id, "jobs")
        // Once approved, nothing is selectable in the section.
        controller.setWidgetRows(try rows(states: ["clock": .visible, "jobs": .waiting]))
        XCTAssertTrue(controller.session.selectableWidgetRows.isEmpty)
        XCTAssertEqual(controller.session.rowCount, 2)
        controller.session.path = ["g"]
        XCTAssertTrue(controller.session.widgetRows.isEmpty)
    }

    func testLaunchaWidgetRowsGetTheirPreview() throws {
        let preview = try XCTUnwrap(rows(states: ["clock": .visible]).first)
        let locked = try XCTUnwrap(rows(states: ["jobs": .needsApproval]).last)
        let widget = LaunchaRow(id: "widget:bar", kind: .widget("bar"), name: "bar", detail: "Widga · Toggle widget")
        let lockedRow = LaunchaRow(id: "widget:jobs", kind: .widget("jobs"), name: "jobs", detail: "Widga · Toggle widget")
        let app = LaunchaRow(id: "app", kind: .builtin(.clipbawd), name: "Clipbawd", detail: "")
        let previews = ["bar": preview, "jobs": locked]
        XCTAssertEqual(widget.widgetPreview(in: previews), preview)
        XCTAssertNil(app.widgetPreview(in: previews))
        XCTAssertNil(widget.widgetPreview(in: [:]))
        // A preview row is taller; a locked one keeps the plain height with its lock as detail.
        XCTAssertEqual(LaunchaRow.listHeight([widget, lockedRow, app], previews: previews),
                       LaunchaRow.widgetPreviewRowHeight + 2 * PickerMetrics.rowHeight)
        XCTAssertEqual(LaunchaRow.listHeight([widget, app], previews: [:]), 2 * PickerMetrics.rowHeight)
    }

    // MARK: Menu bar items

    /// Records what the menu bar would show.
    private final class RecordedItem: WidgetStatusItemPresenting {
        let id: String
        var menu: NSMenu?
        private(set) var state: WidgetMenuBarState?
        private(set) var removed = false

        init(_ id: String) { self.id = id }
        func show(_ state: WidgetMenuBarState) { self.state = state }
        func remove() { removed = true }

        /// Opens the menu and returns its rows; an unavailable action has a minus.
        func rows() -> [String] {
            guard let menu else { return [] }
            menu.delegate?.menuNeedsUpdate?(menu)
            return menu.items.map { $0.isSeparatorItem ? "—" : ($0.action != nil && !$0.isEnabled ? "-" : "") + $0.title }
        }

        func choose(_ title: String) throws {
            _ = rows()
            let row = try XCTUnwrap(menu?.items.first { $0.title == title })
            _ = try XCTUnwrap(row.target as? NSObject).perform(XCTUnwrap(row.action), with: row)
        }
    }

    @MainActor private struct MenuFixture {
        let temp: TemporaryDirectory
        let model: AppModel
        let approvals: URL
        let approvalPanel: LaunchaWidgetApprovalTests.RecordingApprovals
    }

    /// `jobs` has a `menuBar`, no desktop window and an unapproved one-shot or periodic micro-app; its
    /// child `kid` puts the clock into the menu bar.
    private func menuFixture(interval: String = "  interval: 1m\n", command: String = "echo '{}'") async throws -> MenuFixture {
        _ = NSApplication.shared
        let temp = try TemporaryDirectory()
        let config = try temp.file("config.json")
        try Data(#"{"widga":{"enabled":true},"showMenuBarIcon":false}"#.utf8).write(to: config)
        let approvals = temp.url.appendingPathComponent("approvals.json")
        let flow = MicroAppFlowController(approvals: MicroAppApprovalStore(url: approvals),
                                          values: MicroAppValueStore(url: temp.url.appendingPathComponent("values.json")),
                                          presentsWindow: false, frontmost: { nil })
        let panel = LaunchaWidgetApprovalTests.RecordingApprovals()
        let model = AppModel(presentsWindows: false, store: ConfigStore(url: config),
                             hotkeys: HotkeyService(register: { _, _ in .active }), microAppFlow: flow, widgetApprovals: panel)
        let micro = model.microStore.folderURL, widgets = model.widgaStore.folderURL
        for folder in [micro, widgets] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        try Data("format: ting.microapp/2\nid: job-status\ndescription: Demo\ninput: none\ncommand: |\n  \(command)\n".utf8)
            .write(to: micro.appendingPathComponent("job-status.yaml"))
        try Data(Self.clock.utf8).write(to: widgets.appendingPathComponent("clock.yaml"))
        try Data(Self.jobs.replacingOccurrences(of: "  interval: 1m\n", with: interval).utf8)
            .write(to: widgets.appendingPathComponent("jobs.yaml"))
        try Data("""
        format: ting.widga.layer/1
        widgets:
          - id: jobs
            relativeTo: screen:top
            anchor: top
            desktop: false
            content: [jobs]
            menuBar:
              block: jobs
              icon: tray
              text: "{state}"
              tooltip: "Jobs: {state}"
          - id: kid
            relativeTo: widget:jobs:bottom
            anchor: top
            content: [clock]
            menuBar:
              block: clock
              text: "{time}"
        """.utf8).write(to: widgets.appendingPathComponent("layout.yaml"))
        model.start()
        await model.widgaStore.pendingReload?.value
        XCTAssertEqual(model.widgaCatalog?.issues, [])
        return MenuFixture(temp: temp, model: model, approvals: approvals, approvalPanel: panel)
    }

    private func approveJobs(_ f: MenuFixture) throws {
        let entry = try XCTUnwrap(f.model.microApps.first { $0.app?.id == "job-status" })
        f.model.setMicroAppApproval(entry, approved: true)
        XCTAssertTrue(f.model.isMicroAppApproved(entry))
    }

    private func wait(_ message: String, _ condition: () -> Bool) async throws {
        // Up to 15 s: a busy machine starts the helper slowly.
        for _ in 0..<750 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), message)
    }

    func testMenuBarItemsFollowTheSwitchesAndGateTheirActions() async throws {
        let f = try await menuFixture()
        let model = f.model
        defer { model.widgaStore.stopWatching(); f.temp.remove() }
        var made: [RecordedItem] = []
        var performed: [String] = []
        var time = Date(timeIntervalSince1970: 1_800_000_000)
        let controller = WidgetStatusItemController(model: model, makeItem: { id in
            made.append(RecordedItem(id))
            return made[made.count - 1]
        }, perform: { performed.append("\($0) \($1.id)") }, now: { time })
        defer { controller.stop() }
        func live() -> [String] { made.filter { !$0.removed }.map(\.id) }

        // Ting's own icon is off and `jobs` has no desktop window: both items are there.
        XCTAssertEqual(live(), ["jobs", "kid"])
        let jobs = try XCTUnwrap(made.first)
        XCTAssertEqual(jobs.rows(), ["jobs", "Needs approval", "Review the micro-app job-status before it can run.", "No data yet", "—",
                                     "-Refresh Now", "Review Approval…", "-Reload Widga"])
        XCTAssertEqual(jobs.state?.mark, .locked)
        // Opening the menu does nothing by itself.
        XCTAssertEqual(performed, [])
        try jobs.choose("Refresh Now")
        XCTAssertEqual(performed, [], "an unavailable action does nothing")
        try jobs.choose("Review Approval…")
        XCTAssertEqual(performed, ["approve jobs"])

        // Approved, then a result; a minute source is late after two minutes without another result.
        try approveJobs(f)
        let data = Data(#"{"state":""}"#.utf8)
        let block = try WidgetDefinition.parse(Self.jobs)
        model.widgaStates = ["jobs": .hidden, "clock": .visible]
        model.widgaPanelData["jobs"] = .init(data: data, snapshot: try WidgetSnapshot(widget: block, data: data), at: time)
        controller.refresh()
        XCTAssertEqual(jobs.state?.title, "")
        XCTAssertEqual(jobs.state?.icon, "tray", "an empty text leaves the icon to click")
        XCTAssertEqual(jobs.state?.tooltip, "Jobs:\njobs: Up to date")
        XCTAssertEqual(jobs.rows().suffix(5), ["Updated 0 s ago", "—", "Refresh Now", "-Review Approval…", "-Reload Widga"])
        XCTAssertEqual(controller.nextCheck, time + 120)
        time += 121
        controller.refresh()
        XCTAssertEqual(jobs.state?.mark, .stale)
        XCTAssertEqual(jobs.rows()[1...2], ["Update is overdue · showing old data", "Updated 2 min ago"])
        model.widgaStates["jobs"] = .timeout
        controller.refresh()
        XCTAssertEqual(jobs.state?.mark, .failure)
        XCTAssertEqual(jobs.rows()[2], "The micro-app exceeded its time limit.")
        XCTAssertNotNil(NativeWidgetStatusItem.image(icon: "tray", mark: .failure))

        // A reload keeps the items. Hiding one leaves the settings of the resident alone.
        model.reloadWidgaCatalog()
        await model.widgaStore.pendingReload?.value
        controller.refresh()
        XCTAssertEqual(made.count, 2)
        let resident = model.config.widga.residentSettings
        model.setWidgetMenuBarVisible(false, id: "jobs")
        controller.refresh()
        XCTAssertEqual(live(), ["kid"])
        XCTAssertEqual(model.config.widga.residentSettings, resident)
        XCTAssertEqual(try ConfigStore(url: model.store.url).load().get().widga.hiddenMenuBar, ["jobs"])
        model.setWidgetMenuBarVisible(true, id: "jobs")
        controller.refresh()
        XCTAssertEqual(live(), ["kid", "jobs"])
        // Desktop visibility does not matter; a disabled parent takes its child along.
        model.toggleWidget("kid")
        controller.refresh()
        XCTAssertEqual(live(), ["kid", "jobs"])
        model.setWidgetEnabled(false, id: "jobs")
        controller.refresh()
        XCTAssertEqual(live(), [])
        model.setWidgetEnabled(true, id: "jobs")
        controller.refresh()
        XCTAssertEqual(live(), ["jobs", "kid"])
        let layout = model.widgaStore.folderURL.appendingPathComponent("layout.yaml")
        let yaml = try String(contentsOf: layout, encoding: .utf8)
        // `kid` loses its last three lines, the `menuBar`.
        try (yaml.split(separator: "\n").dropLast(3).joined(separator: "\n") + "\n")
            .write(to: layout, atomically: true, encoding: .utf8)
        model.reloadWidgaCatalog()
        await model.widgaStore.pendingReload?.value
        controller.refresh()
        XCTAssertEqual(live(), ["jobs"])
        model.update { $0.widga.enabled = false }
        controller.refresh()
        XCTAssertEqual(live(), [])
    }

    /// The whole way with the real resident: a result reaches the item, and Refresh Now runs the
    /// healthy one-shot source again through the resident's schedule, once per click.
    func testMenuBarShowsAResidentResultAndRefreshesIt() async throws {
        let f = try await menuFixture(interval: "", command: #"echo run >> "$RUNS"; echo "{\"state\":\"run $(wc -l < "$RUNS" | tr -d ' ')\"}""#
            .replacingOccurrences(of: "$RUNS", with: "RUNS_FILE"))
        let model = f.model
        defer { model.widgaStore.stopWatching(); f.temp.remove() }
        let runs = f.temp.url.appendingPathComponent("runs")
        let program = model.microStore.folderURL.appendingPathComponent("job-status.yaml")
        try String(contentsOf: program, encoding: .utf8).replacingOccurrences(of: "RUNS_FILE", with: runs.path)
            .write(to: program, atomically: true, encoding: .utf8)
        model.reload()
        await model.widgaStore.pendingReload?.value
        let helper = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("ting-widgets")
        let resident = WidgaController(model: model, helper: helper)
        defer { resident.shutdown() }
        var made: [RecordedItem] = []
        let controller = WidgetStatusItemController(model: model, makeItem: { id in
            made.append(RecordedItem(id))
            return made[made.count - 1]
        })
        defer { controller.stop() }
        let jobs = try XCTUnwrap(made.first { $0.id == "jobs" })

        try await wait("the resident reports the lock") { model.widgaStates["jobs"] == .needsApproval }
        try jobs.choose("Refresh Now")
        try jobs.choose("Review Approval…")
        try await wait("the existing approval panel opens") { !f.approvalPanel.reviews.isEmpty }
        XCTAssertEqual(f.approvalPanel.reviews.first?.sources.map(\.id), ["job-status"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: runs.path), "nothing runs before the approval")
        f.approvalPanel.approve()

        // The record comes before the state that enables Refresh Now, and a disabled row ignores a click.
        try await wait("first result") {
            jobs.state?.title == "run 1" && jobs.state?.status == "Up to date" && jobs.state?.enabledActions.contains(.refresh) == true
        }
        try jobs.choose("Refresh Now")
        try await wait("second result") { jobs.state?.title == "run 2" && jobs.state?.status == "Up to date" }
        XCTAssertEqual(try String(contentsOf: runs, encoding: .utf8), "run\nrun\n")
        XCTAssertEqual(made.map(\.id), ["jobs", "kid"])
    }
}
