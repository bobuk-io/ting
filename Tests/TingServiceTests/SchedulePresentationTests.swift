import AppKit
import BobukSystem
import BobukUI
import SwiftUI
import TingCore
import Vision
import XCTest
@testable import Ting

/// My Schedule as a person sees it: its real panel, never on a screen, with made-up events. The tests read
/// frames and texts from the accessibility tree and the picture itself, and save review pictures, each with its
/// accessibility texts, to `TING_SCHEDWEEK_DIR` when it is set (a folder in design/, which git ignores).
@MainActor
final class SchedulePresentationTests: XCTestCase {
    private static let secret = "ORCHID"
    private static let secretTitle = "ORCHID merger talks"
    /// Everything the fixture's calendar knows of its events, in no text and no picture with H: titles, the place, the
    /// calendar, people, notes, the meeting's service and links.
    private static let markers = ["ORCHID", "VELVETKEY", "QUUXBY", "ZEPHYRCAL", "Demo Work", "Google Meet", "meet.google", "example.invalid",
                                  "standup", "Lunch", "Budget", "conference", "Design review", "Night deploy", "Interview", "Accepted",
                                  "Tentative", "Not answered", "Declined", "organiser"]
    private static let hint = "Titles hidden. Press H to show them."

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
        var summaryFailure: String?
        private(set) var extrasReads: [String] = []
        func set(_ events: [ScheduleEvent]) { self.events = events }
        func fail(_ text: String?) { failure = text }
        /// Only the longer reads of an arrow that looks past the loaded days.
        func failSummaries(_ text: String?) { summaryFailure = text }
        func clearReads() { extrasReads = [] }

        func loadSummary(from start: Date, to end: Date, calendarIDs: [String]?) async throws -> ScheduleData {
            if let summaryFailure { throw NSError(domain: "fixture", code: 2, userInfo: [NSLocalizedDescriptionKey: summaryFailure]) }
            return try await load(from: start, to: end, calendarIDs: calendarIDs, meetingHosts: [])
        }

        func extras(for event: ScheduleEvent) async -> ScheduleEventExtras? {
            extrasReads.append(event.id)
            return ScheduleEventExtras(people: [.init(name: "QUUXBY Zebulon", reply: .accepted, isOrganiser: true),
                                                .init(name: "Guest QUUXBY", reply: .noAnswer)],
                                       notes: "VELVETKEY agenda https://example.invalid/VELVETKEY")
        }

