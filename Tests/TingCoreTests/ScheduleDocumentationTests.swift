import Foundation
import Testing
@testable import TingCore

/// The README, the credits and the notes of the next release must keep saying what My Schedule does.
@Suite struct ScheduleDocumentationTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let source = "https://github.com/pavel-alay/ting-ext"

    private func text(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The My Schedule item of the README with its nested list.
    private func schedule() throws -> String {
        let lines = try text("README.md").components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.hasPrefix("- **My Schedule:**") })
        let end = lines[(start + 1)...].firstIndex { !$0.hasPrefix("  ") } ?? lines.endIndex
        return lines[start..<end].joined(separator: "\n")
    }

    @Test(arguments: [
        // Views and navigation
        "**Schedule** (`S`), the first view, is a list of days without an end", "**Day** (`D`) has an hour grid of one to five days",
        "**Week** (`W`) seven day columns", "**Month** (`M`) shows events in the days", "**Year** (`Y`) all 12 months",
        "`T` goes to today", "Changing the view keeps the date", "in the view you used last, also after a restart",
        "`Space` shows the place", "`⌘O` or a double-click opens the selected event in Calendar",
        // Titles
        "press `H` in the panel, on any keyboard layout", "a grey \"Busy\" with its time", "Titles stay hidden, also after a restart",
        "It works only inside My Schedule", "Calendar and meeting apps still show names", "does not detect screen sharing",
        "a crossed-out eye beside its title", "`Return` still joins the selected event's meeting", "names neither the event nor the service",
        "without marks on days with events", "`⌘R` refreshes",
        // Statuses
        "**Accepted**, **Tentative**, **Not answered** or **Declined**", "so does an all-day event",
        // Guarantees that were there before
        "read-only EventKit panel", "it never creates, edits or deletes events", "retains only the detected link in memory",
    ])
    func readmeStates(_ fact: String) throws {
        #expect(try schedule().contains(fact))
    }

    @Test func readmeKeepsThePrivacyParagraph() throws {
        #expect(try text("README.md").contains("Ting retains the detected URL in memory and stores no event contents"))
    }

    /// The changed habits, `H` and ↩ read the same in the README, the settings guide and the notes of the next release.
    @Test func theChangedHabitsAreTheSameEverywhere() throws {
        let readme = try schedule()
        let guide = try #require(text("docs/CONFIGURING.md").components(separatedBy: "\n").first { $0.contains("My Schedule has Schedule (`S`") })
        let notes = try notes(with: "**My Schedule: four habits to change.**")
        for fact in ["**A double-click opens the details**", "**`D` is the hour grid and `S` is the list.**",
                     "**The Back, Today, Forward, Titles and Refresh buttons are gone.**",
                     "`⌘←` for Back, `T` for Today, `⌘→` for Forward, `H` for Titles and `⌘R` for Refresh",
                     "**Year no longer marks the days with events.**", "also after a restart, until you press it again",
                     "**My Schedule: `Return` works while titles are hidden.**", "names neither the event nor the meeting service",
                     "Thanks to [@pavel-alay](https://github.com/pavel-alay) (#145)"] {
            #expect(notes.contains(fact), "notes: \(fact)")
        }
        // The four stand together, under one item.
        let start = try #require(notes.range(of: "**My Schedule: four habits to change.**\n"))
        #expect(notes[start.upperBound...].components(separatedBy: "\n").prefix { $0.hasPrefix("  - ") }.count == 4)
        for fact in ["Schedule (`S`, the list), Day (`D`, the hour grid)", "a double-click opens the event in Calendar", "⌘← and ⌘→ go back and forward",
                     "`T` goes to today", "⌘R refreshes", "Year does not mark days with events", "also after a restart",
                     "Return still joins the selected event's meeting while titles are hidden", "name neither the event nor the service"] {
            #expect(guide.contains(fact), "CONFIGURING: \(fact)")
        }
        for text in [readme, guide] { #expect(text.contains("a crossed-out eye beside its title")) }
        for text in [readme, guide, notes] {
            #expect(!text.contains("until Ting quits"))
        }
    }

    /// What a double-click does now, and the hours of Day and Week, in the README, the settings guide and the next notes.
    @Test func theDoubleClickAndTheHoursAreTheSameEverywhere() throws {
        let readme = try schedule()
        let guide = try text("docs/CONFIGURING.md")
        let notes = try notes(with: "**My Schedule: a double-click opens the event in Calendar**")
        for (name, text) in [("README", readme), ("CONFIGURING", guide), ("notes", notes)] {
            #expect(text.contains("**Settings › My Schedule › Double-click on an event**"), "\(name): the setting")
            #expect(text.contains("`↑ 2` or `↓ 1`") && text.contains("wholly out of view there"), "\(name): the marks")
            #expect(text.contains("scrolls to the nearest one"), "\(name): a click on a mark")
        }
        for fact in ["a double-click used to open the details, which is now only `Space`", "can make it join the meeting instead",
                     "`⌘O` does nothing, and neither does a double-click set to Calendar",
                     "open with the hours from 9:00 to midnight, scroll to the rest of the day"] {
            #expect(readme.contains(fact), "README: \(fact)")
        }
        for fact in ["`calendar` (default) opens it in Calendar, `join` joins its meeting", "Up to 0.12.0 it opened the details; `Space` does that",
                     "`calendar` does nothing, just like ⌘O", "the rest of the 24 hours scrolls"] {
            #expect(guide.contains(fact), "CONFIGURING: \(fact)")
        }
        for fact in ["no longer the details; `Space` still shows those", "can make it join the meeting instead",
                     "a double-click set to Calendar does nothing, just like `⌘O`", "**My Schedule: Day and Week scroll through the whole day.**",
                     "only a direction and a count, also with titles hidden", "Thanks to [@pavel-alay](https://github.com/pavel-alay) (#146)"] {
            #expect(notes.contains(fact), "notes: \(fact)")
        }
        // The notes of 0.12.0 keep what was true then.
        #expect(try text("docs/releases/v0.12.0.md").contains("**A double-click opens the details** of an event."))
    }

    /// Moving the panel, and where Restore goes back to.
    @Test func thePlaceAndRestoreAreTheSameEverywhere() throws {
        let readme = try schedule()
        let guide = try text("docs/CONFIGURING.md").replacingOccurrences(of: "\n", with: " ")
        let notes = try notes(with: "**My Schedule: drag the header to move the panel.**")
        for fact in ["Drag the header to move the panel (a double-click on it brings the panel back to its own place)",
                     "a direct window hotkey (**Settings › Windows**) moves the panel instead of the window behind it, without Accessibility permission",
                     "the size and place from before the first window command, also after you close the panel or restart Ting",
                     "when you drag or resize the panel or double-click its header, the next window command starts from there"] {
            #expect(readme.contains(fact), "README: \(fact)")
        }
        for fact in ["a direct window hotkey moves My Schedule, without Accessibility permission", "a move to another display is not remembered",
                     "also after the panel was closed or Ting restarted, and then forgets them", "resets the place and keeps the size",
                     "forgets them too: the next window command starts from there"] {
            #expect(guide.contains(fact), "CONFIGURING: \(fact)")
        }
        for fact in ["A double-click on the header brings it back", "`⌘+` and `⌘−` no longer center a moved panel",
                     "**My Schedule: window hotkeys move the open panel.**", "needs no Accessibility permission",
                     "**My Schedule: Restore goes back to before the first window command**, also after you close the panel or restart Ting",
                     "the next window command starts from the size and place you chose"] {
            #expect(notes.contains(fact), "notes: \(fact)")
        }
    }

    /// The README names the test that keeps ↩ working with hidden titles, and that test is there.
    @Test func readmeNamesTheTestOfReturnWithHiddenTitles() throws {
        let readme = try schedule()
        let name = try #require(readme.firstMatch(of: #/the test `(\w+)`/#)?.1)
        #expect(name.contains("Return") || name.contains("return"))
        let tests = try text("Tests/TingServiceTests/ScheduleModelTests.swift")
        #expect(tests.contains("func \(name)("), "no test \(name)")
    }

    @Test func contributorsCreditTheCalendarIdeasBesideTheEarlierWork() throws {
        let rows = try text("CONTRIBUTORS.md").components(separatedBy: "\n").filter { $0.hasPrefix("| [") }
        let row = try #require(rows.first { $0.contains("](https://github.com/pavel-alay) |") })
        #expect(rows.filter { $0.contains(Self.source) } == [row], "one credit, in the existing entry")
        let parts = row.components(separatedBy: "**Calendar ideas:**")
        #expect(parts.count == 2 && parts[1].contains("](\(Self.source))"))
        // The earlier contributions stay in the same entry, before the separate credit.
        for earlier in ["(#24, #25)", "(#45)", "(#97, #105, #106)", "(#108)", "(#135)", "(#140)", "(#145)", "(#146)", "(#159)"] {
            #expect(parts[0].contains(earlier), "\(earlier) is gone")
        }
        // One person, one row, and no mention outside the table.
        #expect(try text("CONTRIBUTORS.md").components(separatedBy: "pavel-alay)").count == 2)
        #expect(!(try text("CONTRIBUTORS.md").contains("@pavel-alay")))
        #expect(rows.count == Contributors.all.count)
        for person in Contributors.all { #expect(rows.contains { $0.contains("](https://github.com/\(person.login)) |") }) }
    }

    @Test func releaseNotesDescribeTheChangeAndThankSeparately() throws {
        let notes = try nextNotes()
        let thanks = try #require(notes.components(separatedBy: "\n").first { $0.hasPrefix("**Calendar ideas:**") })
        #expect(thanks.contains("Pavel Alay") && thanks.contains("](https://github.com/pavel-alay)") && thanks.contains("](\(Self.source))"))
        for fact in ["Day, Week, Month and Year", "hide event titles", "`H` in the panel", "Pending and Declined",
                     "does not detect screen sharing", "Travel time is not shown"] {
            #expect(notes.contains(fact), "\(fact)")
        }
    }

    /// `unreleased.md`, until the release Ticket moves its text into the notes of a version.
    private func nextNotes() throws -> String { try notes(with: "**Calendar ideas:**") }

    private func notes(with text: String) throws -> String {
        let folder = Self.root.appendingPathComponent("docs/releases")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let texts = try files.filter { $0.pathExtension == "md" }.map { try String(contentsOf: $0, encoding: .utf8) }
        let found = texts.filter { $0.contains(text) }
        #expect(found.count == 1, "\(text) stands in one file of docs/releases")
        return try #require(found.first)
    }
}
