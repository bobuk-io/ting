import AppKit
import BobukSystem
import BobukUI
import SwiftUI
import TingCore
import Vision
import XCTest
@testable import Ting

/// My Schedule as a person sees it: its real panel, never on a screen, with made-up events. The tests read
/// frames and texts from the accessibility tree and the picture itself, and save review pictures to
/// `TING_SCHEDWEEK_DIR` when it is set (design/schedweek, which git ignores).
@MainActor
final class SchedulePresentationTests: XCTestCase {
    private static let secret = "ORCHID"
    private static let secretTitle = "ORCHID merger talks"

    private var root: URL!
    private var savedConfig: String?
    private var suite = ""
    private var controller: ScheduleController!
    private var panel: SchedulePanel!
    private var service: FixtureSchedule!
    private var model: ScheduleModel { controller.model }
    private var restore: () -> Void = {}

    private actor FixtureSchedule: ScheduleServing {
        var events: [ScheduleEvent] = []
        var failure: String?
        func set(_ events: [ScheduleEvent]) { self.events = events }
        func fail(_ text: String?) { failure = text }

        func load(from start: Date, to end: Date, calendarIDs: [String]?, meetingHosts: [ScheduleMeetingHost]) async throws -> ScheduleData {
            if let failure { throw NSError(domain: "fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: failure]) }
            return ScheduleData(access: .fullAccess,
                                calendars: [ScheduleCalendarInfo(id: "work", title: "Demo Work", source: "Demo", colorHex: "579BFF")],
                                events: events.filter { $0.end > start && $0.start < end })
        }

        func requestAccess() async throws -> ScheduleAccess { .fullAccess }
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ting-schedule-view-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        savedConfig = ProcessInfo.processInfo.environment["TING_CONFIG"]
        setenv("TING_CONFIG", root.appendingPathComponent("config.json").path, 1)
        let (scale, save, appearance, theme) = (PanelTextScale.ting.value, PanelTextScale.save, NSApp.appearance, ThemeStore.ting.appearance)
        restore = {
            PanelTextScale.ting.value = scale
            PanelTextScale.save = save
            NSApp.appearance = appearance
            ThemeStore.ting.appearance = theme
        }
        PanelTextScale.save = { _ in }
        PanelTextScale.ting.value = 1
        suite = "ting.schedule.view.\(UUID().uuidString)"
        service = FixtureSchedule()
        controller = ScheduleController(model: ScheduleModel(service: service), presentsWindow: false, canOpenAppURL: { _ in false },
                                        openURL: { _ in false }, defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        panel = controller.makePanel()
        // SwiftUI builds its accessibility tree only for an assistive app; this asks for it in this process.
        exposeAccessibility(true)
    }

    override func tearDown() async throws {
        XCTAssertFalse(panel.isVisible)
        exposeAccessibility(false)
        controller.close()
        controller = nil
        panel.close()
        panel = nil
        restore()
        ScheduleFormat.calendar = .current
        UserDefaults.standard.removePersistentDomain(forName: suite)
        if let savedConfig { setenv("TING_CONFIG", savedConfig, 1) } else { unsetenv("TING_CONFIG") }
        try? FileManager.default.removeItem(at: root)
    }

    private func exposeAccessibility(_ on: Bool) {
        NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: on),
                                     with: "AXEnhancedUserInterface")
    }

    // MARK: Fixtures

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_GB")
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2
        return calendar
    }

