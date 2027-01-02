import Foundation
import Testing
@testable import TingCore

@Suite struct SettingsCatalogTests {
    @Test func searchesParametersNotJustPageNames() {
        #expect(SettingsCatalog.search("days").map(\.id) == ["storage"])
        #expect(SettingsCatalog.search("volume").map(\.id) == ["sound"])
        #expect(Set(SettingsCatalog.search("agent prompt").map(\.page)) == [.microApps, .widga])
        #expect(SettingsCatalog.search("widga layout").map(\.id) == ["widga"])
        #expect(SettingsCatalog.search("clipboard limit").map(\.id) == ["storage"])
        #expect(SettingsCatalog.search("event duration percentage").map(\.id) == ["schedule-selecta"])
        #expect(SettingsCatalog.search("free time").map(\.id) == ["schedule-view"])
        #expect(SettingsCatalog.search("attendees").map(\.id) == ["schedule-details"])
        #expect(SettingsCatalog.search("trueconf").map(\.id) == ["schedule-servers"])
        #expect(SettingsCatalog.search("meeting servers").map(\.id) == ["schedule-servers"])
        #expect(SettingsCatalog.search("respect stage manager").map(\.page) == [.windows])
        for query in ["scratchpad padding", "margin", "margins"] {
            #expect(SettingsCatalog.search(query).map(\.id) == ["scratchpad"], "\(query)")
        }
        for query in ["currency", "exchange rates", "converter usd", "frankfurter", "crypto", "cryptocurrency", "bitcoin", "btc", "usdt", "coinlore"] {
            #expect(SettingsCatalog.search(query).map(\.id) == ["launcha"], "\(query)")
        }
        #expect(SettingsCatalog.search("UNKNOWN_SETTING").isEmpty)
        #expect(SettingsCatalog.search("LAUNCHA").first?.page == .activation)
        #expect(Set(SettingsCatalog.items.map(\.id)).count == SettingsCatalog.items.count)
        #expect(Set(SettingsCatalog.items.map(\.page)) == Set(SettingsPage.allCases))
    }

    /// The setting and the documents say where the currency rates come from, what stays on the Mac and what the rates are not.
    @Test func theConverterSettingAndTheDocumentsNameTheCurrencyRates() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func text(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        let settings = try text("Sources/Ting/Settings/SettingsRoot.swift").components(separatedBy: #"SettingsToggle("Convert in launcha", detail: ""#)
        try #require(settings.count == 2)
        let description = try #require(settings[1].components(separatedBy: #"","#).first)
        for fact in ["currencies", "500 usd in uah", "Frankfurter", "crypto", "0.05 btc in usd", "CoinLore", "stays on this Mac"] { #expect(description.contains(fact), "\(fact)") }

        for path in ["README.md", "docs/CONFIGURING.md", "SECURITY.md"] {
            let document = try text(path)
            for fact in ["500 usd in uah", "api.frankfurter.dev", "never sent", "calculates", "12 hours", "reference rates", "bank",
                         "0.05 btc in usd", "api.coinlore.net", "5 minutes", "no account", "eight significant digits"] {
                #expect(document.contains(fact), "\(path): \(fact)")
            }
            // CoinLore asks for a visible link.
            #expect(document.contains("[CoinLore](https://www.coinlore.com/)"), "\(path)")
            #expect(!document.contains("crypto and metals are not supported"), "\(path)")
        }
        let security = try text("SECURITY.md")
        for endpoint in [CurrencyRateStore.endpoint, CoinRateStore.endpoint] {
            #expect(security.contains("`\(endpoint.absoluteString)`"), "the one request of each source")
        }
    }
}
