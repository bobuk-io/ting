import AppKit
import Testing
@testable import TingCore

/// What Settings › Bindings relies on beyond the exact list, which `BuiltinActionMetadataTests` holds.
@Suite struct BindingChoicesTests {
    @Test func everyChoiceHasItsOwnTitleAndALabel() {
        let choices = BuiltinAction.bindingChoices
        #expect(Set(choices.map(\.title)).count == choices.count)
        #expect(choices.allSatisfy { !$0.title.isEmpty && !$0.defaultBindingLabel.isEmpty })
    }

    /// A misspelled symbol draws nothing, so each name must exist in SF Symbols.
    @Test func everySymbolExistsAndBelongsToOnePanel() {
        for panel in BuiltinAction.allCases {
            #expect(!panel.symbol.isEmpty)
            #expect(NSImage(systemSymbolName: panel.symbol, accessibilityDescription: nil) != nil, "\(panel): \(panel.symbol)")
        }
        #expect(Set(BuiltinAction.allCases.map(\.symbol)).count == BuiltinAction.allCases.count)
    }

    /// Bindings at the top level and in a group, each with a label that is not the default one.
    @Test func existingBindingsKeepActionsAndCustomLabels() throws {
        var config = Config()
        config.items = [
            .open("c", "Paste old things", .clipbawd),
            .group("t", "Tools", BuiltinAction.bindingChoices.enumerated().map { .open("\($0.offset)", "Mine \($0.offset)", $0.element) }),
        ]
        let saved = try ConfigCodec.decode(ConfigCodec.encode(config))
        #expect(saved.items == config.items)
        #expect(saved == config)
    }

    /// The picker changes only the action: a label stays, also when it is the old panel's default.
    @Test func pickingAnotherPanelKeepsKeyAndLabel() throws {
        for label in ["My own name", BuiltinAction.lingva.defaultBindingLabel] {
            var items: [Item] = [.group("t", "Tools", [.open("l", label, .lingva)])]
            for panel in BuiltinAction.bindingChoices {
                try BindingTree.update(at: ["t", "l"], in: &items) { $0.action = .builtin(panel) }
                #expect(items == [.group("t", "Tools", [.open("l", label, panel)])])
            }
        }
    }
}
