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
        "`Space` or a double-click shows the place", "`⌘O` opens the selected event in Calendar",
        // Titles
        "press `H` in the panel, on any keyboard layout", "a grey \"Busy\" with its time", "Titles stay hidden, also after a restart",
        "It works only inside My Schedule", "Calendar and meeting apps still show names", "does not detect screen sharing",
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

    @Test func contributorsCreditTheCalendarIdeasBesideTheEarlierWork() throws {
        let rows = try text("CONTRIBUTORS.md").components(separatedBy: "\n").filter { $0.hasPrefix("| [") }
        let row = try #require(rows.first { $0.contains("](https://github.com/pavel-alay) |") })
        #expect(rows.filter { $0.contains(Self.source) } == [row], "one credit, in the existing entry")
        let parts = row.components(separatedBy: "**Calendar ideas:**")
        #expect(parts.count == 2 && parts[1].contains("](\(Self.source))"))
        // The earlier contributions stay in the same entry, before the separate credit.
        for earlier in ["(#24, #25)", "(#45)", "(#97, #105, #106)", "(#108)", "(#135)", "(#140)"] {
            #expect(parts[0].contains(earlier), "\(earlier) is gone")
        }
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
    private func nextNotes() throws -> String {
        let folder = Self.root.appendingPathComponent("docs/releases")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let texts = try files.filter { $0.pathExtension == "md" }.map { try String(contentsOf: $0, encoding: .utf8) }
        let found = texts.filter { $0.contains("**Calendar ideas:**") }
        #expect(found.count == 1, "the thanks stand in one file of docs/releases")
        return try #require(found.first)
    }
}
