import Foundation
import Testing
@testable import TingCore

@Suite struct ScheduleTextTests {
    @Test func aPlaceIsOneLine() {
        #expect(ScheduleText.singleLine("Big Office\nLong Street 1,\r\n\n  50-000 Wrocław\n") == "Big Office, Long Street 1, 50-000 Wrocław")
        #expect(ScheduleText.singleLine("Room 4") == "Room 4")
        #expect(ScheduleText.singleLine(" \n ") == "")
    }

    @Test func onlyWebAndMailAddressesAreLinks() {
        let text = "Żółw 🐢 <https://example.com/a?b=c> or anna@example.com, file:///etc/passwd, ftp://example.com/x"
        let linked = ScheduleText.linked(text)
        #expect(String(linked.characters) == text)
        let links = linked.runs.compactMap { run in run.link.map { (String(linked[run.range].characters), $0.absoluteString) } }
        #expect(links.map(\.0) == ["https://example.com/a?b=c", "anna@example.com"])
        #expect(links.map(\.1) == ["https://example.com/a?b=c", "mailto:anna@example.com"])
    }

    @Test func longNotesAreLinkedFast() {
        let notes = String(repeating: "Please read https://example.com/page before the meeting.\nThen the agenda, the notes and the plan.\n", count: 300)
        let start = ContinuousClock.now
        _ = ScheduleText.linked(notes)
        let took = ContinuousClock.now - start
        #expect(took < .seconds(1))
    }
}