    /// A day of June 2026; the 10th is a Wednesday.
    private func june(_ day: Int, _ hour: Double = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: day))!.addingTimeInterval(hour * 3_600)
    }

    private var now: Date { june(10, 10.5) }

    private func event(_ id: String, _ title: String, _ start: Date, hours: Double, color: String = "579BFF", rsvp: ScheduleRSVP? = nil,
                       allDay: Bool = false, busy: Bool = true, meets: Bool = false, location: String? = nil) -> ScheduleEvent {
        ScheduleEvent(id: id, calendarID: "work", calendarTitle: "Demo Work", calendarColorHex: color, title: title, location: location,
                      meeting: meets ? ScheduleMeetingLink(url: URL(string: "https://meet.google.com/\(id)")!, platform: .googleMeet) : nil,
                      start: start, end: start.addingTimeInterval(hours * 3_600), isAllDay: allDay, isBusy: busy, rsvp: rsvp,
                      isDeclined: rsvp == .declined)
    }

    /// An ordinary week around the secret meeting, which is the current one.
    private var ordinary: [ScheduleEvent] {
        [event("secret", Self.secretTitle, june(10, 10), hours: 1.5, color: "E0564F", rsvp: .accepted, meets: true,
               location: "ORCHID room, 4th floor"),
         event("standup", "Team standup", june(10, 9), hours: 0.5, rsvp: .accepted, meets: true),
         event("lunch", "Lunch with Demo Partner", june(10, 13), hours: 1, color: "62B36F", busy: false, location: "Demo Cafe, Main Street 1"),
         event("review", "Design review", june(10, 15), hours: 1, rsvp: .tentative, meets: true),
         event("invite", "Budget planning", june(11, 11), hours: 1, color: "B186F4", rsvp: .pending, meets: true),
         event("skip", "Vendor call", june(11, 14), hours: 1, rsvp: .declined),
         event("trip", "Demo conference", june(11), hours: 48, color: "62B36F", allDay: true),
         event("night", "Night deploy", june(9, 22), hours: 5, color: "D9A441"),
         event("early", "Interview", june(8, 9.5), hours: 1),
         event("friday", "Weekly demo", june(12, 16), hours: 1, color: "B186F4", rsvp: .accepted),
         event("other", "Release day", june(23, 12), hours: 2)]
    }

    private var dense: [ScheduleEvent] {
        (0..<8).map { event("dense\($0)", "Overlap \($0 + 1)", june(10, 11 + Double($0) * 0.1), hours: 1.5,
                            color: ["579BFF", "B186F4", "62B36F", "E0564F"][$0 % 4], rsvp: ScheduleRSVP.allCases[$0 % 4]) }
            + (0..<5).map { event("all\($0)", "All day \($0 + 1)", june(10), hours: 24, allDay: true) }
            + [event("long", "A very long title that no column can hold: quarterly planning with every demo team and guests", june(12, 11),
                     hours: 1, rsvp: .tentative, meets: true)]
    }

    // MARK: The panel

    /// Shows the fixture in a view at a size of the panel, as the controller places it.
    private func show(_ mode: ScheduleViewMode, _ events: [ScheduleEvent], scale: CGFloat = 1, minimum: Bool = false,
                      dark: Bool = true) async throws {
        ThemeStore.ting.appearance = dark ? .dark : .light
        NSApp.appearance = ThemeStore.ting.chromeAppearance
        PanelTextScale.ting.value = scale
        // A new panel for each picture: AppKit scrolled the last one.
        panel.close()
        panel = controller.makePanel()
        controller.place(panel, in: NSRect(x: 0, y: 0, width: 2_600, height: 1_400))
        if minimum {
            panel.setFrame(NSRect(origin: .zero, size: panel.minSize), display: false)
            model.maxCardWidth = panel.frame.width
        }
        await service.set(events)
        model.setOpen(true)
        // The same days may be loaded with other events.
        model.calendarStoreDidChange()
        await model.refresh(at: now, calendar: calendar)
        // Off the screen the first scroll view of a new panel can stay blank in a picture; coming from a view of
        // another kind makes a second one.
        controller.perform(.switchMode(mode == .week ? .day : .week))
        await settle()
        controller.perform(.switchMode(mode))
        controller.perform(.today)
        await model.loadBrowse()
        await settle()
    }

    /// Lets SwiftUI take the last change.
    private func settle() async {
        for _ in 0..<3 {
            panel.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private struct Node {
        let element: NSObject
        let role: String
        let texts: [String]
        /// In window points, from the bottom left.
        let frame: CGRect
        var isButton: Bool { role == "AXButton" }
        var label: String { texts.joined(separator: " | ") }
    }

    private func nodes() throws -> [Node] {
        var found: [Node] = []
        // SwiftUI's nodes answer the accessibility selectors without declaring the protocol.
        func value(_ element: NSObject, _ key: String) -> Any? {
            element.responds(to: NSSelectorFromString(key)) ? element.value(forKey: key) : nil
        }
        func visit(_ element: NSObject, depth: Int) {
            guard depth < 60 else { return }
            let keys = ["accessibilityLabel", "accessibilityTitle", "accessibilityValue", "accessibilityHelp", "accessibilityRoleDescription",
                        "accessibilityPlaceholderValue", "accessibilityIdentifier"]
            var texts = keys.compactMap { value(element, $0) as? String }
            if let view = element as? NSView, let tip = view.toolTip { texts.append(tip) }
            let frame = (value(element, "accessibilityFrame") as? NSValue).map { panel.convertFromScreen($0.rectValue) } ?? .zero
            found.append(Node(element: element, role: value(element, "accessibilityRole") as? String ?? "", texts: texts.filter { !$0.isEmpty },
                              frame: frame))
            for case let child as NSObject in value(element, "accessibilityChildren") as? [Any] ?? [] { visit(child, depth: depth + 1) }
        }
        visit(try XCTUnwrap(panel.contentView), depth: 0)
        XCTAssertGreaterThan(found.count, 20, "no accessibility tree")
        return found
    }

    private func button(_ text: String, in shown: [Node]? = nil, file: StaticString = #filePath, line: UInt = #line) throws -> Node {
        let all = try shown ?? nodes()
        return try XCTUnwrap(all.first { $0.isButton && $0.label.contains(text) },
                             "no button \(text): \(all.filter(\.isButton).map(\.label))", file: file, line: line)
    }

    private func pressH() async throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                                   characters: "h", charactersIgnoringModifiers: "h", isARepeat: false,
                                                   keyCode: try XCTUnwrap(KeyCodes.code(for: "h"))))
        XCTAssertTrue(panel.handleKey(event))
        await settle()
    }

    /// A part that is not drawn yet would hide a title from the check, so it is waited for and never accepted.
    private func picture() throws -> NSBitmapImageRep {
        for _ in 0..<40 {
            let bitmap = try drawing()
            let middle = bitmap.pixelsWide / 2
            let isDrawn = stride(from: 20, to: bitmap.pixelsHigh - 20, by: 8)
                .allSatisfy { (bitmap.colorAt(x: middle, y: $0)?.alphaComponent ?? 0) > 0.9 }
            if isDrawn { return bitmap }
            panel.contentView?.needsDisplay = true
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.025))
        }
        return try XCTUnwrap(nil as NSBitmapImageRep?, "a part of the panel stays blank in the picture")
    }

    private func drawing() throws -> NSBitmapImageRep {
        let content = try XCTUnwrap(panel.contentView)
        let size = content.bounds.size
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = size
        content.cacheDisplay(in: content.bounds, to: bitmap)
        return bitmap
    }

    @discardableResult
    private func save(_ name: String) throws -> NSBitmapImageRep {
        let bitmap = try picture()
        if let path = ProcessInfo.processInfo.environment["TING_SCHEDWEEK_DIR"] {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
        }
        return bitmap
    }

    /// The words in the picture itself, whatever the accessibility labels say.
    /// `quickly` is for the 365 dates of Year, which take the accurate reading many seconds.
    private func words(in bitmap: NSBitmapImageRep, quickly: Bool = false) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = quickly ? .fast : .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(cgImage: try XCTUnwrap(bitmap.cgImage)).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private func assertNoOverlap(_ nodes: [Node], file: StaticString = #filePath, line: UInt = #line) {
        for (index, one) in nodes.enumerated() {
            for other in nodes.dropFirst(index + 1) {
                let common = one.frame.intersection(other.frame)
                XCTAssertTrue(common.isNull || common.width < 0.6 || common.height < 0.6, "\(one.label) covers \(other.label)", file: file, line: line)
            }
        }
    }

    private static let tabs = ScheduleViewMode.allCases.map(\.title)

    private func assertTabs(in known: [Node]? = nil, file: StaticString = #filePath, line: UInt = #line) throws {
        let shown = try known ?? nodes()
        let controls = try Self.tabs.map { title in
            try XCTUnwrap(shown.first { $0.isButton && $0.texts.contains(title) }, "no tab \(title)", file: file, line: line)
        }
        let bounds = try XCTUnwrap(panel.contentView).bounds
        XCTAssertEqual(controls.map(\.frame.minX), controls.map(\.frame.minX).sorted(), file: file, line: line)
        for control in controls { XCTAssertTrue(bounds.contains(control.frame), "\(control.label) is cut off", file: file, line: line) }
        assertNoOverlap(controls, file: file, line: line)
    }

    // MARK: Hidden titles

    /// The secret title is in the panel before H, nowhere after it, and back after a second one.
    func testHiddenTitlesDisappearFromEveryOutputOfEveryView() async throws {
        for mode in ScheduleViewMode.allCases {
            try await show(mode, ordinary)
            controller.perform(mode == .month || mode == .year ? .enterPane : .showDetails)
            await model.loadBrowse()
            await settle()
            XCTAssertFalse(model.browser.eventsHidden, "titles start visible")
            XCTAssertTrue(try nodes().flatMap(\.texts).contains { $0.contains(Self.secret) }, "\(mode)")
            let details = try save("\(mode.title.lowercased())-details")
            // The place is on the block in the grid too, not only in the pane.
            if mode == .day {
                let place = try nodes().filter { $0.label.contains(Self.secret) && $0.label.contains("4th floor") }
                XCTAssertFalse(place.isEmpty, "the place on the block")
                XCTAssertGreaterThan(try words(in: details).components(separatedBy: "floor").count, 2, "drawn on the block and in the pane")
            }

            try await pressH()
            let texts = try nodes().flatMap(\.texts)
            XCTAssertEqual(texts.filter { $0.contains(Self.secret) || $0.contains("Demo Work") }, [], "\(mode)")
            let hidden = try words(in: save("\(mode.title.lowercased())-hidden"), quickly: mode == .year)
            for name in [Self.secret, "standup", "Budget", "conference", "Design review"] {
                XCTAssertFalse(hidden.contains(name), "\(mode): \(name) in \(hidden)")
            }
            try await pressH()
            controller.perform(.today)
            await settle()
        }
    }

    func testErrorsHideTheTitleToo() async throws {
        try await show(.schedule, ordinary)
        await service.fail("Could not read \(Self.secretTitle)")
        await model.refresh(at: now, calendar: calendar)
        await settle()
        XCTAssertTrue(try nodes().contains { $0.label.contains("Could not read \(Self.secretTitle)") })
        try await pressH()
        XCTAssertFalse(try nodes().contains { $0.label.contains(Self.secret) })
        XCTAssertTrue(try button("Try Again").frame.width > 0)
        try await pressH()
    }

    // MARK: Layout

    func testFiveDaysAndDenseOverlapsRender() async throws {
        try await show(.week, dense)
        try save("week-dense")
        try assertTabs()
        try await show(.day, ordinary)
        for _ in 0..<4 { controller.perform(.changeDayCount(1)) }
        await model.loadBrowse()
        await settle()
        XCTAssertEqual(model.browser.gridDays.count, 5)
        try save("day-five")
        for _ in 0..<4 { controller.perform(.changeDayCount(-1)) }
    }

    func testEveryViewRendersInLightAndDarkAtMinimumSizeAndWithLargeText() async throws {
        for mode in ScheduleViewMode.allCases {
            for (name, scale, minimum, dark) in [("light", CGFloat(1), false, false), ("dark", 1, false, true), ("minimum", 1, true, true),
                                                 ("large-text", 2, false, false), ("large-text-minimum", 2, true, true)] {
                try await show(mode, ordinary, scale: scale, minimum: minimum, dark: dark)
                let size = panel.frame.size
                XCTAssertEqual(size.width, 600 * scale)
                if minimum { XCTAssertEqual(size.height, 520) }
                let shown = try nodes()
                try assertTabs(in: shown)
                // The footer is inside the card.
                for label in ["open", "details", "join", "today", "hide titles"] where !(label == "join" && (mode == .month || mode == .year)) {
                    XCTAssertGreaterThan(try button(label, in: shown).frame.minY, 10, "\(mode) \(name) \(label)")
                }
                let bitmap = try save("\(mode.title.lowercased())-\(name)")
                // The card is really drawn, in the theme's own lightness.
                let corner = try XCTUnwrap(bitmap.colorAt(x: 14, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB))
                XCTAssertEqual(corner.brightnessComponent < 0.5, dark, "\(mode) \(name)")
            }
        }
    }
}