        func load(from start: Date, to end: Date, calendarIDs: [String]?, meetingHosts: [ScheduleMeetingHost]) async throws -> ScheduleData {
            if let failure { throw NSError(domain: "fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: failure]) }
            return ScheduleData(access: .fullAccess,
                                calendars: [ScheduleCalendarInfo(id: "work", title: "Demo Work", source: "ZEPHYRCAL", colorHex: "579BFF")],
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
        // another kind makes a second one. Day and Week share theirs.
        controller.perform(.switchMode(mode == .month ? .week : .month))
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

    private func press(_ keyCode: UInt16, _ characters: String) async throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                                   characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
                                                   keyCode: keyCode))
        XCTAssertTrue(panel.handleKey(event))
        await settle()
    }

    private func pressH() async throws { try await press(try XCTUnwrap(KeyCodes.code(for: "h")), "h") }

    private func waitUntil(_ what: String, file: StaticString = #filePath, line: UInt = #line, _ done: () -> Bool) async {
        for _ in 0..<300 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(done(), "timed out: \(what)", file: file, line: line)
        await settle()
    }

    /// The details of the secret event in any view: in Month and Year from the day's list.
    private func openSecretDetails(_ mode: ScheduleViewMode) async {
        controller.perform(mode == .month || mode == .year ? .enterPane : .showDetails)
        await model.loadBrowse()
        // Year leaves out nothing timed: the night's event is the day's first.
        controller.model.mode == .schedule ? model.select(secretRow()) : model.browser.focus("secret")
        await waitUntil("people and notes in \(mode)") { model.openExtras?.eventID == "secret" }
    }

    private func secretRow() -> String {
        model.navigableRows.first { $0.event.id == "secret" }?.id ?? ""
    }

    /// Nothing of the calendar in any text of the panel (labels, values, help, tooltips) nor in its picture, and the way
    /// back in both. Saves the picture and the texts.
    private func assertHidden(_ name: String, words expected: [String] = [], file: StaticString = #filePath, line: UInt = #line) throws {
        let shown = try nodes()
        let texts = shown.flatMap(\.texts)
        for marker in Self.markers {
            XCTAssertEqual(texts.filter { $0.localizedCaseInsensitiveContains(marker) }, [], "\(name): \(marker)", file: file, line: line)
        }
        let hint = try XCTUnwrap(shown.first { $0.texts.contains(Self.hint) }, "\(name): no hint in \(texts)", file: file, line: line)
        XCTAssertTrue(try XCTUnwrap(panel.contentView).bounds.contains(hint.frame), "\(name): the hint is cut off", file: file, line: line)
        for word in expected { XCTAssertTrue(texts.contains { $0.contains(word) }, "\(name): no \(word)", file: file, line: line) }
        let bitmap = try save(name)
        // Year's small numbers are read quickly.
        let picture = try words(in: bitmap, quickly: model.mode == .year)
        for marker in Self.markers { XCTAssertFalse(picture.localizedCaseInsensitiveContains(marker), "\(name): \(marker) in \(picture)", file: file, line: line) }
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
            let lines = try nodes().filter { !$0.texts.isEmpty }.map { "\($0.role): \($0.label)" }
            try (lines.joined(separator: "\n") + "\n").write(to: folder.appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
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

    /// The calendar's words are in the panel before H, nowhere after it, and back after a second one.
    func testHiddenTitlesDisappearFromEveryOutputOfEveryView() async throws {
        for mode in ScheduleViewMode.allCases {
            let name = mode.title.lowercased()
            try await show(mode, ordinary)
            await openSecretDetails(mode)
            XCTAssertFalse(model.browser.eventsHidden, "titles start visible")
            let visible = try nodes().flatMap(\.texts)
            // The check of the hidden panel finds these when they are there, tooltips of people too.
            for marker in ["ORCHID", "VELVETKEY", "QUUXBY", "Demo Work", "Google Meet", "Accepted", "organiser"] {
                XCTAssertTrue(visible.contains { $0.contains(marker) }, "\(mode): no \(marker)")
            }
            XCTAssertTrue(visible.contains { $0 == "Guest QUUXBY, no answer" }, "\(mode)")
            XCTAssertFalse(visible.contains(Self.hint), "\(mode)")
            let details = try save("\(name)-visible-details")
            // The place is on the block in the grid too, not only in the pane.
            if mode == .day {
                let place = try nodes().filter { $0.label.contains(Self.secret) && $0.label.contains("4th floor") }
                XCTAssertFalse(place.isEmpty, "the place on the block")
                XCTAssertGreaterThan(try words(in: details).components(separatedBy: "4th").count, 2, "drawn on the block and in the pane")
            }

            try await pressH()
            try assertHidden("\(name)-hidden-details", words: ["Busy"])
            try await press(VirtualKey.space, " ")
            XCTAssertFalse(model.browser.paneShown)
            try assertHidden("\(name)-hidden")
            try await pressH()
            XCTAssertFalse(try nodes().flatMap(\.texts).contains(Self.hint), "\(mode)")
            await openSecretDetails(mode)
            XCTAssertTrue(try nodes().flatMap(\.texts).contains { $0.contains(Self.secretTitle) }, "\(mode): the second H brings them back")
            controller.perform(.toggleDetails)
            controller.perform(.today)
            await settle()
        }
    }

    /// Without events, and with details open on none: H still says that titles are hidden.
    func testEmptyViewsSayThatTitlesAreHidden() async throws {
        for mode in ScheduleViewMode.allCases {
            let name = mode.title.lowercased()
            try await show(mode, [])
            try await pressH()
            try assertHidden("\(name)-hidden-empty")
            controller.perform(.showDetails)
            await model.loadBrowse()
            await settle()
            try assertHidden("\(name)-hidden-empty-details")
            controller.perform(.toggleDetails)
            try await pressH()
        }
    }

    func testErrorsHideTheTitleToo() async throws {
        for mode in ScheduleViewMode.allCases {
            try await show(mode, ordinary)
            await service.fail("Could not read \(Self.secretTitle)")
            await model.refresh(at: now, calendar: calendar)
            await settle()
            XCTAssertTrue(try nodes().contains { $0.label.contains("Could not read \(Self.secretTitle)") })
            try await pressH()
            try assertHidden("\(mode.title.lowercased())-hidden-error",
                             words: ["Calendar could not be loaded", "Details are hidden together with event titles."])
            XCTAssertTrue(try button("Try Again").frame.width > 0)
            try await pressH()
            await service.fail(nil)
        }
    }

    /// An arrow that looks past the loaded days and cannot read them: the same error, as neutral with H.
    func testAFailedLongerReadShowsTheCalendarError() async throws {
        for mode in [ScheduleViewMode.day, .week] {
            for (sign, code, characters) in [(-1, VirtualKey.left, "\u{F702}"), (1, VirtualKey.right, "\u{F703}")] {
                try await show(mode, [ordinary[0]])
                model.browser.focus("secret")
                await service.failSummaries("Could not read \(Self.secretTitle)")
                try await press(code, characters)
                await waitUntil("the error") { model.error != nil }
                XCTAssertTrue(try nodes().contains { $0.label.contains("Could not read \(Self.secretTitle)") })
                XCTAssertEqual(model.browser.focusedEventID, "secret")
                try await pressH()
                try assertHidden("\(mode.title.lowercased())-hidden-search-error-\(sign < 0 ? "back" : "ahead")",
                                 words: ["Calendar could not be loaded", "Details are hidden together with event titles."])
                try await pressH()
                await service.failSummaries(nil)
            }
        }
    }

    /// The hours stand where they are whatever the week holds; the keys bring an event of other hours in view.
    func testTheHourGridKeepsItsHours() async throws {
        func event(_ id: String, _ start: Date, hours: Double = 1, allDay: Bool = false) -> ScheduleEvent {
            ScheduleEvent(id: id, calendarID: "work", calendarTitle: "Demo Work", title: id, start: start,
                          end: allDay ? start.addingTimeInterval(86_400) : start.addingTimeInterval(hours * 3_600), isAllDay: allDay)
        }
        let events = [event("Planning", june(10, 12)), event("Breakfast", june(17, 6)), event("Lunch", june(17, 12)),
                      event("Trip", june(24), allDay: true), event("Fair", june(24), allDay: true), event("Rest", june(24), allDay: true), event("Dinner", june(24, 20)), event("Snack", june(24, 12))]
        func frame(_ title: String) throws -> CGRect { try XCTUnwrap(nodes().first { $0.label.hasPrefix(title) }, title).frame }
        for mode in [ScheduleViewMode.day, .week] {
            try await show(mode, events)
            let scroll = try XCTUnwrap(scrollViews().first { ($0.documentView?.frame.height ?? 0) > $0.frame.height * 1.3 })
            func top() -> CGFloat { scroll.contentView.bounds.minY / ((scroll.documentView?.frame.height ?? 0) / 24) }
            try save("hours-\(mode.title.lowercased())")
            XCTAssertEqual(top(), 9, accuracy: 0.05, "\(mode)")
            XCTAssertEqual(scroll.frame.height * 24 / (scroll.documentView?.frame.height ?? 1), 15, accuracy: 0.05)
            // Without the frame of the selected event, which stands out by a point.
            controller.perform(.jumpInDay(-1))
            await settle()
            let planning = try frame("Planning")

            // A week with an early event, then one with all-day events.
            controller.perform(.show(june(17)))
            await model.loadBrowse()
            await settle()
            XCTAssertEqual(top(), 9, accuracy: 0.05, "\(mode)")
            XCTAssertEqual(try frame("Lunch").minY, planning.minY, accuracy: 1, "\(mode)")
            XCTAssertEqual(try frame("Lunch").height, planning.height, accuracy: 0.5, "\(mode)")
            model.browser.focus("Breakfast")
            await settle()
            XCTAssertEqual(top(), 6, accuracy: 0.05, "\(mode)")
            try save("hours-\(mode.title.lowercased())-early")
            controller.perform(.show(june(24)))
            await model.loadBrowse()
            await settle()
            XCTAssertEqual(top(), 6, accuracy: 0.05, "\(mode): the place stays")
            XCTAssertEqual(try frame("Snack").height, planning.height, accuracy: 0.5, "\(mode)")
            XCTAssertEqual(try frame("Snack").minY, planning.minY - 3 * planning.height, accuracy: 3, "\(mode): the hours keep their place")
            // Two of the three, then the count.
            let shown = try nodes().filter { node in ["Trip", "Fair", "Rest"].contains { node.label.hasPrefix($0) } }
            XCTAssertEqual(shown.count, 2, "\(mode)")
            let more = try frame("1 more all-day")
            let grid = scroll.convert(scroll.bounds, to: nil)
            let strip = grid.maxY - more.minY
            // "+1 more": the pane has all of them, in the same view.
            controller.perform(.show(june(24)))
            controller.perform(.showDetails)
            await model.loadBrowse()
            await settle()
            try save("hours-\(mode.title.lowercased())-more")
            let pane = try nodes().filter(\.isButton).map(\.label)
            for title in ["Trip", "Fair", "Rest", "Snack", "Dinner"] {
                XCTAssertTrue(pane.contains { $0.hasPrefix(title) }, "\(mode): \(title) in \(pane)")
            }
            model.browser.focusInPane("Snack")
            await settle()
            XCTAssertTrue(try nodes().contains { $0.isButton && $0.label.hasPrefix("Dinner") }, "\(mode): the list stays")
            try save("hours-\(mode.title.lowercased())-picked")
            controller.perform(.toggleDetails)
            await settle()
            model.browser.focus("Trip")
            await settle()
            XCTAssertNoThrow(try frame("Trip"), "\(mode): the selected one shows")
            let rest = try frame("Rest")
            model.browser.focus("Rest")
            await settle()
            XCTAssertEqual(try frame("Rest").midY, rest.midY, accuracy: 1.5, "\(mode): it stays under the mouse")
            controller.perform(.jumpInDay(-1))
            await settle()
            try save("hours-\(mode.title.lowercased())-allday")

            model.setOpen(false)
            model.setOpen(true)
            await model.loadBrowse()
            await settle()
            XCTAssertEqual(top(), 9, accuracy: 0.05, "\(mode): opened again")

            // Scrolled away on today, T comes back to the hours and the event.
            scroll.contentView.scroll(to: .zero)
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
            await settle()
            XCTAssertEqual(top(), 0, accuracy: 0.05, "\(mode)")
            controller.perform(.today)
            await model.loadBrowse()
            await settle()
            XCTAssertEqual(top(), 9, accuracy: 0.05, "\(mode): T")

            // Opened from Selecta again after scrolling away: the event is back in view.
            for _ in 0..<2 {
                model.selectEvent("Planning")
                await model.loadBrowse()
                await settle()
                XCTAssertEqual(top(), 9, accuracy: 0.05, "\(mode): from Selecta")
                scroll.contentView.scroll(to: .zero)
                NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
                await settle()
                XCTAssertEqual(top(), 0, accuracy: 0.05, "\(mode)")
            }
            controller.perform(.toggleDetails)
            controller.perform(.today)
            await model.loadBrowse()
            await settle()

            // Opened on a day with all-day events: the first hour is just under them.
            controller.perform(.show(june(24)))
            await model.loadBrowse()
            await settle()
            XCTAssertEqual(top(), 9, accuracy: 0.05, "\(mode)")
            let hour = (scroll.documentView?.frame.height ?? 0) / 24
            model.dayStartsAt = 8
            await settle()
            XCTAssertEqual(top(), 8 - strip / hour, accuracy: 0.3, "\(mode)")
            XCTAssertGreaterThan(try frame("1 more all-day").minY, grid.maxY - (8 - top()) * hour - 0.5, "\(mode)")
            try save("hours-\(mode.title.lowercased())-start")
            // The first hour of the day comes out from under them.
            scroll.contentView.scroll(to: NSPoint(x: 0, y: -1_000))
            XCTAssertLessThan(top(), 0, "\(mode)")
            model.dayStartsAt = 9
        }
    }

    /// The second click of a double-click must meet the event of the first: a long list makes room for the details later.
    func testAClickedRowOfALongListStaysUnderTheMouse() async throws {
        let events = (0..<14).map { index in
            ScheduleEvent(id: "row-\(index)", calendarID: "work", calendarTitle: "Demo Work", title: "Row \(index).", start: june(17, 8 + Double(index)),
                          end: june(17, 8.5 + Double(index)))
        }
        for mode in [ScheduleViewMode.week, .month] {
            try await show(mode, events)
            controller.perform(.show(june(17)))
            controller.perform(.showDetails)
            await model.loadBrowse()
            await settle()
            func row() throws -> Node { try button("Row 9.") }
            let before = try row()
            XCTAssertTrue(before.element.responds(to: NSSelectorFromString("accessibilityPerformPress")))
            _ = before.element.perform(NSSelectorFromString("accessibilityPerformPress"))
            await settle()
            XCTAssertEqual(model.browser.focusedEventID, "row-9", "\(mode)")
            XCTAssertEqual(try row().frame, before.frame, "\(mode)")
            XCTAssertFalse(try nodes().contains { $0.label.contains("Calendar") && $0.label.contains("Demo Work") }, "\(mode): no details yet")
            try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval + 0.15))
            await settle()
            try save("long-list-\(mode.title.lowercased())")
            let list = try XCTUnwrap(scrollViews().first { $0.frame.width < 260 && ($0.documentView?.frame.height ?? 0) > $0.frame.height * 1.3 })
            let shown = list.convert(list.bounds, to: nil)
            XCTAssertLessThan(shown.height, 300, "\(mode)")
            XCTAssertTrue(shown.insetBy(dx: -2, dy: -2).contains(try row().frame), "\(mode): the picked row is in view")
            // Another event at once has its details at once.
            _ = try button("Row 3.").element.perform(NSSelectorFromString("accessibilityPerformPress"))
            model.browser.focus("row-5")
            await settle()
            XCTAssertTrue(try nodes().contains { $0.label.contains("Calendar") && $0.label.contains("Demo Work") }, "\(mode)")
            controller.perform(.toggleDetails)
        }
    }

    /// Titles shorter than "Busy" take the lines that "Busy" needs, so H moves nothing.
    func testShortAllDayTitlesKeepTheirLinesWithH() async throws {
        let events = (0..<6).map { event("a\($0)", ["A", "B", "C", "D", "E", "F"][$0], june(10), hours: 24, allDay: true) }
            + [event("late", "Late", june(10, 15), hours: 1)]
        try await show(.month, events)
        controller.perform(.showDetails)
        await model.loadBrowse()
        await settle()
        let shown = try XCTUnwrap(nodes().first { $0.isButton && $0.label.hasPrefix("Late") }).frame
        try await pressH()
        await settle()
        let hidden = try XCTUnwrap(nodes().first { $0.isButton && $0.label.hasPrefix("Busy") && !$0.label.contains("All day") }).frame
        XCTAssertEqual(hidden, shown)
        try await pressH()
    }

    /// The small month marks the day at the top of the list while it is scrolled, also in another month.
    func testTheSmallMonthFollowsTheScrolledList() async throws {
        let events = (0..<40).flatMap { day in
            (0..<3).map { event("e\(day)-\($0)", "Event \($0 + 1)", june(10 + day, 11 + Double($0) * 2), hours: 1) }
        }
        try await show(.schedule, events)
        /// Amber points of the small month, in window points, without its title.
        func amber() throws -> [CGPoint] {
            let bitmap = try picture()
            let shown = try nodes()
            let month = try XCTUnwrap(shown.first { $0.label.contains(" 2026") && $0.frame.height > 100 && $0.frame.width < 260 },
                                      "\(shown.map { ($0.label, $0.frame) })").frame
            let height = bitmap.size.height
            var points: [CGPoint] = []
            for y in stride(from: month.minY, to: month.maxY - 20, by: 1) {
                for x in stride(from: month.minX, to: month.maxX, by: 1) {
                    guard let color = bitmap.colorAt(x: Int(x * 2), y: Int((height - y) * 2))?.usingColorSpace(.sRGB) else { continue }
                    if color.redComponent > 0.8, color.greenComponent > 0.6, color.blueComponent < 0.55 { points.append(CGPoint(x: x, y: y)) }
                }
            }
            return points
        }
        /// The middle of the solid mark.
        func mark() throws -> CGPoint? {
            let points = try amber()
            guard points.count > 100 else { return nil }
            return CGPoint(x: points.map(\.x).reduce(0, +) / CGFloat(points.count), y: points.map(\.y).reduce(0, +) / CGFloat(points.count))
        }
        let list = try XCTUnwrap(scrollViews().first { ($0.documentView?.frame.height ?? 0) > $0.frame.height * 1.3 })
        var last = try XCTUnwrap(try mark())
        try save("scrolled-0")
        for step in 1...8 {
            let bottom = (list.documentView?.frame.height ?? 0) - list.frame.height
            list.contentView.scroll(to: NSPoint(x: 0, y: min(list.contentView.bounds.minY + 900, bottom)))
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: list)
            await model.loadBrowse()
            await settle()
            let day = try XCTUnwrap(model.scrolledDay)
            let place = try XCTUnwrap(try mark(), "no mark for \(day)")
            XCTAssertNotEqual(place, last, "\(day)")
            last = place
            try save("scrolled-\(step)")
        }
        XCTAssertGreaterThan(try XCTUnwrap(model.scrolledDay), june(30), "another month")
        // A key goes on from the selection, and so does the mark.
        controller.perform(.moveEvent(1))
        await settle()
        XCTAssertNil(model.scrolledDay)
        XCTAssertNotNil(try mark())

        // A click on a row cut off at the top leaves it there: the second one of a double-click must meet it.
        let row = try XCTUnwrap(nodes().first { $0.isButton && $0.label.contains("Event 1") && $0.frame.height > 20 })
        let shown = list.convert(list.bounds, to: nil)
        list.contentView.scroll(to: NSPoint(x: 0, y: list.contentView.bounds.minY + shown.maxY - row.frame.midY))
        await settle()
        let place = list.contentView.bounds.minY
        _ = row.element.perform(NSSelectorFromString("accessibilityPerformPress"))
        await settle()
        XCTAssertEqual(list.contentView.bounds.minY, place, accuracy: 0.5)

        // Today keeps its colour as a faded day of the month beside: 30 June in July.
        await model.refresh(at: june(29, 12), calendar: calendar)
        controller.perform(.today)
        model.listScrolled(to: june(32))
        await settle()
        let monday = try amber().map(\.x).min() ?? 0
        await model.refresh(at: june(30, 12), calendar: calendar)
        controller.perform(.today)
        await model.loadBrowse()
        await settle()
        try save("today")
        model.listScrolled(to: june(32))
        await settle()
        try save("today-faded")
        let tuesday = try amber().map(\.x).min() ?? 0
        XCTAssertGreaterThan(tuesday, monday + 15)
        XCTAssertGreaterThan(try XCTUnwrap(try mark()).x, tuesday + 15, "2 July is further right")

        // Other views open on the marked day.
        model.listScrolled(to: june(20))
        controller.perform(.switchMode(.day))
        XCTAssertEqual(model.browser.cursor.date, june(20))
    }

