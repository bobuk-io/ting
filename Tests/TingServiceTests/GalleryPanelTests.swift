import AppKit
import SwiftUI
import XCTest
import TingCore
@testable import Ting

/// The App Gallery panel over the repository's own catalog; no test uses the network.
@MainActor
final class GalleryPanelTests: XCTestCase {
    private static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/micro-apps/gallery", isDirectory: true)

    private static let local = GalleryClient(
        index: { try MicroAppGallery.decode(Data(contentsOf: folder.appendingPathComponent("catalog.json"))) },
        review: { listing, limit in
            try .init(listing: listing, data: Data(contentsOf: folder.appendingPathComponent(listing.fileName)), maxTimeLimit: limit)
        })

    private func appModel(_ client: GalleryClient? = nil) throws -> AppModel {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ting-gallery-panel-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return AppModel(presentsWindows: false, store: ConfigStore(url: dir.appendingPathComponent("config.json")),
                        hotkeys: HotkeyService(register: { _, _ in .active }), galleryClient: client ?? Self.local)
    }

    private func wait(_ message: String, until condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(3)
        while !condition() {
            guard ContinuousClock.now < end else { return XCTFail("Timed out waiting for \(message)") }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                       context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: code))
    }

    func testReturnInstallsAndThenRuns() async throws {
        let model = try appModel()
        model.openGallery()
        let gallery = model.gallery
        try await wait("the catalog") { gallery.state.gallery != nil }
        gallery.state.query = "count words"
        let listing = try XCTUnwrap(gallery.state.selected)
        XCTAssertEqual(listing.id, "count-text")
        XCTAssertEqual(gallery.status(listing), .available)

        await gallery.submit()?.value
        XCTAssertNil(gallery.state.installErrors[listing.id])
        XCTAssertEqual(gallery.status(listing), .installed)
        XCTAssertTrue(gallery.isOpen, "the panel stays for the next one")
        XCTAssertEqual(model.microApps.map(\.file), ["count-text.yaml"])

        // Return on an installed one closes the panel and starts it.
        var ran: [String] = []
        gallery.onRun = { ran.append($0.id) }
        gallery.submit()
        XCTAssertFalse(gallery.isOpen)
        XCTAssertEqual(ran, [listing.id])
    }

    func testAnAppForANewerTingIsNotInstalled() async throws {
        var asked = false
        var client = Self.local
        client.review = { _, _ in asked = true; throw URLError(.badURL) }
        let gallery = GalleryController(client: client, tingVersion: "0.8.0", presentsWindow: false)
        gallery.open()
        try await wait("the catalog") { gallery.state.gallery != nil }
        gallery.state.query = "kill-process"
        XCTAssertEqual(gallery.status(try XCTUnwrap(gallery.state.selected)), .needs("0.9.1"))
        XCTAssertNil(gallery.submit())
        XCTAssertFalse(asked)
    }

    func testReturnRetriesAFailedCatalogAndAFailedInstallSaysWhy() async throws {
        var online = false
        var client = Self.local
        client.index = { if online { return try await Self.local.index() }; throw URLError(.notConnectedToInternet) }
        client.review = { _, _ in throw MicroAppGallery.Problem.hashMismatch }
        let gallery = GalleryController(client: client, tingVersion: "9.0.0", presentsWindow: false)
        gallery.open()
        try await wait("the error") { gallery.state.loadError != nil }
        online = true
        await gallery.submit()?.value
        XCTAssertNil(gallery.state.loadError)
        let listing = try XCTUnwrap(gallery.state.selected)
        await gallery.submit()?.value
        XCTAssertTrue(gallery.state.installErrors[listing.id]?.contains("does not match") == true)
        XCTAssertEqual(gallery.status(listing), .available)
    }

    func testClosingStopsADownloadBeforeItIsInstalled() async throws {
        var client = Self.local
        client.review = { listing, limit in
            try? await Task.sleep(for: .seconds(5))
            return try await Self.local.review(listing, limit)
        }
        let gallery = GalleryController(client: client, tingVersion: "9.0.0", presentsWindow: false)
        var installed = 0
        gallery.onInstall = { _ in installed += 1 }
        gallery.open()
        try await wait("the catalog") { gallery.state.gallery != nil }
        let task = try XCTUnwrap(gallery.submit())
        gallery.close()
        await task.value
        XCTAssertEqual(installed, 0)
        XCTAssertNil(gallery.state.installing)
    }

    func testKeysMoveInstallAndShowTheCode() async throws {
        let gallery = GalleryController(client: Self.local, tingVersion: "9.0.0", presentsWindow: false)
        var opened: URL?
        gallery.onOpenURL = { opened = $0 }
        gallery.open()
        try await wait("the catalog") { gallery.state.gallery != nil }
        let panel = gallery.makePanel()
        panel.sendEvent(try key(125))
        XCTAssertEqual(gallery.state.selection, 1)
        let listing = try XCTUnwrap(gallery.state.selected)
        XCTAssertTrue(panel.performKeyEquivalent(with: try key(36, .command)))
        XCTAssertEqual(opened?.absoluteString,
                       "https://github.com/bobuk-io/ting/tree/v9.0.0/docs/micro-apps/gallery/\(listing.fileName)")
        XCTAssertFalse(gallery.isOpen)
    }

    func testLaunchaFindsTheGalleryAndOpensIt() async throws {
        let model = try appModel()
        model.start()
        model.openLauncha()
        model.launchaModel.query = "app gallery"
        try await wait("the row") { model.launchaModel.rows.first?.kind == .builtin(.gallery) }
        await model.launchaModel.activateSelection()
        XCTAssertTrue(model.gallery.isOpen)
        XCTAssertFalse(model.launcha.isOpen)
        model.openWindowSwitch()
        XCTAssertFalse(model.gallery.isOpen, "one launcher at a time")
        model.windowSwitch.close()
    }

    func testCatalogIconsMatchTheFiles() throws {
        let gallery = try MicroAppGallery.decode(Data(contentsOf: Self.folder.appendingPathComponent("catalog.json")))
        for listing in gallery.listings {
            let yaml = try String(contentsOf: Self.folder.appendingPathComponent(listing.fileName), encoding: .utf8)
            let app = try MicroAppChecker.check(yaml, fileName: listing.fileName).get()
            XCTAssertEqual(listing.icon.flatMap(MicroIcon.init), app.icon, listing.id)
        }
    }

    // MARK: Authors

    private struct Shown: Equatable { let role: String, text: String }

    private static let bylines = ["by @Disconnecter", "by [Jane](https://example.com) **Doe**"]

    /// Three made-up listings: a handle, a name that looks like Markdown, and none.
    private func authorsClient(onReview: @escaping () -> Void) throws -> GalleryClient {
        let rows = [("swap-letters", "Swap Letters", "@Disconnecter"), ("sort-names", "Sort Names", "[Jane](https://example.com) **Doe**"),
                    ("plain-tool", "Plain Tool", nil)].map { id, title, author in
            var row = ["id": id, "title": title, "description": "Example.", "dataAccess": "None.", "requirements": "None.",
                       "minimumTingVersion": "0.7.28", "sha256": String(repeating: "a", count: 64)]
            row["author"] = author
            return row
        }
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "listings": rows])
        return GalleryClient(index: { try MicroAppGallery.decode(data) },
                             review: { _, _ in onReview(); throw URLError(.badURL) })
    }

    /// A window that is never on screen. SwiftUI builds its accessibility tree only for an assistive
    /// app; this asks for it in this process, without the system's Accessibility permission.
    private func offscreen(_ view: some View, width: CGFloat, height: CGFloat) -> NSWindow {
        func expose(_ on: Bool) {
            NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: on),
                                         with: "AXEnhancedUserInterface")
        }
        expose(true)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = NSHostingView(rootView: view.environment(\.colorScheme, .light)
            .background(Color(nsColor: .windowBackgroundColor)))
        addTeardownBlock { @MainActor in
            XCTAssertFalse(window.isVisible)
            window.close()
            expose(false)
        }
        return window
    }

    private func shown(in window: NSWindow) -> [Shown] {
        var found: [Shown] = []
        // SwiftUI's nodes answer the accessibility selectors without declaring the protocol.
        func value(_ element: NSObject, _ key: String) -> Any? {
            element.responds(to: NSSelectorFromString(key)) ? element.value(forKey: key) : nil
        }
        func visit(_ element: NSObject, depth: Int) {
            guard depth < 60 else { return }
            for key in ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"] {
                if let text = value(element, key) as? String, !text.isEmpty {
                    found.append(Shown(role: value(element, "accessibilityRole") as? String ?? "", text: text))
                }
            }
            for case let child as NSObject in value(element, "accessibilityChildren") as? [Any] ?? [] { visit(child, depth: depth + 1) }
        }
        window.contentView?.layoutSubtreeIfNeeded()
        window.contentView?.displayIfNeeded()
        if let content = window.contentView { visit(content, depth: 0) }
        return found
    }

    /// Every text with "by ", except the line "Curated by Ting." of the Settings gallery.
    private func bylines(in window: NSWindow) -> [Shown] {
        shown(in: window).filter { $0.text.contains("by ") && $0.text != "Curated by Ting." }
    }

    /// `BOBUKKIT_PREVIEW_DIR` gets a picture of each view.
    private func picture(_ window: NSWindow, _ name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["BOBUKKIT_PREVIEW_DIR"], let content = window.contentView else { return }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
    }

    func testThePanelShowsTheAuthorOfTheSelectedListingFromTheCatalogAlone() async throws {
        var reviews = 0
        let gallery = GalleryController(client: try authorsClient { reviews += 1 }, tingVersion: "9.0.0", presentsWindow: false)
        gallery.open()
        try await wait("the catalog") { gallery.state.gallery != nil }
        let window = offscreen(GalleryCard(controller: gallery, state: gallery.state), width: 780, height: 520)
        for (index, byline) in Self.bylines.enumerated() {
            gallery.state.selection = index
            // Literal text with no action: neither a link nor a button.
            try await wait(byline) { self.bylines(in: window) == [Shown(role: "AXStaticText", text: byline)] }
            try picture(window, "panel-author-\(index + 1)")
        }
        gallery.state.selection = 2
        try await wait("no byline") { self.bylines(in: window).isEmpty }
        XCTAssertTrue(shown(in: window).contains { $0.text.contains("Plain Tool") })
        try picture(window, "panel-no-author")

        gallery.state.query = "disconnecter"
        XCTAssertEqual(gallery.state.rows.map(\.id), ["swap-letters"])
        try await wait("the found author") { self.bylines(in: window).map(\.text) == [Self.bylines[0]] }
        XCTAssertEqual(reviews, 0, "browsing and searching download no YAML")
    }

    func testSettingsGalleryShowsAuthorsFromTheCatalogAlone() async throws {
        var reviews = 0
        let view = MicroAppGalleryView(tingVersion: "9.0.0", client: try authorsClient { reviews += 1 })
        let window = offscreen(view.environment(try appModel()), width: 560, height: 520)
        // The third listing has no byline; the others are literal text, neither a link nor a button.
        try await wait("the bylines") { self.bylines(in: window) == Self.bylines.map { Shown(role: "AXStaticText", text: $0) } }
        XCTAssertTrue(shown(in: window).contains { $0.text == "Plain Tool" })
        try picture(window, "settings-authors")

        func searchField(in view: NSView?) -> NSSearchField? {
            (view as? NSSearchField) ?? view?.subviews.lazy.compactMap { searchField(in: $0) }.first
        }
        let field = try XCTUnwrap(searchField(in: window.contentView))
        func search(_ text: String) {
            field.stringValue = text
            field.sendAction(field.action, to: field.target)
        }
        search("disconnecter")
        try await wait("the found author") { self.bylines(in: window).map(\.text) == [Self.bylines[0]] }
        XCTAssertFalse(shown(in: window).contains { $0.text == "Plain Tool" || $0.text == "Sort Names" })
        search("plain")
        try await wait("the listing without an author") { self.shown(in: window).contains { $0.text == "Plain Tool" } }
        XCTAssertEqual(bylines(in: window), [])
        XCTAssertEqual(reviews, 0, "browsing and searching download no YAML")
    }

    /// `TING_GALLERY_PANEL_IMAGE=/path.png` writes a picture of the panel for a look by eye.
    func testRenderPanelOffscreen() async throws {
        guard let output = ProcessInfo.processInfo.environment["TING_GALLERY_PANEL_IMAGE"] else { return }
        _ = NSApplication.shared
        let gallery = GalleryController(client: Self.local, tingVersion: "0.9.0", presentsWindow: false)
        gallery.isLocal = { ["count-text", "kill-process"].contains($0.id) }
        gallery.open()
        try await wait("the catalog") { gallery.state.gallery != nil }
        gallery.state.selection = gallery.state.rows.count - 2
        for scheme in [ColorScheme.light, .dark] {
            let hosting = NSHostingView(rootView: GalleryCard(controller: gallery, state: gallery.state).environment(\.colorScheme, scheme))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 520), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            let bitmap = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: output.replacingOccurrences(of: ".png", with: scheme == .dark ? "-dark.png" : "-light.png")))
            window.close()
        }
    }
}
