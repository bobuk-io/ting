import AppKit
import SwiftUI
import XCTest
import BobukUI
@testable import Ting

/// The Accessibility window with a fake permission check. The window is built but never shown,
/// and System Settings is never opened.
@MainActor
final class AccessibilityWindowTests: XCTestCase {
    private final class Permission {
        var trusted = false
        var posting = true
    }

    private func access(_ permission: Permission) -> AccessibilityAccess {
        AccessibilityAccess(check: { permission.trusted }, postingCheck: { permission.posting })
    }

    private func controller(_ permission: Permission, opened: @escaping (URL) -> Void = { _ in }) -> AccessibilityWindowController {
        _ = NSApplication.shared
        return AccessibilityWindowController(access: access(permission),
                                             appURL: URL(fileURLWithPath: "/System/Applications/Calculator.app"),
                                             openURL: opened, presentsWindow: false)
    }

    func testAccessReportsOnlyTheChangeToTrusted() {
        let permission = Permission()
        let access = access(permission)
        XCTAssertFalse(access.isTrusted)
        XCTAssertFalse(access.refresh())
        permission.trusted = true
        XCTAssertTrue(access.refresh())
        XCTAssertTrue(access.isTrusted)
        XCTAssertFalse(access.refresh(), "a second refresh is no change")
        permission.trusted = false
        XCTAssertFalse(access.refresh())
        XCTAssertFalse(access.isTrusted)
    }

    func testAccessFollowsTrustAndPostingSeparately() {
        let permission = Permission()
        var asked = 0
        let access = AccessibilityAccess(check: { permission.trusted }, postingCheck: { asked += 1; return permission.posting })
        XCTAssertEqual(access.state, .off)
        XCTAssertFalse(access.canPostEvents)
        XCTAssertEqual(asked, 0, "macOS may keep its first answer, so Ting does not ask before it is trusted")
        permission.trusted = true
        permission.posting = false
        XCTAssertTrue(access.refresh())
        XCTAssertEqual(access.state, .limited)
        permission.posting = true
        XCTAssertFalse(access.refresh(), "trust did not change")
        XCTAssertEqual(access.state, .on)
        permission.posting = false
        access.refresh()
        XCTAssertEqual(access.state, .limited)
        permission.trusted = false
        access.refresh()
        XCTAssertEqual(access.state, .off)
    }

    /// The texts of the Settings row and the window.
    func testLimitedAccessIsExplainedWithoutAPromise() {
        typealias State = AccessibilityAccess.State
        XCTAssertEqual([State.off, .limited, .on].map(\.status), ["Not allowed", "Limited", "Allowed"])
        XCTAssertEqual([State.off, .limited, .on].map(\.guideButton), ["Allow…", "How to Allow an App…", nil])
        XCTAssertEqual([State.off, .limited, .on].map(\.guideStatus), ["waiting for access", "limited access", "access on"])
        XCTAssertEqual(State.limited.note, "Ting may reach only the apps you chose in System Settings.")
        XCTAssertNil(State.off.note)
        XCTAssertNil(State.on.note)
        let limited = ([State.limited.guideTitle, State.limited.guideText] + State.limited.guideSteps).joined(separator: " ")
        for part in ["access is limited", "System & App Protection Override", "Choose Apps", "add the app that should get the text or keys",
                     "Ting cannot see which apps you chose or whether the keys arrived"] {
            XCTAssertTrue(limited.contains(part), part)
        }
    }

    func testLimitedAccessKeepsItsGuideReachable() async throws {
        let permission = Permission()
        permission.posting = false
        let window = controller(permission)
        var granted = 0
        window.onGranted = { granted += 1 }

        window.show()
        let setupHeight = try XCTUnwrap(window.window).frame.height
        permission.trusted = true
        window.poll()
        XCTAssertEqual(granted, 1)
        XCTAssertEqual(window.access.state, .limited)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertTrue(window.isOpen, "it stays to explain the limit")
        let expected = NSHostingView(rootView: AccessibilityGuideView(access: window.access, appURL: URL(fileURLWithPath: "/"), onOpenSettings: {}))
            .fittingSize.height
        let chrome = try XCTUnwrap(window.window as? ChromeWindow)
        XCTAssertEqual(chrome.body.frame.height, expected, accuracy: 1)
        XCTAssertNotEqual(chrome.frame.height, setupHeight)

        window.close()
        window.show()
        XCTAssertFalse(window.isOpen, "an action that failed for another reason does not ask for the permission")
        window.showGuide()
        XCTAssertTrue(window.isOpen, "Settings opens the guide")

        permission.posting = true
        window.poll()
        XCTAssertEqual(granted, 2)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertFalse(window.isOpen)
        window.showGuide()
        XCTAssertFalse(window.isOpen, "nothing to explain")
    }

    func testTheWindowOpensOnlyWithoutAccessAndClosesWhenAccessComes() async throws {
        let permission = Permission()
        var opened: [URL] = []
        let window = controller(permission) { opened.append($0) }
        var granted = 0
        window.onGranted = { granted += 1 }

        permission.trusted = true
        window.show()
        XCTAssertFalse(window.isOpen, "Ting has access: nothing to show")

        permission.trusted = false
        window.show()
        XCTAssertTrue(window.isOpen)
        window.openSettings()
        XCTAssertEqual(opened, [URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!])

        window.poll()
        XCTAssertEqual(granted, 0)
        permission.trusted = true
        window.poll()
        window.poll()
        XCTAssertEqual(granted, 1)
        XCTAssertTrue(window.access.isTrusted)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertFalse(window.isOpen, "the window closes by itself a moment after access came")
    }

    func testTheGuideFitsItsWidthAndTheIconIsADragSource() throws {
        for (trusted, posting) in [(false, false), (true, false), (true, true)] {
            let permission = Permission()
            permission.trusted = trusted
            permission.posting = posting
            let access = access(permission)
            let view = AccessibilityGuideView(access: access, appURL: URL(fileURLWithPath: "/System/Applications/Calculator.app"),
                                              onOpenSettings: {})
            let size = NSHostingView(rootView: view).fittingSize
            XCTAssertEqual(size.width, 460)
            XCTAssertTrue((300...600).contains(size.height), "\(access.state) \(size)")
        }

        let icon = AppIconDragView(url: URL(fileURLWithPath: "/System/Applications/Calculator.app"))
        XCTAssertFalse(icon.mouseDownCanMoveWindow)
        XCTAssertEqual(icon.toolTip, "Drag Ting into the Accessibility list")
    }
}
