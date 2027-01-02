import Foundation
import Testing
@testable import TingCore

@Suite struct ContributorsTests {
    /// About Ting shows `Contributors.all`; CONTRIBUTORS.md must list the same people in the same order.
    @Test func matchesContributorsFile() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CONTRIBUTORS.md")
        let text = try String(contentsOf: file, encoding: .utf8)
        let row = try Regex(#"^\| \[([^\]]+)\]\(https://github\.com/([^)/]+)\) \|"#)
        let listed = text.split(separator: "\n").compactMap { line -> String? in
            guard let match = try? row.firstMatch(in: String(line)),
                  let name = match.output[1].substring, let login = match.output[2].substring else { return nil }
            return "\(name)@\(login)"
        }
        #expect(listed == Contributors.all.map { "\($0.name)@\($0.login)" })
        #expect(Contributors.all.first?.login == "bobuk")
        #expect(Set(Contributors.all.map(\.login)).count == Contributors.all.count)
    }

    /// Pull requests #148 to #152 came with a `- @login` line at the end of the file, a second record of their author.
    @Test func newPullRequestsAreCreditedInTheRowOfTheirAuthor() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let lines = try String(contentsOf: root.appendingPathComponent("CONTRIBUTORS.md"), encoding: .utf8)
            .components(separatedBy: "\n")
        #expect(lines.filter { $0.hasPrefix("- @") } == [])
        let source = try String(contentsOf: root.appendingPathComponent("Sources/TingCore/Contributors.swift"), encoding: .utf8)
        for (login, contribution, number) in [
            ("quetz", "built-in actions shared between selecta and launcha", "#148"),
            ("pavel-alay", "a repeating event that opens in Calendar on its own date", "#149"),
            ("pavel-alay", "the caret on an empty line in Scratchpad as tall as on other lines", "#150"),
            ("pavel-alay", "no lost typing and no needless \"other version\" files in Scratchpad", "#151"),
            ("quetz", "micro-apps that translate with Lingva and reshape JSON into lists to choose from", "#152"),
            ("quetz", "a console command that lists what a micro-app can call", "#153"),
            ("pavel-alay", "rows that keep their height when selected", "#155"),
            ("pavel-alay", "list keys and aligned wrapped lines in Scratchpad", "#156"),
            ("pavel-alay", "My Schedule moved with the mouse and window hotkeys", "#159"),
            ("quetz", "the default audio devices and the output volume in Widga", "#157"),
            ("quetz", "JavaScript micro-apps in a separate QuickJS-NG helper", "#158"),
            ("bakurin", "Keys and pasted text that reach the app you started from with a Choose Apps grant", "#161"),
            ("Disconnecter", "Toggle Microphone and Microphone Status in the Micro-app Gallery", "#162"),
        ] {
            let row = try #require(lines.first { $0.contains("](https://github.com/\(login)) |") })
            let entry = try #require(Contributors.all.first { $0.login == login })
            #expect(row.contains("\(contribution) (\(number))"))
            #expect(entry.contributions.contains(contribution))
            #expect(source.contains(number))
        }
        // The release Ticket moves the note from unreleased.md into the file of its version, so look in all of them.
        let releases = root.appendingPathComponent("docs/releases")
        let notes = try FileManager.default.contentsOfDirectory(at: releases, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }
            .map { try String(contentsOf: $0, encoding: .utf8) }
        #expect(notes.contains { $0.contains("[@pavel-alay](https://github.com/pavel-alay)") && $0.contains("#155") })
        #expect(notes.contains { $0.contains("Thanks to [@quetz](https://github.com/quetz) (#158)") })
        #expect(notes.contains { $0.contains("Thanks to [@pavel-alay](https://github.com/pavel-alay) (#159)") })
        #expect(notes.contains { $0.contains("Thanks to [@bakurin](https://github.com/bakurin) (#161)") })
        #expect(notes.contains { $0.contains("Thanks to [@Disconnecter](https://github.com/Disconnecter) (#162)") })
    }
}
