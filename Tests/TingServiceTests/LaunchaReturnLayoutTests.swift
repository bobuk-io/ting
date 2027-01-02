import AppKit
import XCTest
import BobukUI
import TingCore
@testable import Ting

/// The ↩ and verb of the selected launcha row, measured in the panel the app builds. The panel is never
/// shown or activated; the results are made up, in a temporary home.
@MainActor
final class LaunchaReturnLayoutTests: XCTestCase {
    private var home: URL!
    private var savedConfig: String?
    private var previousScale: CGFloat = 1
    private var controllers: [LaunchaController] = []

    override func setUp() async throws {
        _ = NSApplication.shared
        home = FileManager.default.temporaryDirectory.appendingPathComponent("ting-launcha-return-layout-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        savedConfig = ProcessInfo.processInfo.environment["TING_CONFIG"]
        setenv("TING_CONFIG", home.appendingPathComponent("config.json").path, 1)
        previousScale = PanelTextScale.ting.value
    }

    override func tearDown() async throws {
        controllers.forEach { $0.close() }
        controllers = []
        PanelTextScale.ting.value = previousScale
        if let savedConfig { setenv("TING_CONFIG", savedConfig, 1) } else { unsetenv("TING_CONFIG") }
        try? FileManager.default.removeItem(at: home)
    }

    // MARK: Fixtures

    private nonisolated static let longName = "Demo quarterly planning notes with a very long name that cannot fit into one row of launcha at any text size, final part Omega"

    @MainActor private final class Windows: OpenWindowsSource {
        func windows() -> AsyncStream<[OpenWindow]> {
            AsyncStream {
                $0.yield([OpenWindow(pid: 301, bundleID: nil, appName: "Editor", title: "demo draft", index: 0)])
                $0.finish()
            }
        }
        func switcher(for window: OpenWindow) -> WindowSwitchAction { {} }
        func forget() {}
    }

    private func launcha(scale: CGFloat, longName: String = longName, widgets: [String] = ["demo-dashboard"], sites: [LowkeySite] = [], apps: [URL] = [],
                         rates: ExchangeRateStores? = nil,
                         micro: [(String, String)] = [("demo-broken.yaml", "format: ting.microapp/2\n")]) async throws -> (LaunchaController, LaunchaPanel) {
        PanelTextScale.ting.value = scale
        let home = home!
        let model = LaunchaModel(opener: ActionRunner(locateLowkey: { nil }),
            historyStore: LaunchaHistoryStore(url: home.appendingPathComponent("history.json")),
            consent: LaunchaConsentStore(url: home.appendingPathComponent("consent.json")), home: home, lowkeySites: { sites },
            shortcuts: { [AppleShortcut(id: "5F0E4C5C-0000-4000-8000-000000000001", name: "Demo Shortcut")] },
            windows: Windows(), windowsAccess: { true }, rates: rates, makeServices: { policy in
                .init(index: LaunchaAppIndex(home: home, protectedFolders: policy, roots: apps),
                      spotlight: LaunchaSpotlight(home: home, protectedFolders: policy, debounce: .zero) { _ in [] })
            }, requestFolderAccess: { _ in })
        model.builtinActions = [.poppa]
        model.shortcutsEnabled = true
        model.widgetIDs = widgets
        model.quicklinks = [Quicklink(name: longName, link: "https://example.com/long"),
                            Quicklink(name: "Demo Site", link: "https://example.com/demo")]
        model.setMicroApps(MicroAppCatalog.load(micro).launchaCandidates(bindings: []),
                           folder: home.appendingPathComponent("micro"))
        let controller = LaunchaController(model: model, presentsWindow: false)
        controllers.append(controller)
        controller.chrome.marksRowParts = true
        controller.chrome.hotkeys = [.quicklink(0): try XCTUnwrap(Hotkey(string: "ctrl+option+shift+cmd+f13")),
                                     .quicklink(1): try XCTUnwrap(Hotkey(string: "cmd+f14")),
                                     .launcher(.poppa): try XCTUnwrap(Hotkey(string: "cmd+f15"))]
        let panel = controller.makePanel()
        controller.open()
        controller.place(panel, in: NSRect(x: 0, y: 0, width: 1440, height: 1400))
        controller.chrome.focusToken += 1
        return (controller, panel)
    }

    private func settle(_ controller: LaunchaController, _ panel: NSPanel) async throws {
        for _ in 0..<3 {
            panel.contentView?.layoutSubtreeIfNeeded()
            let end = ContinuousClock.now + .seconds(15)
            repeat { try await Task.sleep(for: .milliseconds(2)) } while controller.pendingFit != nil && ContinuousClock.now < end
        }
    }

    private func type(_ query: String, _ controller: LaunchaController, _ panel: NSPanel, until ready: (LaunchaModel) -> Bool) async throws {
        controller.model.query = query
        let end = ContinuousClock.now + .seconds(20)
        while !ready(controller.model) {
            guard ContinuousClock.now < end else { return XCTFail("Timed out waiting for the results of \(query)") }
            try await Task.sleep(for: .milliseconds(5))
        }
        try await settle(controller, panel)
    }

    // MARK: Measuring

    /// The visible parts of every row, in window coordinates.
    private func parts(_ panel: NSPanel) -> [LaunchaRow.ID: [LaunchaRowPart: CGRect]] {
        var found: [LaunchaRow.ID: [LaunchaRowPart: CGRect]] = [:]
        func visit(_ view: NSView) {
            if let marker = view as? LaunchaRowMarkerView, !marker.isHiddenOrHasHiddenAncestor {
                XCTAssertNil(found[marker.rowID]?[marker.part], "\(marker.rowID) has two \(marker.part)")
                found[marker.rowID, default: [:]][marker.part] = marker.convert(marker.bounds, to: nil)
            }
            view.subviews.forEach(visit)
        }
        panel.contentView.map(visit)
        return found
    }

    private func assertEqual(_ a: CGRect?, _ b: CGRect?, _ message: String, line: UInt = #line) {
        guard let a, let b else { return XCTAssertEqual(a, b, message, line: line) }
        for (x, y) in [(a.minX, b.minX), (a.minY, b.minY), (a.width, b.width), (a.height, b.height)] {
            XCTAssertEqual(x, y, accuracy: 0.25, message, line: line)
        }
    }

    private func assertSearchHasFocus(_ panel: NSPanel, _ message: String, line: UInt = #line) {
        let editor = panel.firstResponder as? NSTextView
        XCTAssertEqual((editor?.delegate as? NSTextField)?.accessibilityLabel(), "Search apps and files", message, line: line)
    }

    /// The width of the hint's words at this scale, without the space between them.
    private func textWidth(_ action: LaunchaReturnAction, scale: CGFloat) -> CGFloat {
        let size = PickerMetrics.footerFontSize * scale
        return [(LaunchaReturnAction.keys, NSFont.Weight.medium), (action.title, .regular)].reduce(0) { width, text in
            width + (text.0 as NSString).size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: size, weight: text.1)]).width
        }
    }

    // MARK: Tests

    func testTheHintMovesWithTheSelectionAndNothingElseMoves() async throws {
        for scale in [CGFloat(0.8), 1, 2] {
            let (controller, panel) = try await launcha(scale: scale)
            let model = controller.model
            var columns: Set<CGFloat> = []
            var verbs: Set<LaunchaReturnAction.Verb> = []
            for (query, verb) in [("demo", LaunchaReturnAction.Verb.switchTo), ("poppa", .fire), ("2+2", .copy)] {
                // The rows that come later than the query: the windows.
                try await type(query, controller, panel) { $0.rows.contains { $0.kind.returnAction?.verb == verb } }
                let count = model.rows.count
                model.moveSelection(by: -count)
                try await settle(controller, panel)
                let first = parts(panel)
                XCTAssertEqual(Set(first.keys), Set(model.rows.map(\.id)), "scale \(scale), \(query)")
                for index in 0..<count {
                    if index > 0 { model.moveSelection(by: 1); try await settle(controller, panel) }
                    let selected = try XCTUnwrap(model.selectedRow)
                    let action = try XCTUnwrap(selected.kind.returnAction)
                    verbs.insert(action.verb)
                    let name = "scale \(scale), \(query), \(selected.name.prefix(20)) selected"
                    let now = parts(panel)
                    XCTAssertEqual(now.filter { $0.value[.hint] != nil }.map(\.key), [selected.id], name)
                    for row in model.rows {
                        let part = try XCTUnwrap(now[row.id], name)
                        let was = try XCTUnwrap(first[row.id], name)
                        for fixed in [LaunchaRowPart.row, .title, .shortcut] {
                            assertEqual(part[fixed], was[fixed], "\(name): \(fixed) of \(row.name.prefix(20)) moved")
                        }
                        let frame = try XCTUnwrap(part[.row]), title = try XCTUnwrap(part[.title]), column = try XCTUnwrap(part[.hintColumn])
                        XCTAssertEqual(frame.height, PickerMetrics.rowHeight * scale, accuracy: 0.25, name)
                        columns.insert(column.width.rounded())
                        XCTAssertEqual(column.maxX, frame.maxX - PickerMetrics.rowInset, accuracy: 0.5, "\(name): at the row's edge")
                        XCTAssertLessThan(title.maxX, column.minX, name)
                        if let shortcut = part[.shortcut] {
                            XCTAssertLessThan(title.maxX, shortcut.minX, name)
                            XCTAssertLessThan(shortcut.maxX, column.minX, name)
                        }
                        XCTAssertEqual(part[.shortcut] != nil, row.shortcutTarget.flatMap { controller.chrome.hotkeys[$0] } != nil, name)
                    }
                    let hint = try XCTUnwrap(now[selected.id]?[.hint], name)
                    let column = try XCTUnwrap(now[selected.id]?[.hintColumn])
                    let frame = try XCTUnwrap(now[selected.id]?[.row])
                    XCTAssertGreaterThanOrEqual(hint.width, textWidth(action, scale: scale), "\(name): the whole hint")
                    XCTAssertGreaterThanOrEqual(hint.height, PickerMetrics.footerFontSize * scale, name)
                    XCTAssertLessThan(hint.height, 2 * PickerMetrics.footerFontSize * scale, "\(name): one line")
                    XCTAssertTrue(column.insetBy(dx: -0.5, dy: -40).contains(hint), "\(name): \(hint) in \(column)")
                    XCTAssertTrue(frame.contains(hint), "\(name): \(hint) in \(frame)")
                    assertSearchHasFocus(panel, name)
                }
            }
            XCTAssertEqual(columns.count, 1, "scale \(scale): one reservation for every row: \(columns)")
            XCTAssertEqual(verbs, Set(LaunchaReturnAction.Verb.allCases))

            // Nothing found: no row and no hint is left.
            try await type("qqqzzz", controller, panel) { $0.rows.isEmpty }
            XCTAssertEqual(parts(panel).count, 0, "scale \(scale)")
            assertSearchHasFocus(panel, "no results, scale \(scale)")
            XCTAssertFalse(panel.isVisible)
            XCTAssertFalse(panel.isKeyWindow)
            controller.close()
        }
    }

    /// The text of every kind of row starts at the same place at any text size: their icon columns are equally wide.
    func testTheTextOfEveryKindOfRowStartsAtTheSamePlace() async throws {
        let apps = home.appendingPathComponent("Applications")
        let contents = apps.appendingPathComponent("Confetti Editor.app/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info = ["CFBundleName": "Confetti Editor", "CFBundleIdentifier": "io.bobuk.test.confetti", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        let sites = try LowkeySite.decode(Data(#"{"sites":[{"alias":"confetti","title":"Confetti Site","startURL":"https://confetti.example.test"}]}"#.utf8))
        let micro = """
            format: ting.microapp/2
            name: Confetti Counter
            icon: 🎉
            description: Counts nothing.
            input: none
            command: "true"
            output:
              to: [panel]
            """
        for scale in [CGFloat(1), 2] {
            let (controller, panel) = try await launcha(scale: scale, widgets: ["confetti-board"], sites: sites, apps: [apps],
                                                          micro: [("confetti-counter.yaml", micro)])
            try await type("confetti", controller, panel) { $0.rows.contains(where: \.isApp) }
            let rows = controller.model.rows
            let kinds: [(String, (LaunchaRow) -> Bool)] = [
                ("built-in action", { if case .builtin = $0.kind { true } else { false } }),
                ("widget", { if case .widget = $0.kind { true } else { false } }),
                ("lowkey site", \.isLowkeySite), ("app", \.isApp), ("emoji micro-app", { $0.microIcon == .glyph("🎉") })]
            let found = parts(panel)
            var measured: [(name: String, icon: CGRect, title: CGRect)] = []
            for (kind, matches) in kinds {
                let name = "scale \(scale), \(kind)"
                let row = try XCTUnwrap(rows.first(where: matches), name)
                let part = try XCTUnwrap(found[row.id], name)
                let icon = try XCTUnwrap(part[.icon], name), title = try XCTUnwrap(part[.title], name)
                XCTAssertTrue(try XCTUnwrap(part[.row], name).contains(icon), "\(name): the icon is inside its row")
                XCTAssertLessThan(icon.maxX, title.minX, "\(name): the icon ends before the text")
                XCTAssertEqual(part[.subtitle] != nil, !row.detail.isEmpty, name)
                if let subtitle = part[.subtitle] {
                    XCTAssertEqual(subtitle.minX, title.minX, accuracy: 0.25, "\(name): the subtitle is under its title")
                }
                measured.append((name, icon, title))
            }
            let app = try XCTUnwrap(measured.first { $0.name.hasSuffix(", app") })
            for row in measured {
                XCTAssertEqual(row.icon.width, app.icon.width, accuracy: 0.25, "\(row.name): the icon column is as wide as an app's")
                XCTAssertEqual(row.title.minX, app.title.minX, accuracy: 0.25, "\(row.name): the text starts where an app's does")
            }
            if let folder = ProcessInfo.processInfo.environment["BOBUKKIT_PREVIEW_DIR"] {
                try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
                try await Task.sleep(for: .milliseconds(500)) // The app's icon loads in the background.
                let content = try XCTUnwrap(panel.contentView)
                let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
                content.cacheDisplay(in: content.bounds, to: bitmap)
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                    .write(to: URL(fileURLWithPath: folder).appendingPathComponent("launcha-icon-column-\(Int(scale * 100)).png"))
            }
            XCTAssertFalse(panel.isVisible)
            controller.close()
        }
    }

    /// The rate and the lines of both sources, also marked as cached, fit in their row without a cut.
    func testAConversionShowsEverySourceInFull() async throws {
        let ids = ["90", "80", "518", "33285", "2710", "48543", "58", "54683", "2", "257", "2713", "1"]
        let coins = ids.map { #""\#($0)":{"id":"\#($0)","prices":{"USD":"47004.162631579"}}"# }.joined(separator: ",")
        let coinTable = #"{"data":{\#(coins)},"meta":{"synced_at":"2027-01-02T13:07:02Z"}}"#
        let table = #"[{"date":"2027-01-02","base":"USD","quote":"UAH","rate":42.356}]"#
        // Saved a day ago; now neither source answers.
        let saved = Date() - 86_400
        let currencyFile = home.appendingPathComponent("currencies.json"), coinFile = home.appendingPathComponent("coins.json")
        func answer(_ text: String) -> @Sendable (URLRequest) async throws -> (Data, URLResponse) {
            { (Data(text.utf8), HTTPURLResponse(url: $0.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!) }
        }
        _ = await CurrencyRateStore(file: currencyFile, now: { saved }, transport: answer(table)).updated()
        _ = await CoinRateStore(file: coinFile, now: { saved }, transport: answer(coinTable)).updated()
        for scale in [CGFloat(0.8), 1, 2] {
            let rates = ExchangeRateStores(
                currencies: CurrencyRateStore(file: currencyFile) { _ in throw URLError(.notConnectedToInternet) },
                coins: CoinRateStore(file: coinFile) { _ in throw URLError(.notConnectedToInternet) })
            let (controller, panel) = try await launcha(scale: scale, rates: rates)
            try await type("0.05 btc in uah", controller, panel) { $0.rows.first?.detail.components(separatedBy: "cached").count == 3 }
            let row = try XCTUnwrap(controller.model.rows.first)
            XCTAssertEqual(row.detailLines.count, 4)
            let part = try XCTUnwrap(parts(panel)[row.id])
            let frame = try XCTUnwrap(part[.row]), title = try XCTUnwrap(part[.title]), subtitle = try XCTUnwrap(part[.subtitle])
            XCTAssertEqual(frame.height, LaunchaRow.listHeight([row], previews: [:]) * scale, accuracy: 0.5, "scale \(scale)")
            XCTAssertTrue(frame.contains(title) && frame.contains(subtitle), "scale \(scale): \(title), \(subtitle) in \(frame)")
            let font = NSFont.systemFont(ofSize: 10.5 * scale)
            let natural = row.detailLines.map { (String($0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
            XCTAssertGreaterThanOrEqual(subtitle.width, natural - 1, "scale \(scale): no line is cut")
            if let folder = ProcessInfo.processInfo.environment["BOBUKKIT_PREVIEW_DIR"] {
                try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
                let content = try XCTUnwrap(panel.contentView)
                let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
                content.cacheDisplay(in: content.bounds, to: bitmap)
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                    .write(to: URL(fileURLWithPath: folder).appendingPathComponent("launcha-coin-\(Int(scale * 100)).png"))
            }
            controller.close()
        }
    }

    /// Two names that differ only in the middle look the same; two that differ at the end do not.
    func testALongNameIsCutInTheMiddle() async throws {
        func row(_ name: String, scale: CGFloat) async throws -> Data {
            let (controller, panel) = try await launcha(scale: scale, longName: name)
            let model = controller.model
            try await type("demo", controller, panel) { $0.rows.count == 6 }
            model.select(try XCTUnwrap(model.rows.first { $0.name == name }).id)
            try await settle(controller, panel)
            let title = try XCTUnwrap(parts(panel)[try XCTUnwrap(model.selectedRow).id]?[.title])
            let natural = (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13 * scale, weight: .medium)]).width
            XCTAssertLessThan(title.width, natural, "the name does not fit")
            let content = try XCTUnwrap(panel.contentView)
            // Whole points: the bitmap has the same pixels whatever the row's fraction.
            let area = content.convert(title, from: nil).integral
            let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: area))
            content.cacheDisplay(in: area, to: bitmap)
            controller.close()
            return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        }
        for scale in [CGFloat(0.8), 1, 2] {
            let name = Self.longName
            let base = try await row(name, scale: scale)
            let middle = try await row(name.replacingOccurrences(of: "cannot fit", with: "cannot sit"), scale: scale)
            let end = try await row(name.replacingOccurrences(of: "Omega", with: "Sigma"), scale: scale)
            XCTAssertEqual(base, middle, "scale \(scale): the middle is cut")
            XCTAssertNotEqual(base, end, "scale \(scale): the end stays")
        }
    }
}
