import Foundation
import Testing
@testable import TingCore

@Suite struct BuiltinActionMetadataTests {
    private struct Expected {
        let panel: BuiltinAction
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

    @Test func choicesCoverEveryActionButTheGalleryOnce() {
        #expect(BuiltinAction.bindingChoices.count == BuiltinAction.allCases.count - 1)
        #expect(Set(BuiltinAction.bindingChoices) == Set(BuiltinAction.allCases).subtracting([.gallery]))
    }

    @Test func choicesKeepTheMenuOrder() {
        #expect(BuiltinAction.bindingChoices == expected.map(\.panel))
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

    /// Only launcha opens the App Gallery: a binding to it is kept in the file and does not run.
    @Test func aGalleryBindingStaysUnsupported() throws {
        let json = #"{"items":[{"key":"g","label":"Apps","open":"gallery"}]}"#
        let config = try ConfigCodec.decode(Data(json.utf8))
        #expect(config.items == [Item(key: "g", label: "Apps", action: .unsupported(field: "open", value: "gallery"))])
        let saved = ConfigCodec.encode(config)
        let root = try #require(try JSONSerialization.jsonObject(with: saved) as? [String: Any])
        let item = try #require((root["items"] as? [[String: Any]])?.first)
        #expect(item as? [String: String] == ["key": "g", "label": "Apps", "open": "gallery"])
    }

    // MARK: In launcha

    @Test func launchaListsTheGalleryButNotItself() {
        var config = Config()
        config.clipbawd.enabled = true
        config.lingva.enabled = true
        #expect(BuiltinAction.launchaChoices(in: config) == [.clipbawd, .schedule, .chatta, .chattaWithoutHistory, .emojja,
                                                             .lingva, .scratchpad, .poppa, .windows, .gallery])
        config.clipbawd.enabled = false
        config.lingva.enabled = false
        #expect(BuiltinAction.launchaChoices(in: config) == [.schedule, .chatta, .chattaWithoutHistory, .emojja,
                                                             .scratchpad, .poppa, .windows, .gallery])
    }

    /// Launch history is stored under these ids, and people type these words.
    @Test func launchaCandidatesKeepTheirIDsAndAliases() {
        let expected: [(BuiltinAction, String, String, [String])] = [
            (.clipbawd, "ting:clipbawd", "Clipbawd", ["clipboard history", "clipboard", "pasteboard"]),
            (.schedule, "ting:schedule", "My Schedule", ["calendar", "events", "agenda", "availability", "daily plan", "today"]),
            (.chatta, "ting:chatta", "Chatta", ["chat", "agent", "ai"]),
            (.chattaWithoutHistory, "ting:chatta-without-history", "Chatta Without History",
             ["private chat", "temporary chat", "incognito chat", "chat without history"]),
            (.emojja, "ting:emojja", "Emojja", ["emoji", "symbols", "smiley", "characters"]),
            (.lingva, "ting:lingva", "Lingva", ["translate", "translator", "translation", "dictionary"]),
            (.scratchpad, "ting:scratchpad", "Scratchpad", ["notes", "quick note", "text editor", "memo"]),
            (.poppa, "ting:poppa", "Poppa", ["confetti", "party popper", "celebrate"]),
            (.windows, "ting:windows", "Switch Window", ["windows", "open windows", "window list"]),
            (.gallery, "ting:gallery", "App Gallery", ["micro-app gallery", "browse gallery", "install micro-apps"]),
        ]
        #expect(expected.map(\.0) == BuiltinAction.allCases.filter { $0 != .launcha })
        let candidates = expected.map(\.0.candidate)
        for (action, id, name, aliases) in expected {
            #expect(action.candidate == LaunchaCandidate(id: id, name: name, target: .url(id), searchNames: aliases))
            for query in [name] + aliases {
                let found = LaunchaSearch.results(for: query, in: candidates, history: LaunchHistory(), now: Date())
                #expect(found.first?.candidate.id == id, "\(query)")
            }
        }
    }

    @Test func onlyTheGalleryHasNoShortcutSlot() {
        let slots = BuiltinAction.allCases.compactMap(\.launcherHotkey)
        #expect(BuiltinAction.gallery.launcherHotkey == nil)
        #expect(BuiltinAction.windows.launcherHotkey == .windowSwitch)
        #expect(slots.count == BuiltinAction.allCases.count - 1)
        #expect(Set(slots) == Set(LauncherHotkey.allCases).subtracting([.leader, .alternateLeader]))
    }

    @Test func onlyPoppaFires() {
        for action in BuiltinAction.allCases {
            #expect(action.returnAction.verb == (action == .poppa ? .fire : .open), "\(action)")
        }
    }
}
