import AppKit
import BobukTestSupport
import TingCore
import XCTest
import BobukUI
@testable import Ting

/// The "+" menu and the "Ting window" picker of Settings › Bindings, read from their real AppKit menus.
/// The window is never shown, no menu opens and no hotkey is registered.
@MainActor
final class BindingChoicesMenuTests: XCTestCase {
    func testPlusMenuAndPickerShowTheSameActionsWithTheSameIcons() async throws {
        _ = NSApplication.shared
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let file = try temp.file("config.json")
        try Data(#"{"items":[{"key":"l","label":"My translator","open":"lingva"}]}"#.utf8).write(to: file)
        let model = AppModel(presentsWindows: false, store: ConfigStore(url: file))
        model.reload()
        XCTAssertEqual(model.config.items, [.open("l", "My translator", .lingva)])

        // macOS 27 draws a bordered menu picker without an `NSPopUpButton`, so there is no menu to read. A
        // borderless one still has it, with the same items: the style is only for this test.
        let hosting = ChromeWindow.hosting(SettingsRoot(page: .bindings).environment(model).buttonStyle(.borderless))
        let window = SettingsWindow.make(contentSize: NSSize(width: 1040, height: 600))
        window.isReleasedWhenClosed = false
        window.setContent(hosting)
        defer { window.close() }

        let titles = BuiltinAction.bindingChoices.map(\.title)
        var menus: [[NSMenuItem]] = []
        // The limit only bounds a failure: a busy machine lays the page out slowly.
        let deadline = Date().addingTimeInterval(20)
        while menus.count < 2, Date() < deadline {
            hosting.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
            menus = popUps(in: hosting).compactMap { button in
                let items = filledMenu(of: button).filter { titles.contains($0.title) }
                return items.isEmpty ? nil : items
            }
        }
        XCTAssertEqual(menus.count, 2, "expected the + menu and one picker")
        for items in menus { XCTAssertEqual(items.map(\.title), titles) }
        for (plus, picker) in zip(try XCTUnwrap(menus.first), try XCTUnwrap(menus.last)) {
            let icon = try XCTUnwrap(plus.image, "\(plus.title) has no icon in one menu")
            let other = try XCTUnwrap(picker.image, "\(picker.title) has no icon in one menu")
            XCTAssertEqual(icon.size, other.size, plus.title)
            XCTAssertEqual(icon.tiffRepresentation, other.tiffRepresentation, plus.title)
        }
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(model.config.items, [.open("l", "My translator", .lingva)], "showing the page changes no binding")
    }

    /// SwiftUI fills a `Menu` only when its button is about to open it; this asks for the same without opening it.
    private func filledMenu(of button: NSPopUpButton) -> [NSMenuItem] {
        guard let menu = button.menu, let cell = button.cell else { return [] }
        let willShow = NSSelectorFromString("popUpButtonCell:willShowMenu:")
        if menu.items.isEmpty, let owner = menu.delegate as? NSObject, owner.responds(to: willShow) {
            owner.perform(willShow, with: cell, with: menu)
        }
        return menu.items
    }

    private func popUps(in view: NSView) -> [NSPopUpButton] {
        ((view as? NSPopUpButton).map { [$0] } ?? []) + view.subviews.flatMap { popUps(in: $0) }
    }
}