    /// Beside the pane a day of Month has a dot for each event, with a multi-day one selected too.
    func testNarrowMonthCellsHaveADotForEachEvent() async throws {
        let events = [event("trip", "Trip", june(16), hours: 72, color: "FF0000", allDay: true)]
            + (0..<10).map { event("e\($0)", "Event \($0)", june(17, 8 + Double($0)), hours: 1, color: "FF0000") }
        try await show(.month, events)
        controller.perform(.show(june(17)))
        controller.perform(.showDetails)
        await model.loadBrowse()
        await settle()
        /// Red spots of a dot's size in the day's cell, by flood fill.
        func dots() throws -> Int {
            let cell = try XCTUnwrap(nodes().first { $0.label.contains("11 events") }).frame
            let bitmap = try picture()
            let (left, top) = (Int(cell.minX * 2), Int((bitmap.size.height - cell.maxY) * 2))
            let (width, height) = (Int(cell.width * 2), Int(cell.height * 2))
            var red = (0..<(width * height)).map { index -> Bool in
                guard let color = bitmap.colorAt(x: left + index % width, y: top + index / width)?.usingColorSpace(.sRGB) else { return false }
                return color.redComponent > 0.8 && color.greenComponent < 0.35 && color.blueComponent < 0.35
            }
            var count = 0
            for start in red.indices where red[start] {
                var (stack, area) = ([start], 0)
                red[start] = false
                while let place = stack.popLast() {
                    area += 1
                    let x = place % width
                    for next in [x > 0 ? place - 1 : -1, x < width - 1 ? place + 1 : -1, place - width, place + width]
                        where red.indices.contains(next) && red[next] {
                        red[next] = false
                        stack.append(next)
                    }
                }
                if (40...160).contains(area) { count += 1 }
            }
            return count
        }
        XCTAssertEqual(try dots(), 11)
        try save("dots")
        model.browser.focusInPane("trip")
        await settle()
        try save("dots-selected")
        XCTAssertEqual(try dots(), 11, "with the bar of the selected event")

        // The smallest panel has room for them too when no bar can come.
        let timed = (0..<11).map { event("t\($0)", "Event \($0)", june(17, 8 + Double($0)), hours: 1, color: "FF0000") }
        controller.perform(.toggleDetails)
        try await show(.month, timed, minimum: true)
        controller.perform(.show(june(17)))
        controller.perform(.showDetails)
        await model.loadBrowse()
        await settle()
        try save("dots-minimum")
        XCTAssertEqual(try dots(), 11, "smallest panel")
    }

