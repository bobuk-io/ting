import AppKit
import SwiftUI
import XCTest
import TingCore
@testable import Ting

/// What launcha says Return does, against what Return then does. A temporary config and home, fake sources,
/// a fake opener and callback spies: nothing real is opened, no window is shown, no key is sent.
@MainActor
final class LaunchaReturnActionTests: XCTestCase {
    private var root: URL!
    private var savedConfig: String?
    private var controllers: [LaunchaController] = []

    override func setUp() async throws {
        _ = NSApplication.shared
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ting-launcha-return-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        root = try XCTUnwrap(LaunchaPathPolicy.realURL(url))
        savedConfig = ProcessInfo.processInfo.environment["TING_CONFIG"]
        setenv("TING_CONFIG", root.appendingPathComponent("config.json").path, 1)
    }

    override func tearDown() async throws {
        controllers.forEach { $0.close() }
        controllers = []
        if let savedConfig { setenv("TING_CONFIG", savedConfig, 1) } else { unsetenv("TING_CONFIG") }
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Fixtures

    /// The handlers that Return can reach.
    private enum Event: Equatable {
        case openApp, openFile, openSite, openPane, openQuicklink, runShortcut, reveal
        case openPanel(String), firePoppa, switchWindow, copy(String), toggleWidget(String), runMicro(String), showMicroError(String)

        /// The word for what the handler does, written here apart from the app's own mapping.
        var word: String {
            switch self {
            case .openApp, .openFile, .openSite, .openPane, .openQuicklink, .openPanel: "Open"
            case .runShortcut, .runMicro: "Run"
            case .switchWindow: "Switch to"
            case .copy: "Copy"
            case .toggleWidget: "Toggle"
            case .showMicroError: "Show error"
            case .firePoppa: "Fire"
            case .reveal: "Show in Finder"
            }
        }
    }

    @MainActor private final class Log { var events: [Event] = [] }

    @MainActor private final class SpyOpener: LaunchaOpening {
        let log: Log
        init(_ log: Log) { self.log = log }
        private func add(_ event: Event) -> LaunchOutcome { log.events.append(event); return .opened }
        func openApp(at url: URL, name: String) async -> LaunchOutcome { add(.openApp) }
        func openFile(_ url: URL, name: String) async -> LaunchOutcome { add(.openFile) }
        func openLowkeySite(_ url: URL, name: String) async -> LaunchOutcome { add(.openSite) }
        func openSettingsPane(_ url: URL, name: String) async -> LaunchOutcome { add(.openPane) }
        func runShortcut(id: String, name: String) async -> LaunchOutcome { add(.runShortcut) }
        func openQuicklink(_ link: Quicklink) async -> LaunchOutcome { add(.openQuicklink) }
        func reveal(_ url: URL) -> LaunchOutcome { log.events.append(.reveal); return .revealed }
    }

    @MainActor private final class SpyWindows: OpenWindowsSource {
        let log: Log
        init(_ log: Log) { self.log = log }
        func windows() -> AsyncStream<[OpenWindow]> {
            AsyncStream {
                $0.yield([OpenWindow(pid: 301, bundleID: nil, appName: "Editor", title: "demo draft", index: 0),
                          .otherSpace(pid: 302, bundleID: nil, appName: "Demo Player")])
                $0.finish()
            }
        }
        func switcher(for window: OpenWindow) -> WindowSwitchAction { { [log] in log.events.append(.switchWindow) } }
        func forget() {}
    }

    @MainActor private struct Fixture {
        var controller: LaunchaController
        var log: Log
        var history: URL
        var model: LaunchaModel { controller.model }
    }

    private func fixture() throws -> Fixture {
        let home = root!
        let log = Log()
        let apps = home.appendingPathComponent("Applications")
        for name in ["Demo Editor", "Demo Viewer"] {
            let contents = apps.appendingPathComponent(name + ".app/Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info = ["CFBundleName": name, "CFBundleIdentifier": "io.bobuk.test." + name.suffix(6).lowercased(), "CFBundlePackageType": "APPL"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
        }
        let report = home.appendingPathComponent("Demo report.txt")
        try Data("demo".utf8).write(to: report)
        let sites = try LowkeySite.decode(Data(#"{"sites":[{"alias":"demo","title":"Demo Home","startURL":"https://home.example.test"}]}"#.utf8))
        let history = home.appendingPathComponent("history.json")
        let model = LaunchaModel(opener: SpyOpener(log), historyStore: LaunchaHistoryStore(url: history),
            consent: LaunchaConsentStore(url: home.appendingPathComponent("consent.json")), home: home, lowkeySites: { sites },
            shortcuts: { [AppleShortcut(id: "5F0E4C5C-0000-4000-8000-000000000001", name: "Demo Shortcut")] },
            windows: SpyWindows(log), windowsAccess: { true }, makeServices: { policy in
                .init(index: LaunchaAppIndex(home: home, protectedFolders: policy, roots: [apps]),
                      spotlight: LaunchaSpotlight(home: home, protectedFolders: policy, debounce: .zero) { query in
                          "demo report".hasPrefix(query.lowercased()) ? [report] : []
                      })
            }, requestFolderAccess: { _ in })
        let controller = LaunchaController(model: model, presentsWindow: false)
        controllers.append(controller)
        model.clipbawdEnabled = true
        model.scheduleEnabled = true
        model.chattaEnabled = true
        model.emojjaEnabled = true
        model.lingvaEnabled = true
        model.scratchpadEnabled = true
        model.poppaEnabled = true
        model.windowSwitchEnabled = true
        model.galleryEnabled = true
        model.systemSettings = true
        model.shortcutsEnabled = true
        model.widgetIDs = ["demo-dashboard"]
        model.quicklinks = [Quicklink(name: "Demo Site", link: "https://example.com/demo"),
                            Quicklink(name: "Demo Notes", link: report.absoluteString, openWith: "com.example.editor")]
        let catalog = MicroAppCatalog.load([("demo-tool.yaml", """
            format: ting.microapp/2
            name: Demo Tool
            description: Does nothing.
            input: clipboard
            command: cat
            output:
              to: [panel]
            """), ("demo-broken.yaml", "format: ting.microapp/2\n")])
        model.setMicroApps(catalog.launchaCandidates(bindings: []), folder: home.appendingPathComponent("micro"))

        func panel(_ name: String) -> () -> Void { { log.events.append(.openPanel(name)) } }
        model.onOpenClipbawd = panel("Clipbawd")
        model.onOpenSchedule = panel("My Schedule")
        model.onOpenChatta = panel("Chatta")
        model.onOpenChattaWithoutHistory = panel("Chatta Without History")
        model.onOpenEmojja = panel("Emojja")
        model.onOpenLingva = panel("Lingva")
        model.onOpenScratchpad = panel("Scratchpad")
        model.onOpenWindowSwitch = panel("Switch Window")
        model.onOpenGallery = panel("App Gallery")
        model.onFirePoppa = { log.events.append(.firePoppa) }
        model.onToggleWidget = { log.events.append(.toggleWidget($0)) }
        model.onCopyValue = { value, _ in log.events.append(.copy(value)) }
        model.onStartMicro = { start in
            switch start {
            case .id(let id): log.events.append(.runMicro(id))
            case .file(let file): log.events.append(.showMicroError(file))
            }
        }
        return Fixture(controller: controller, log: log, history: history)
    }

    private func wait(_ message: String, _ condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(20)
        while !condition() {
            guard ContinuousClock.now < end else { return XCTFail("Timed out waiting for \(message)") }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// Opens launcha if needed, types `query` and selects the row called `name`.
    @discardableResult
    private func select(_ name: String, query: String, in fixture: Fixture) async throws -> LaunchaRow {
        let model = fixture.model
        if !model.isOpen { fixture.controller.open() }
        try await wait("the app index") { model.hasIndex }
        if model.query != query { model.query = query }
        try await wait("\(name) for \(query)") { model.rows.contains { $0.name == name } }
        let row = try XCTUnwrap(model.rows.first { $0.name == name })
        model.select(row.id)
        return try XCTUnwrap(model.selectedRow)
    }

    private func menu(_ controller: LaunchaController) -> PanelActionMenu {
        PanelActionMenu(kind: .launcha, actions: controller.panelActions(), openSettings: {}, shared: [])
    }

    private func footer(_ controller: LaunchaController) -> [PanelFooterCommand] { controller.panelActions().footerCommands }

    /// The case of a row. No `default`: a new kind does not compile until it is named here, and
    /// `testEveryKindSaysWhatReturnThenDoes` fails until it is activated there.
    private static func name(of kind: LaunchaRow.Kind) -> String {
        switch kind {
        case .app: "app"
        case .file: "file"
        case .clipbawd: "clipbawd"
        case .schedule: "schedule"
        case .chatta: "chatta"
        case .chattaWithoutHistory: "chattaWithoutHistory"
        case .emojja: "emojja"
        case .lingva: "lingva"
        case .scratchpad: "scratchpad"
        case .poppa: "poppa"
        case .windowSwitch: "windowSwitch"
        case .gallery: "gallery"
        case .window: "window"
        case .lowkeySite: "lowkeySite"
        case .settingsPane: "settingsPane"
        case .shortcut: "shortcut"
        case .widget: "widget"
        case .micro(_, _, let isWorking): isWorking ? "micro" : "brokenMicro"
        case .calculation: "calculation"
        case .quicklink: "quicklink"
        }
    }
    private static let kindCount = 21

    // MARK: Return

    func testEveryKindSaysWhatReturnThenDoes() async throws {
        let fixture = try fixture()
        let model = fixture.model
        // The query, the row's name, the handler, and the sentence for VoiceOver.
        let cases: [(String, String, Event, String)] = [
            ("demo", "Demo Editor", .openApp, "Opens the app"),
            ("demo", "Demo report.txt", .openFile, "Opens the file with its usual app"),
            ("clipbawd", "Clipbawd", .openPanel("Clipbawd"), "Opens clipboard history"),
            ("my schedule", "My Schedule", .openPanel("My Schedule"), "Opens upcoming calendar events and availability"),
            ("chatta", "Chatta", .openPanel("Chatta"), "Opens Chatta agent chat"),
            ("chatta", "Chatta Without History", .openPanel("Chatta Without History"), "Opens an agent chat that Ting does not save"),
            ("emojja", "Emojja", .openPanel("Emojja"), "Opens the emoji and symbols picker"),
            ("lingva", "Lingva", .openPanel("Lingva"), "Opens the translator"),
            ("scratchpad", "Scratchpad", .openPanel("Scratchpad"), "Opens your notes"),
            ("poppa", "Poppa", .firePoppa, "Fires confetti over the screen"),
            ("switch window", "Switch Window", .openPanel("Switch Window"), "Opens the list of open windows to switch to"),
            ("app gallery", "App Gallery", .openPanel("App Gallery"), "Opens the list of micro-apps you can install"),
            ("demo", "demo draft", .switchWindow, "Switches to the window"),
            ("demo", "Demo Player — on another Space", .switchWindow, "Switches to the app on another Space"),
            ("demo", "Demo Home", .openSite, "Opens the site in its lowkey profile"),
            ("bluetooth", "Bluetooth", .openPane, "Opens the pane in System Settings"),
            ("demo", "Demo Shortcut", .runShortcut, "Runs the shortcut"),
            ("demo", "demo-dashboard", .toggleWidget("demo-dashboard"), "Toggles widget visibility"),
            ("demo", "Demo Tool", .runMicro("demo-tool"), "Runs the micro-app"),
            ("demo", "demo-broken", .showMicroError("demo-broken.yaml"), "Shows the error of the file"),
            ("2+2", "4", .copy("4"), "Copies the result"),
            ("demo", "Demo Site", .openQuicklink, "Opens the link"),
            ("demo", "Demo Notes", .openQuicklink, "Opens the link with its app"),
        ]
        var seen: Set<String> = []
        for (query, name, event, statement) in cases {
            let row = try await select(name, query: query, in: fixture)
            seen.insert(Self.name(of: row.kind))

            // Row, footer, menu and accessibility say the same.
            let action = row.kind.returnAction
            XCTAssertEqual(action.title, event.word, name)
            XCTAssertEqual(action.statement, statement, name)
            let command = try XCTUnwrap(footer(fixture.controller).first, name)
            XCTAssertEqual(command.text, "↩ \(event.word.lowercased())", name)
            XCTAssertEqual(command.accessibilityLabel, "\(action.spoken), ↩", name)
            let item = try XCTUnwrap(menu(fixture.controller).menu.items.first, name)
            XCTAssertEqual(PanelActionMenu.title(of: item), event.word, name)
            XCTAssertEqual(PanelActionMenu.keys(of: item), "↩", name)
            XCTAssertTrue(item.isEnabled, name)

            // Command-Return shows a local item in Finder, and otherwise does nothing.
            fixture.log.events = []
            let revealed = await model.activateSelection(reveal: true)
            if row.revealURL == nil {
                XCTAssertNil(revealed, name)
                XCTAssertEqual(fixture.log.events, [], name)
                XCTAssertTrue(model.isOpen, name)
            } else {
                XCTAssertEqual(revealed, .revealed, name)
                XCTAssertEqual(fixture.log.events, [.reveal], name)
                XCTAssertFalse(model.isOpen, name)
                try await select(name, query: query, in: fixture)
            }

            fixture.log.events = []
            await model.activateSelection()
            XCTAssertEqual(fixture.log.events, [event], name)
            XCTAssertFalse(model.isOpen, name)
        }
        XCTAssertEqual(seen.count, Self.kindCount, "\(seen.sorted())")
    }

    func testTheFooterAndTheMenuRunTheHandlerTheyName() async throws {
        let fixture = try fixture()
        for run in [{ self.footer(fixture.controller).first?.perform() },
                    { let menu = self.menu(fixture.controller); menu.choose(menu.menu.items[0]) }] as [() -> Void] {
            for (name, event) in [("Demo Shortcut", Event.runShortcut), ("demo-broken", .showMicroError("demo-broken.yaml"))] {
                try await select(name, query: "demo", in: fixture)
                fixture.log.events = []
                run()
                try await wait(name) { !fixture.log.events.isEmpty }
                XCTAssertEqual(fixture.log.events, [event])
            }
        }
    }

    // MARK: Results and history

    func testResultsKeepTheirOrderAndOnlyLaunchesCount() async throws {
        let fixture = try fixture()
        let model = fixture.model
        try await select("Demo Shortcut", query: "demo", in: fixture)
        try await wait("the file and the windows") { model.rows.contains(where: \.isFile) && model.rows.contains(where: \.isWindow) }
        let ids = model.rows.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(ids.suffix(3), ["window:301:0", "window:302:space", "file:" + root.appendingPathComponent("Demo report.txt").path],
                       "the windows, then the files, below the rest")
        for _ in ids { model.moveSelection(by: 1); XCTAssertEqual(model.rows.map(\.id), ids) }

        func counted() -> [String: Int] {
            guard let data = try? Data(contentsOf: fixture.history), let history = try? LaunchHistory.decode(data) else { return [:] }
            return history.entries.mapValues(\.events.count)
        }
        for name in ["demo draft", "demo-dashboard", "demo-broken", "Demo report.txt"] {
            try await select(name, query: "demo", in: fixture)
            await model.activateSelection()
        }
        XCTAssertEqual(counted(), [:], "a window, a widget, an error and a file are no launches")

        let viewer = try await select("Demo Viewer", query: "demo", in: fixture)
        let editor = try XCTUnwrap(model.rows.first { $0.name == "Demo Editor" })
        func index(_ row: LaunchaRow) throws -> Int { try XCTUnwrap(model.rows.firstIndex { $0.id == row.id }) }
        XCTAssertLessThan(try index(editor), try index(viewer))
        await model.activateSelection()
        XCTAssertEqual(counted(), [viewer.id: 1])
        try await select("Demo Viewer", query: "demo", in: fixture)
        XCTAssertLessThan(try index(viewer), try index(editor), "a launched app ranks higher")
        XCTAssertEqual(Set(model.rows.map(\.id)).subtracting(ids), [], "the same results")
    }

    // MARK: Selection changes and empty results

    /// Every text on the panel an accessibility client reads: the real tree of the hidden panel.
    private func accessibility(of panel: NSPanel) throws -> [(role: String, label: String, help: String)] {
        var found: [(role: String, label: String, help: String)] = []
        // SwiftUI's nodes answer the accessibility selectors without declaring the protocol.
        func value(_ element: NSObject, _ key: String) -> Any? {
            element.responds(to: NSSelectorFromString(key)) ? element.value(forKey: key) : nil
        }
        func visit(_ element: NSObject, depth: Int) {
            guard depth < 60 else { return }
            found.append((value(element, "accessibilityRole") as? String ?? "", value(element, "accessibilityLabel") as? String ?? "",
                          value(element, "accessibilityHelp") as? String ?? ""))
            for case let child as NSObject in value(element, "accessibilityChildren") as? [Any] ?? [] { visit(child, depth: depth + 1) }
        }
        visit(try XCTUnwrap(panel.contentView), depth: 0)
        return found
    }

    private func searchField(in panel: NSPanel) throws -> NSTextField {
        func find(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.accessibilityLabel() == "Search apps and files" { return field }
            return view.subviews.lazy.compactMap(find).first
        }
        return try XCTUnwrap(panel.contentView.flatMap(find))
    }

    func testRowFooterMenuAndSearchFieldFollowTheSelectionAndClearWithIt() async throws {
        func expose(_ on: Bool) {
            NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: on as NSNumber, with: "AXEnhancedUserInterface")
        }
        expose(true)
        defer { expose(false) }
        let fixture = try fixture()
        let (controller, model) = (fixture.controller, fixture.model)
        let panel = controller.makePanel()
        controller.open()
        controller.place(panel, in: NSRect(x: 0, y: 0, width: 1440, height: 1000))
        try await select("Demo Editor", query: "demo", in: fixture)
        try await wait("the file and the windows") { model.rows.contains(where: \.isFile) && model.rows.contains(where: \.isWindow) }
        func layOut() async throws {
            for _ in 0..<3 { panel.contentView?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(5)) }
        }
        let field = try searchField(in: panel)
        let keys = "Up and down arrows choose a result. "
        let reveal = " Command-Return shows it in Finder."
        let end = " Escape closes launcha."
        for (name, rowLabel, word, statement, sentence) in [
            ("Demo Editor", "Demo Editor, app", "open", "Opens the app", keys + "Return opens the app." + reveal + end),
            ("demo draft", "demo draft, window of Editor", "switch to", "Switches to the window", keys + "Return switches to the window." + end),
            ("demo-dashboard", "demo-dashboard, Widga widget", "toggle", "Toggles widget visibility", keys + "Return toggles widget visibility." + end),
            ("Demo Tool", "Demo Tool, micro-app", "run", "Runs the micro-app", keys + "Return runs the micro-app." + reveal + end),
        ] {
            try await select(name, query: "demo", in: fixture)
            try await layOut()
            XCTAssertEqual(field.accessibilityHelp(), sentence, "the live field, not a new one")
            let nodes = try accessibility(of: panel)
            XCTAssertTrue(try searchField(in: panel) === field, name)
            let row = try XCTUnwrap(nodes.first { $0.label == rowLabel }, "\(rowLabel): \(nodes)")
            XCTAssertEqual(row.help, statement, name)
            let returns = nodes.filter { $0.label.hasSuffix(", ↩") }
            XCTAssertEqual(returns.map(\.label), [try XCTUnwrap(model.selectedRow).kind.returnAction.spoken + ", ↩"], name)
            XCTAssertEqual(footer(controller).map(\.text), ["↩ \(word)", "esc pull up"], name)
            XCTAssertEqual(PanelActionMenu.title(of: menu(controller).menu.items[0]).lowercased(), word, name)
        }
        XCTAssertEqual(menu(controller).titles, ["Run", "Show in Finder", "Set Global Shortcut…", "—", "Jump to Files", "—", "Settings…"])

        // Nothing found: no ↩ anywhere, Return does nothing, and the rest stays.
        model.query = "qqqzzz"
        try await wait("no results") { model.rows.isEmpty }
        try await layOut()
        XCTAssertNil(model.selectedRow)
        XCTAssertEqual(field.accessibilityHelp(), "No result is selected. Escape closes launcha.")
        XCTAssertEqual(footer(controller).map(\.text), ["esc pull up"])
        let empty = menu(controller)
        XCTAssertEqual(empty.titles, ["Show in Finder", "Set Global Shortcut…", "—", "Jump to Files", "—", "Settings…"])
        XCTAssertEqual(empty.menu.items.filter(\.isEnabled).map(PanelActionMenu.title(of:)).filter { !$0.isEmpty }, ["Settings…"])
        XCTAssertFalse(try accessibility(of: panel).contains { $0.label.contains("↩") })
        XCTAssertNotNil(PanelActionMenu.gear(in: panel), "the footer keeps its gear")
        fixture.log.events = []
        let outcome = await model.activateSelection()
        XCTAssertNil(outcome)
        XCTAssertEqual(fixture.log.events, [])
        XCTAssertTrue(model.isOpen)

        // Results again: the hint of the new selection.
        try await select("demo-broken", query: "demo", in: fixture)
        try await layOut()
        XCTAssertEqual(field.accessibilityHelp(), keys + "Return shows the error of the file." + reveal + end)
        XCTAssertFalse(panel.isVisible)
    }
}
