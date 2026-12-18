import AppKit
import BobukUI
import SwiftUI
import XCTest
@testable import Ting

final class OpenAIChatTranscriptTests: XCTestCase {
    @MainActor
    func testLongAPIReplyScrollsInItsOwnViewportAboveComposer() throws {
        _ = NSApplication.shared
        let suite = "io.bobuk.ting.tests.transcript." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let theme = ThemeStore(defaults: defaults, keys: ThemeStore.tingKeys,
                               defaultAppearance: .dark, defaultPreset: .amber, appliesToApplication: false)
        let reply = (1...35).map {
            "## Section \($0)\n\nExample Markdown with a long wrapping line in a narrow Chatta window.\n\n```\nconfig.json\n```"
        }.joined(separator: "\n\n")
        let host = NSHostingView(rootView: VStack(spacing: 0) {
            OpenAIChatTranscript(messages: [.init(role: .assistant, content: reply)], prompt: nil,
                                 partialReply: "", tokens: theme.tokens, scale: 1)
            Color.clear.frame(height: 60)
        })
        host.sizingOptions = []
        let frame = NSRect(x: 0, y: 0, width: 420, height: 360)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        let scroll = try XCTUnwrap(scrollView(in: host))
        let document = try XCTUnwrap(scroll.documentView)
        XCTAssertLessThanOrEqual(scroll.frame.height, host.bounds.height - 59)
        let clip = scroll.contentView
        let bottom = document.bounds.maxY - clip.bounds.height
        XCTAssertGreaterThan(bottom, 1000)
        clip.scroll(to: NSPoint(x: 0, y: bottom))
        scroll.reflectScrolledClipView(clip)
        XCTAssertEqual(clip.bounds.maxY, document.bounds.maxY, accuracy: 2)
        clip.scroll(to: NSPoint(x: 0, y: document.bounds.minY))
        scroll.reflectScrolledClipView(clip)
        XCTAssertEqual(clip.bounds.minY, document.bounds.minY, accuracy: 2)
    }

    @MainActor
    private func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap { self.scrollView(in: $0) }.first
    }
}