    private func scrollViews() -> [NSScrollView] {
        func all(_ view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(all) }
        return panel.contentView.map(all) ?? []
    }

    /// The line beside the right pane is dragged with the mouse; a double-click brings the pane's own width back.
    func testDraggingTheLineResizesTheRightPane() async throws {
        // A window that is not on the screen drops mouse events, so the view under the pointer gets them, as from AppKit.
        var target: NSView?
        func mouse(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1) throws {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
            switch type {
            case .leftMouseDown:
                target = panel.contentView?.hitTest(point)
                target?.mouseDown(with: event)
            case .leftMouseDragged: target?.mouseDragged(with: event)
            default: target?.mouseUp(with: event)
            }
        }
        func line() throws -> CGRect { try XCTUnwrap(nodes().first { $0.label.contains("Right pane width") }).frame }
        for mode in [ScheduleViewMode.schedule, .day, .month] {
            try await show(mode, ordinary)
            if mode != .schedule { controller.perform(.toggleDetails) }
            await settle()
            let start = try line()
            let from = CGPoint(x: start.midX, y: start.midY)
            let edge = try XCTUnwrap(panel.contentView?.hitTest(from))
            let moved = try XCTUnwrap(NSEvent.mouseEvent(with: .mouseMoved, location: from, modifierFlags: [], timestamp: 0,
                                                         windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
            NSCursor.arrow.set()
            edge.mouseEntered(with: moved)
            XCTAssertEqual(NSCursor.current, .resizeLeftRight, "\(mode)")
            await settle()
            try save("\(mode.title.lowercased())-hot-line")
            try mouse(.leftMouseDown, from)
            for step in 1...8 { try mouse(.leftMouseDragged, CGPoint(x: from.x - CGFloat(step) * 5, y: from.y)) }
            try mouse(.leftMouseUp, CGPoint(x: from.x - 40, y: from.y))
            await settle()
            XCTAssertEqual(try line().midX, from.x - 40, accuracy: 2, "\(mode)")
            try save("\(mode.title.lowercased())-wide-pane")
            let wide = CGPoint(x: try line().midX, y: from.y)
            for clicks in 1...2 {
                try mouse(.leftMouseDown, wide, clicks: clicks)
                try mouse(.leftMouseUp, wide, clicks: clicks)
            }
            await settle()
            XCTAssertNil(model.storedPaneWidth, "\(mode)")
            XCTAssertEqual(try line().midX, from.x, accuracy: 1, "\(mode)")
            if model.browser.paneShown { controller.perform(.toggleDetails) }
        }
    }

    /// Where the texts that are in the panel once stand. A title that H hides is in only one of two such maps.
    private func places() throws -> [String: CGRect] {
        Dictionary(grouping: try nodes().filter { !$0.label.isEmpty }, by: \.label).compactMapValues { $0.count == 1 ? $0[0].frame : nil }
    }

    /// ↩ that opens nothing: a toast that names neither the event nor the service, and nothing in the panel moves.
    func testMessagesOfReturnAreToastsAndMoveNothing() async throws {
        var toasts: [String] = []
        controller.onToast = { message, _ in toasts.append(message) }
        for mode in ScheduleViewMode.allCases {
            for (id, kind, message) in [("secret", "failed-join", "Could not open the meeting."),
                                        ("lunch", "no-link", "No meeting link found in this event.")] {
                try await show(mode, ordinary)
                try await pressH()
                if mode == .month || mode == .year {
                    controller.perform(.enterPane)
                    await model.loadBrowse()
                }
                if mode == .schedule { model.select(try XCTUnwrap(model.navigableRows.first { $0.event.id == id }).id) } else { model.browser.focus(id) }
                await settle()
                let before = try places()
                toasts = []
                try await press(VirtualKey.returnKey, "\r")
                XCTAssertTrue(model.isOpen)
                XCTAssertEqual(toasts, [message], "\(mode)")
                XCTAssertEqual(try places(), before, "\(mode)")
                try assertHidden("\(mode.title.lowercased())-hidden-\(kind)")
                try await pressH()
                if model.browser.paneShown { controller.perform(.toggleDetails) }
            }
        }
    }

    /// All-day events on two lines and titles on two, on two days, with free time between.
    private var wrapping: [ScheduleEvent] {
        [10, 15].flatMap { day in
            ["Trip", "Company offsite", "Quarterly planning days", "A very long all-day event", "Another long all-day event"].enumerated().map {
                event("all-\(day)-\($0)", "\($1) \(day)", june(day), hours: 24, allDay: true)
            } + [event("long-\(day)", "Workshop about the plans of the whole department for the next year, part \(day)", june(day, 13), hours: 1, meets: true),
                 event("short-\(day)", "Review \(day)", june(day, 16), hours: 1)]
        }
    }

    /// In the list and in the pane beside Month every "Busy" is as high as its event, on a later day too.
    func testHiddenTitlesKeepTheirLines() async throws {
        for (mode, day, text) in [(ScheduleViewMode.schedule, 10, "16:00–17:00"), (.schedule, 15, "16:00–17:00"), (.month, 15, "16:00")] {
            try await show(mode, wrapping)
            controller.perform(.show(june(day)))
            if mode == .month { controller.perform(.toggleDetails) }
            await model.loadBrowse()
            for _ in 0..<5 { await settle() }
            func rows() throws -> [CGRect] { try nodes().filter { $0.isButton && $0.label.contains(text) }.map(\.frame) }
            // The tops of the all-day chips, event by event: in the order of the titles, also with "Busy" on them.
            func chips(_ isChip: (String) -> Bool) throws -> [CGFloat] { try nodes().filter { $0.isButton && isChip($0.label) }.map(\.frame.minY) }
            let titles = wrapping.filter { $0.isAllDay && $0.start == june(day) }.map(\.title)
            let shownChips = try chips { label in titles.contains { label.contains($0) } }
            XCTAssertEqual(shownChips.count, 5)
            let shown = try rows()
            try save("lines-\(mode.title.lowercased())-\(day)-shown")
            try await pressH()
            for _ in 0..<5 { await settle() }
            try save("lines-\(mode.title.lowercased())-\(day)-hidden")
            XCTAssertFalse(shown.isEmpty, "\(mode) \(day)")
            XCTAssertEqual(try rows(), shown, "\(mode) \(day)")
            // Both days of the list have five.
            let hiddenChips = try chips { $0.contains("Busy") && !$0.contains(":") }
            XCTAssertEqual(mode == .schedule && day == 10 ? Array(hiddenChips.prefix(5)) : Array(hiddenChips.suffix(5)), shownChips, "\(mode) \(day)")
            let texts = try nodes().flatMap(\.texts)
            for title in wrapping.map(\.title) { XCTAssertFalse(texts.contains { $0.contains(title) }, title) }
            try await pressH()
            if model.browser.paneShown { controller.perform(.toggleDetails) }
        }
    }

    /// H leaves the header, the days and the footer where they are.
    func testHidingTitlesMovesNothing() async throws {
        for mode in ScheduleViewMode.allCases {
            try await show(mode, ordinary)
            let shown = try places()
            try await pressH()
            let hidden = try places()
            let both = Set(shown.keys).intersection(hidden.keys)
            XCTAssertGreaterThan(both.count, 8, "\(mode): \(both)")
            for text in both { XCTAssertEqual(shown[text], hidden[text], "\(mode): \(text)") }
            try await pressH()
        }
    }

    /// The panel itself reads people and notes for the event whose details show, once, and lets them go with the details.
    func testDetailsReadPeopleAndNotesOnlyWhileTheyShow() async throws {
        for mode in ScheduleViewMode.allCases {
            try await show(mode, ordinary)
            await service.clearReads()
            await settle()
            var reads = await service.extrasReads
            XCTAssertEqual(reads, [], "\(mode): closed details")
            await openSecretDetails(mode)
            reads = await service.extrasReads
            XCTAssertEqual(reads.last, "secret")
            XCTAssertLessThanOrEqual(reads.count, 2, "\(mode): the event the pane opened on, and the one selected: \(reads)")
            XCTAssertTrue(try nodes().contains { $0.label.contains("VELVETKEY") })
            controller.perform(.toggleDetails)
            XCTAssertNil(model.openExtras)
            await settle()
            XCTAssertFalse(try nodes().contains { $0.label.contains("VELVETKEY") || $0.label.contains("QUUXBY") })
            // Opened again they are read again, and closing the panel drops them.
            await openSecretDetails(mode)
            controller.close()
            XCTAssertNil(model.openExtras)
            await settle()
            let before = await service.extrasReads.count
            try await Task.sleep(for: .milliseconds(30))
            let after = await service.extrasReads.count
            XCTAssertEqual(before, after, "\(mode): a closed panel reads nothing")
            model.setOpen(true)
            controller.perform(.toggleDetails)
        }
    }

    // MARK: Marks of events out of view

    /// Secret words in the events that the marks count: their titles, places and links.
    private func hiddenEvent(_ id: String, _ day: Int, _ hour: Double, hours: Double = 1) -> ScheduleEvent {
        event(id, "ORCHID \(id)", june(day, hour), hours: hours, meets: true, location: "VELVETKEY room")
    }

    /// Wednesday 10 June has three events before 9:00 and two after 18:00, one of each partly in view; Thursday one late one,
    /// Friday none. A night event ends on Thursday morning.
    private var scattered: [ScheduleEvent] {
        [hiddenEvent("dawn", 10, 1), hiddenEvent("early", 10, 4), hiddenEvent("morning", 10, 6.5), hiddenEvent("cut-top", 10, 8.5),
         hiddenEvent("noon", 10, 12), hiddenEvent("cut-bottom", 10, 17.5), hiddenEvent("evening", 10, 19.5), hiddenEvent("late", 10, 22),
         hiddenEvent("thursday-noon", 11, 12), hiddenEvent("thursday-late", 11, 20), hiddenEvent("friday-noon", 12, 12)]
    }

    private struct Mark {
        let node: Node
        let text: String
        var isAbove: Bool { text.hasSuffix("above") }
        var count: Int { Int(text.prefix { $0.isNumber }) ?? 0 }
    }

    /// The marks on the grid, and that they say a count and a direction in every output and nothing else.
    private func marks(file: StaticString = #filePath, line: UInt = #line) throws -> [Mark] {
        try nodes().compactMap { node in
            guard node.isButton, let text = node.texts.first(where: { $0.wholeMatch(of: #/\d+ events? (above|below)/#) != nil }) else { return nil }
            // The label and the tooltip; a role description of the system is no text of ours.
            for other in node.texts where other != text && other != "button" { XCTFail("the mark also says \(other)", file: file, line: line) }
            return Mark(node: node, text: text)
        }
    }

    /// "10↑3 10↓2": the day of each mark by the day name above its column, then the direction and the count.
    private func summary(file: StaticString = #filePath, line: UInt = #line) throws -> [String] {
        let shown = try nodes()
        let heads = model.browser.gridDays.compactMap { day in
            shown.first { $0.label == ScheduleFormat.shortDay(day) && !$0.isButton }.map { (day: calendar.component(.day, from: day), frame: $0.frame) }
        }
        XCTAssertEqual(heads.count, model.browser.gridDays.count, file: file, line: line)
        return try marks(file: file, line: line).map { mark in
            let head = try XCTUnwrap(heads.last { $0.frame.minX <= mark.node.frame.midX }, file: file, line: line)
            return "\(head.day)\(mark.isAbove ? "↑" : "↓")\(mark.count)"
        }.sorted()
    }

    private func grid() throws -> NSScrollView {
        try XCTUnwrap(scrollViews().first { ($0.documentView?.frame.height ?? 0) > $0.frame.height * 1.3 })
    }
    private func hourHeight(_ scroll: NSScrollView) -> CGFloat { (scroll.documentView?.frame.height ?? 0) / 24 }
    private func topHour(_ scroll: NSScrollView) -> CGFloat { scroll.contentView.bounds.minY / hourHeight(scroll) }

    /// A scroll by hand to `hour`.
    private func scroll(_ scroll: NSScrollView, to hour: CGFloat) async {
        scroll.contentView.scroll(to: NSPoint(x: 0, y: hour * hourHeight(scroll)))
        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
        await settle()
    }

    private func pressMark(_ day: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let shown = try summary()
        let index = try XCTUnwrap(try marks().indices.first { try summaryOfMark($0) == day }, "no mark \(day) in \(shown)", file: file, line: line)
        _ = try marks()[index].node.element.perform(NSSelectorFromString("accessibilityPerformPress"))
        await settle()
    }

    private func summaryOfMark(_ index: Int) throws -> String {
        let mark = try marks()[index]
        let shown = try nodes()
        let day = try XCTUnwrap(model.browser.gridDays.last { day in
            shown.contains { $0.label == ScheduleFormat.shortDay(day) && !$0.isButton && $0.frame.minX <= mark.node.frame.midX }
        })
        return "\(calendar.component(.day, from: day))\(mark.isAbove ? "↑" : "↓")\(mark.count)"
    }

    private func isInView(_ title: String, _ scroll: NSScrollView) throws -> Bool {
        let frame = try XCTUnwrap(nodes().first { $0.label.contains("ORCHID \(title),") }, title).frame
        // The outline of a selected one stands out by a point or two.
        return scroll.convert(scroll.bounds, to: nil).insetBy(dx: -3, dy: -3).contains(frame)
    }

    /// What Day and Week have in common, with 9:00 to 18:00 in view. `others` are the marks of the other columns.
    private func checkMarks(_ mode: ScheduleViewMode, others: [String]) async throws {
        let name = mode.title.lowercased()
        model.hoursShown = 9
        defer { model.hoursShown = ScheduleSettings.defaultHoursShown }
        var opened: [URL] = []
        controller = ScheduleController(model: model, presentsWindow: false, canOpenAppURL: { _ in false },
                                        openURL: { opened.append($0); return true }, defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        try await show(mode, scattered)
        let scroll = try grid()
        XCTAssertEqual(topHour(scroll), 9, accuracy: 0.05)
        let height = hourHeight(scroll)
        // Three before 9:00 and two after 18:00; the two cut off at the edges are partly in view.
        XCTAssertEqual(try summary(), (["10↑3", "10↓2"] + others).sorted())
        let bounds = scroll.convert(scroll.bounds, to: nil)
        for mark in try marks() {
            XCTAssertEqual(mark.isAbove ? bounds.maxY - mark.node.frame.maxY : mark.node.frame.minY - bounds.minY, 2, accuracy: 3, mark.text)
        }
        try save("\(name)-marks")

        // A click brings the nearest one of that column and nothing else.
        let focused = model.browser.focusedEventID, cursor = model.browser.cursor.date
        try await pressMark("10↑3")
        XCTAssertTrue(try isInView("morning", scroll))
        XCTAssertFalse(try isInView("early", scroll))
        XCTAssertEqual(try summary().filter { $0.hasPrefix("10↑") }, ["10↑2"])
        try await pressMark("10↑2")
        XCTAssertTrue(try isInView("early", scroll))
        try await pressMark("10↑1")
        XCTAssertTrue(try isInView("dawn", scroll))
        XCTAssertEqual(try summary().filter { $0.hasPrefix("10↑") }, [], "none left above")
        try save("\(name)-marks-top")
        controller.perform(.today)
        await model.loadBrowse()
        await settle()
        XCTAssertEqual(topHour(scroll), 9, accuracy: 0.05, "T")
        XCTAssertEqual(try summary(), (["10↑3", "10↓2"] + others).sorted())
        try await pressMark("10↓2")
        XCTAssertTrue(try isInView("evening", scroll))
        XCTAssertFalse(try isInView("late", scroll))
        try await pressMark("10↓1")
        XCTAssertTrue(try isInView("late", scroll))
        XCTAssertEqual(try summary().filter { $0.hasPrefix("10↓") }, [], "none left below")
        XCTAssertEqual(opened, [])
        XCTAssertTrue(model.isOpen)
        XCTAssertFalse(model.browser.paneShown)
        XCTAssertEqual(model.browser.focusedEventID, focused)
        XCTAssertEqual(model.browser.cursor.date, cursor)

        // By hand: with 0:00 to 9:00 in view all from noon on is below, with 15:00 to midnight all up to noon is above.
        await self.scroll(scroll, to: 0)
        XCTAssertEqual(try summary().filter { $0.hasPrefix("10") }, ["10↓4"])
        await self.scroll(scroll, to: 15)
        XCTAssertEqual(try summary().filter { $0.hasPrefix("10") }, ["10↑5"])
        // The keys still bring the selected event in view.
        model.browser.focus("morning")
        await settle()
        XCTAssertTrue(try isInView("morning", scroll))
        XCTAssertEqual(hourHeight(scroll), height, "an hour keeps its height")

        // Another size: the same hours, as many events.
        controller.perform(.today)
        await model.loadBrowse()
        await settle()
        let before = try summary()
        panel.setFrame(NSRect(origin: .zero, size: NSSize(width: panel.frame.width, height: panel.frame.height + 160)), display: false)
        await settle()
        XCTAssertGreaterThan(hourHeight(scroll), height + 5)
        XCTAssertEqual(topHour(scroll), 9, accuracy: 0.05)
        XCTAssertEqual(try summary(), before, "the same hours")
        model.hoursShown = 12
        await settle()
        XCTAssertEqual(try summary().filter { $0.hasPrefix("10") }, ["10↑3", "10↓1"], "to 21:00")
        model.hoursShown = 9
        await settle()

        // H moves neither the hours nor the marks.
        let hours = (topHour(scroll), hourHeight(scroll))
        let shownMarks = try marks().map { "\($0.text) \($0.node.frame)" }
        try await pressH()
        XCTAssertEqual(topHour(scroll), hours.0, accuracy: 0.001)
        XCTAssertEqual(hourHeight(scroll), hours.1, accuracy: 0.001)
        XCTAssertEqual(try marks().map { "\($0.text) \($0.node.frame)" }, shownMarks)
        try assertHidden("\(name)-hidden-marks", words: ["3 events above", "2 events below"])
        try await pressMark("10↓2")
        try assertHidden("\(name)-hidden-marks-below", words: ["1 event below"])
        try await pressH()

        // Another date has its own.
        controller.perform(.show(june(19)))
        await model.loadBrowse()
        await settle()
        XCTAssertEqual(try summary(), [], "\(name): no events")
        controller.perform(.today)
        await model.loadBrowse()
        await settle()
        XCTAssertEqual(try summary(), (["10↑3", "10↓2"] + others).sorted())
    }

    func testDayMarksItsEventsOutOfView() async throws { try await checkMarks(.day, others: []) }

    /// Thursday has its own mark, and Friday and the days without events none.
    func testWeekMarksTheEventsOutOfViewOfEachColumn() async throws {
        try await checkMarks(.week, others: ["11↓1"])
        // A click in another column than the cursor's takes that column's event and leaves the cursor.
        XCTAssertEqual(model.browser.cursor.date, june(10))
        try await pressMark("11↓1")
        XCTAssertTrue(try isInView("thursday-late", try grid()))
        XCTAssertEqual(try summary().filter { $0.hasPrefix("11↓") }, [])
        XCTAssertEqual(model.browser.cursor.date, june(10))
    }

    /// All-day events lie over the first hours: an event wholly under them is out of view, one that looks out is not.
    private func checkMarksUnderAllDayEvents(_ mode: ScheduleViewMode) async throws {
        model.hoursShown = 9
        defer { model.hoursShown = ScheduleSettings.defaultHoursShown }
        let allDay = ["Trip", "Fair", "Rest"].map { event($0, "ORCHID \($0)", june(10), hours: 24, allDay: true) }
        let timed = [hiddenEvent("under", 10, 9, hours: 0.5), hiddenEvent("long", 10, 9, hours: 3)]
        try await show(mode, timed)
        let scroll = try grid()
        await self.scroll(scroll, to: 9)
        XCTAssertEqual(try summary(), [], "\(mode): both in view")
        try await show(mode, allDay + timed)
        let covered = try grid()
        await self.scroll(covered, to: 9)
        let strip = covered.contentInsets.top / hourHeight(covered)
        XCTAssertGreaterThan(strip, 0.5, "the half hour is under them")
        XCTAssertLessThan(strip, 3)
        XCTAssertEqual(try summary(), ["10↑1"], "\(mode)")
        let mark = try XCTUnwrap(try marks().first)
        let edge = covered.convert(covered.bounds, to: nil).maxY - covered.contentInsets.top
        XCTAssertLessThanOrEqual(mark.node.frame.maxY, edge + 0.5, "the mark is under the all-day events, not on them")
        try save("\(mode.title.lowercased())-marks-allday")
        try await pressMark("10↑1")
        XCTAssertEqual(try summary(), [])
        let frame = try XCTUnwrap(nodes().first { $0.label.contains("ORCHID under,") }).frame
        XCTAssertLessThanOrEqual(frame.maxY, edge + 0.5, "clear of the all-day events")
    }

    func testDayMarksEventsUnderTheAllDayOnes() async throws { try await checkMarksUnderAllDayEvents(.day) }
    func testWeekMarksEventsUnderTheAllDayOnes() async throws { try await checkMarksUnderAllDayEvents(.week) }

    /// The review picture: Day over Week with H, and beside it every text and tooltip of both.
    func testHiddenTitlesReviewPicture() async throws {
        var pictures: [NSBitmapImageRep] = []
        var transcript: [String] = []
        for mode in [ScheduleViewMode.day, .week] {
            model.hoursShown = 9
            let allDay = ["Trip", "Fair", "Rest"].map { event($0, "ORCHID \($0)", june(10), hours: 24, allDay: true) }
            try await show(mode, scattered + allDay)
            controller.perform(.showDetails)
            await model.loadBrowse()
            await settle()
            try await pressH()
            let name = "\(mode.title.lowercased())-hidden-review"
            try assertHidden(name, words: ["events above", "events below"])
            pictures.append(try picture())
            transcript += ["\(mode.title), titles hidden with H:"] + (try nodes().filter { !$0.texts.isEmpty }.map { "  \($0.role): \($0.label)" }) + [""]
            try await pressH()
            controller.perform(.toggleDetails)
        }
        model.hoursShown = ScheduleSettings.defaultHoursShown
        for marker in Self.markers { XCTAssertFalse(transcript.contains { $0.localizedCaseInsensitiveContains(marker) }, marker) }
        guard let path = ProcessInfo.processInfo.environment["TING_SCHEDWEEK_DIR"] else { return }
        let size = NSSize(width: pictures.map(\.size.width).max() ?? 0, height: pictures.map(\.size.height).reduce(0, +) + 16)
        let both = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        both.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: both)
        var top = size.height
        for picture in pictures {
            top -= picture.size.height
            picture.draw(in: NSRect(origin: NSPoint(x: 0, y: top), size: picture.size))
            top -= 16
        }
        NSGraphicsContext.restoreGraphicsState()
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try XCTUnwrap(both.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("hidden-titles.png"))
        try transcript.joined(separator: "\n").write(to: folder.appendingPathComponent("hidden-titles.txt"), atomically: true, encoding: .utf8)
    }

    // MARK: Layout

    /// Turned off, free time leaves the list and not the box above it.
    func testTheBoxStaysWithoutFreeTime() async throws {
        try await show(.schedule, ordinary)
        func has(_ text: String) throws -> Bool { try nodes().contains { $0.label.contains(text) } }
        XCTAssertTrue(try has("Free for"))
        model.showsFreeTime = false
        await settle()
        try save("no-free-time")
        XCTAssertFalse(try has("Free for"))
        XCTAssertTrue(try has("· 1 hr left"))
        // Also when free: after the meeting.
        await model.refresh(at: june(10, 12), calendar: calendar)
        await settle()
        try save("no-free-time-free")
        XCTAssertTrue(try has("· for 3 hr"))
    }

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
                // The line about hidden titles leaves room for the footer in the smallest panel too.
                guard minimum else { continue }
                try await pressH()
                try assertHidden("\(mode.title.lowercased())-hidden-\(name)")
                let hidden = try nodes()
                try assertTabs(in: hidden)
                XCTAssertEqual(try button("show titles", in: hidden).frame.minY, try button("hide titles", in: shown).frame.minY, accuracy: 0.6,
                               "\(mode) \(name): the footer moved")
                try await pressH()
            }
        }
    }
}
