import AppKit
import BobukUI
import Darwin
import TingCore
import XCTest
@testable import Ting

/// Speed on 10,000 lines, and memory. Each test prints what it measured. The limits are far above that, so only
/// a real slowdown or leak fails, not a busy Mac or a debug build.
///
/// The two benchmarks take seconds, so they are skipped unless asked for:
/// `TING_SCRATCHPAD_PERFORMANCE=1 swift test --filter ScratchpadPerformanceTests`
@MainActor
final class ScratchpadPerformanceTests: XCTestCase {
    private var url: URL!

    override func setUp() async throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("scratchpad-\(UUID().uuidString).md")
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: url) }

    /// First in each benchmark, before it makes any data.
    private func skipUnlessAskedFor() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TING_SCRATCHPAD_PERFORMANCE"] == "1",
                          "A benchmark; set TING_SCRATCHPAD_PERFORMANCE=1 to run it")
    }

    /// One frame at 60 Hz: a key that takes longer can be felt.
    private static let frame = 16.0

    private func opened(_ text: String) throws -> (ScratchpadController, ScratchpadTextView) {
        try Data(text.utf8).write(to: url)
        let theme = ThemeStore(defaults: UserDefaults(suiteName: "io.bobuk.ting.tests." + UUID().uuidString)!, appliesToApplication: false)
        let pad = ScratchpadController(url: url, theme: theme, presentsWindow: false)
        var settings = ScratchpadSettings()
        settings.listIndents = true
        pad.configure(settings)
        pad.open()
        return (pad, try XCTUnwrap(pad.page?.textView))
    }

    /// The median in milliseconds has to stay below `limit`.
    private func measure(_ name: String, times: Int = 30, below limit: Double, _ action: () -> Void) {
        var values: [Double] = []
        for _ in 0..<times {
            autoreleasepool {
                let start = DispatchTime.now().uptimeNanoseconds
                action()
                values.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
            }
        }
        values.sort()
        let median = values[times / 2]
        print(String(format: "PERF %@: median %.2f ms, max %.2f ms", name, median, values[times - 1]))
        XCTAssertLessThan(median, limit, name)
    }

    /// Physical memory of this process in MB, as Activity Monitor shows it.
    private func memory() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Double(info.phys_footprint) / 1_048_576
    }

    private func runLoop(_ seconds: Double) { RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds)) }

    func testKeysStayFastInALongList() throws {
        try skipUnlessAskedFor()
        let line = ". an item with some more words in it, about as long as notes are"
        let text = (0..<10_000).map { "    \($0 % 998 + 1)" + line }.joined(separator: "\n") + "\n  1. last"
        let (pad, view) = try opened(text)
        func insert(_ text: String) { view.insertText(text, replacementRange: view.selectedRange()); view.layoutSubtreeIfNeeded() }
        for place in ["top", "end"] {
            let now = view.string as NSString
            view.setSelectedRange(NSRange(location: place == "top" ? now.range(of: "\n").location : now.length, length: 0))
            measure("type at the \(place)", below: Self.frame) { insert("a") }
            measure("return and delete at the \(place)", below: 2 * Self.frame) { view.insertNewline(nil); view.deleteBackward(nil); view.deleteBackward(nil) }
            insert("x")
            // The last item has no item around it, so both look through the whole list above it.
            measure("tab and backtab at the \(place)", below: place == "end" ? 500 : 2 * Self.frame) { view.insertTab(nil); view.insertBacktab(nil) }
        }
        measure("save", times: 5, below: 200) { pad.file.edit(view.string + UUID().uuidString); pad.file.flush() }
        var settings = ScratchpadSettings()
        settings.listIndents = true
        measure("text size", times: 5, below: 2000) { settings.fontSize += 1; pad.configure(settings) }
        pad.close()
        measure("open", times: 1, below: 2000) { _ = try? opened(text) }
    }

    func testMemoryStaysTheSame() throws {
        try skipUnlessAskedFor()
        let text = (1...200).map { "\($0). item with words" }.joined(separator: "\n")
        let (pad, view) = try opened(text)
        func cycles(_ count: Int) { for _ in 0..<count { autoreleasepool { pad.open(); runLoop(0.001); pad.close() } } }
        cycles(20)
        var before = memory()
        cycles(200)
        print(String(format: "PERF memory: %+.1f MB after 200 times open and close, of %.1f MB", memory() - before, before))
        XCTAssertLessThan(memory() - before, 10)

        pad.open()
        func keys(_ count: Int) {
            for index in 0..<count {
                autoreleasepool {
                    switch index % 10 {
                    case 0: view.insertNewline(nil)
                    case 1: view.insertTab(nil)
                    case 5: view.insertBacktab(nil)
                    default: view.insertText("a", replacementRange: view.selectedRange())
                    }
                    if index % 50 == 0 { runLoop(0.001) }
                }
            }
        }
        view.setSelectedRange(NSRange(location: 7, length: 0))
        keys(500)
        before = memory()
        keys(5000)
        print(String(format: "PERF memory: %+.1f MB after 5000 keys", memory() - before))
        XCTAssertLessThan(memory() - before, 50)
        pad.close()
    }

    func testAClosedScratchpadIsFreed() throws {
        weak var pad: ScratchpadController?
        weak var page: ScratchpadView?
        try autoreleasepool {
            let (controller, view) = try opened("1. a")
            view.setSelectedRange(NSRange(location: 4, length: 0))
            view.insertNewline(nil)
            runLoop(0.05)
            controller.close()
            pad = controller
            page = controller.page
        }
        for _ in 0..<100 where pad != nil || page != nil { runLoop(0.02) }
        XCTAssertNil(pad)
        XCTAssertNil(page)
    }
}
