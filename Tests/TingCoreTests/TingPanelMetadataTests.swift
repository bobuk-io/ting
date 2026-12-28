import Foundation
import Testing
@testable import TingCore

@Suite struct TingPanelMetadataTests {
    private struct Expected {
        let panel: TingPanel
        let id, title, label, symbol: String
    }

    /// The "+" menu from top to bottom. The IDs are in users' config files and must not change.
    private let expected = [
        Expected(panel: .clipbawd, id: "clipbawd", title: "Clipbawd", label: "Clipboard history", symbol: "list.clipboard"),
        Expected(panel: .schedule, id: "schedule", title: "My Schedule", label: "My Schedule", symbol: "calendar"),
        Expected(panel: .chatta, id: "chatta", title: "Chatta", label: "Chatta", symbol: "sparkles"),
        Expected(panel: .chattaWithoutHistory, id: "chatta-without-history", title: "Chatta Without History",
                 label: "Chatta Without History", symbol: "eye.slash"),
        Expected(panel: .emojja, id: "emojja", title: "Emojja", label: "Emoji", symbol: "face.smiling"),
        Expected(panel: .lingva, id: "lingva", title: "Lingva", label: "Translate", symbol: "character.bubble"),
        Expected(panel: .scratchpad, id: "scratchpad", title: "Scratchpad", label: "Scratchpad", symbol: "note.text"),
        Expected(panel: .poppa, id: "poppa", title: "Poppa", label: "Confetti", symbol: "party.popper"),
        Expected(panel: .windows, id: "windows", title: "Switch Window", label: "Switch Window", symbol: "macwindow.on.rectangle"),
        Expected(panel: .launcha, id: "launcha", title: "launcha", label: "Search", symbol: "magnifyingglass"),
    ]

    @Test func choicesCoverEveryPanelOnce() {
        #expect(TingPanel.bindingChoices.count == TingPanel.allCases.count)
        #expect(Set(TingPanel.bindingChoices) == Set(TingPanel.allCases))
    }

    @Test func choicesKeepTheMenuOrder() {
        #expect(TingPanel.bindingChoices == expected.map(\.panel))
    }

    @Test func metadataAndWireIDs() {
        for entry in expected {
            #expect(entry.panel.rawValue == entry.id)
            #expect(entry.panel.title == entry.title)
            #expect(entry.panel.defaultBindingLabel == entry.label)
            #expect(entry.panel.symbol == entry.symbol)
        }
    }

    @Test func everyPanelRoundTripsWithItsLabel() throws {
        for entry in expected {
            for label in [entry.label, "My own name"] {
                let json = #"{"items":[{"key":"p","label":"\#(label)","open":"\#(entry.id)"}]}"#
                let config = try ConfigCodec.decode(Data(json.utf8))
                #expect(config.items == [.open("p", label, entry.panel)])

                let saved = ConfigCodec.encode(config)
                #expect(try ConfigCodec.decode(saved) == config)
                let root = try #require(try JSONSerialization.jsonObject(with: saved) as? [String: Any])
                let item = try #require((root["items"] as? [[String: Any]])?.first)
                #expect(item["open"] as? String == entry.id)
                #expect(item["label"] as? String == label)
            }
        }
    }

    @Test func anUnknownPanelStaysUnsupported() throws {
        let json = #"{"items":[{"key":"p","label":"Later","open":"future-panel"}]}"#
        let config = try ConfigCodec.decode(Data(json.utf8))
        #expect(config.items == [Item(key: "p", label: "Later", action: .unsupported(field: "open", value: "future-panel"))])
        #expect(try ConfigCodec.decode(ConfigCodec.encode(config)) == config)
    }
}
