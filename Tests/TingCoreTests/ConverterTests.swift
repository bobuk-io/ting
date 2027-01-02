import Foundation
import Testing
@testable import TingCore

@Suite struct ConverterTests {
    /// Tuesday, 17 November 2026, 14:30:00 in Berlin (UTC+1).
    static let now = Date(timeIntervalSince1970: 1_794_922_200)
    static let berlin = TimeZone(identifier: "Europe/Berlin")!

    func value(_ query: String) -> String? {
        Converter.evaluate(query, now: Self.now, timeZone: Self.berlin)?.value
    }

    @Test(arguments: [
        ("1 yd to m", "0.9144"),
        ("5 yards to meters", "4.572"),
        ("1 mile in km", "1.609344"),
        ("10 km to mi", "6.213711922"),
        ("6 ft in cm", "182.88"),
        ("5ft to m", "1.524"),
        ("5 in to cm", "12.7"),
        ("2 ft in in", "24"),
        ("1 lb to kg", "0.45359237"),
        ("1 kg to lbs", "2.204622622"),
        ("100 f to c", "37.77777778"),
        ("-40 c to f", "-40"),
        ("0 c to k", "273.15"),
        ("1,5 l to ml", "1500"),
        ("1 gal to l", "3.785411784"),
        ("60 mph to km/h", "96.56064"),
        ("1 gb to mb", "1000"),
        ("1 gib to mib", "1024"),
        ("8 bits to bytes", "1"),
        ("90 min to h", "1.5"),
        ("2 days to hours", "48"),
        ("1 kwh to kj", "3600"),
        ("1 atm to kpa", "101.325"),
        ("180 deg to rad", "3.141592654"),
        ("1 sq ft to m2", "0.09290304"),
        ("1 acre to ha", "0.4046856422"),
        ("1 fl oz to ml", "29.57352956"),
        ("255 to hex", "0xff"),
        ("255 in bin", "0b11111111"),
        ("0xff to dec", "255"),
        ("0b1010 to oct", "0o12"),
        ("-10 to hex", "-0xa"),
        ("0xff", "255"),
        ("0b101", "5"),
        ("0o17", "15"),
        ("1700000000 to date", "2023-11-14 23:13:20"),
        ("1700000000000 to date", "2023-11-14 23:13:20"),
        ("1700000000 to utc", "2023-11-14 22:13:20 UTC"),
        ("1700000000 to iso", "2023-11-14T23:13:20+01:00"),
        ("2023-11-14 23:13:20 to unix", "1700000000"),
        ("2026-01-01 to unix", "1767222000"),
        ("now to unix", "1794922200"),
        ("now to ms", "1794922200000"),
        ("now + 2 days", "2026-11-19 14:30:00"),
        ("now - 90 min", "2026-11-17 13:00:00"),
        ("now + 1d 2h", "2026-11-18 16:30:00"),
        ("today + 3 weeks", "2026-12-08"),
        ("tomorrow + 1 month", "2026-12-18"),
        ("yesterday - 1y", "2025-11-16"),
        ("2026-01-31 + 1 month", "2026-02-28"),
        ("10:00 + 45m", "2026-11-17 10:45:00"),
        ("in 2 hours", "2026-11-17 16:30:00"),
        ("3 days ago", "2026-11-14 14:30:00"),
        ("2026-12-25 - today", "38 days"),
        ("today - 2026-12-25", "-38 days"),
        ("now - today", "14 hours 30 minutes"),
        ("2026-03-30 - 2026-03-29", "1 day"),
    ] as [(String, String)])
    func values(query: String, expected: String) {
        #expect(value(query) == expected, "\(query)")
    }

    @Test(arguments: [
        "", "Notes", "42", "2+2", "now", "today", "1 yd", "yard to meters", "5 m to kg", "5 m to parsecs",
        "foo to bar", "go to market", "255 to hexagon", "0x", "0xzz", "0b12", "1.5 to hex", "now + 2", "now + 2 apples",
        "now + 1.5 days", "today - 1", "2026-02-30 to unix", "2026-13-01 to unix", "25:00 + 1h", "in 2", "ago",
        "99999999999999999999 to hex", "now + 100000000 years", "1700000000 to nowhere",
    ])
    func notConversions(query: String) {
        #expect(value(query) == nil, "\(query)")
    }

    @Test func displayAndDetail() throws {
        let length = try #require(Converter.evaluate("5 yd to m"))
        #expect(length.display == "4.572 m")
        #expect(length.detail == "5 yd · Return copies 4.572")
        let hex = try #require(Converter.evaluate("255 to hex"))
        #expect(hex.detail == "255 · 0b11111111 · 0o377")
        let later = try #require(Converter.evaluate("now + 2 days", now: Self.now, timeZone: Self.berlin))
        #expect(later.detail == "Thursday · in 2 days")
        let day = try #require(Converter.evaluate("today + 1d", now: Self.now, timeZone: Self.berlin))
        #expect(day.detail == "Wednesday · tomorrow")
        let unix = try #require(Converter.evaluate("1700000000 to unix", now: Self.now, timeZone: Self.berlin))
        #expect(unix.detail == "Tuesday, 14 November 2023, 23:13:20")
        let span = try #require(Converter.evaluate("2026-12-25 - today", now: Self.now, timeZone: Self.berlin))
        #expect(span.detail == "5 weeks 3 days")
    }

    @Test func limits() {
        #expect(Converter.evaluate(String(repeating: "1", count: 115) + " to hex") == nil, "longer than 120 characters")
    }

    // MARK: Currencies

    /// USD 1, UAH 40 and EUR 0.8, with a small, a large and a missing rate, crypto and a metal beside them.
    static let table = """
        [{"date":"2027-01-02","base":"USD","quote":"USD","rate":1.0},
         {"date":"2027-01-02","base":"USD","quote":"UAH","rate":40},
         {"date":"2026-12-31","base":"USD","quote":"EUR","rate":0.8},
         {"date":"2027-01-02","base":"USD","quote":"IDR","rate":18472},
         {"date":"2027-01-02","base":"USD","quote":"KWD","rate":0.31166},
         {"date":"2027-01-01","base":"USD","quote":"BTC","rate":0.0000113},
         {"date":"2027-01-01","base":"USD","quote":"XAU","rate":0.000234}]
        """
    static let rates = try! CurrencyRates.decode(Data(table.utf8), fetchedAt: now)

    func currency(_ query: String, _ state: CurrencyRateState = CurrencyRateState(rates: rates, isLoading: false)) -> Converter.CurrencyAnswer? {
        Converter.currencyQuery(query).map { Converter.answer($0, state) }
    }

    func currencyText(_ query: String) -> String? {
        guard case .result(let result)? = currency(query) else { return nil }
        #expect(result.display.hasPrefix(result.value + " "), "the copied number is the one shown")
        return result.display
    }

    @Test(arguments: [
        ("500 usd in uah", "20000 UAH"),
        ("20000 UAH to USD", "500 USD"),
        ("12,5 EUR to UAH", "625 UAH"),
        ("12.5 Eur into uah", "625 UAH"),
        ("12.5eur as uah", "625 UAH"),
        (".5 usd = uah", "20 UAH"),
        ("1 usd -> eur", "0.8 EUR"),
        ("-1 usd → eur", "-0.8 EUR"),
        // Rounded once, at the end: 0.31166 / 0.8 is not cut before it is multiplied.
        ("1000000 eur to kwd", "389575 KWD"),
        ("1 kwd to usd", "3.21 USD"),
        ("1 idr to usd", "0 USD"),
        ("12.345 usd to usd", "12.35 USD"),
        ("0.1 usd to usd", "0.1 USD"),
        ("999999999999999999999.99 usd to usd", "999999999999999999999.99 USD"),
    ] as [(String, String)])
    func currencies(query: String, expected: String) {
        #expect(currencyText(query) == expected, "\(query)")
    }

    @Test(arguments: [
        // Incomplete or other text.
        "500", "500 usd", "500 usd in", "500 usd in ua", "usd in uah", "500 usd uah", "500 usd to eur uah", "500 $ in uah",
        "1,000.50 usd to uah", "5. usd to uah", "500 dollars in uah", "2 cat in hat", "1234567890123456789012345 usd to uah",
        // The calculator, units, number bases and dates keep their queries; CUP is also a cup.
        "2+2", "5 yd to m", "5 cup in cup", "255 to hex", "now + 2 days", "5 mph to kmh",
    ])
    func notCurrencies(query: String) {
        #expect(Converter.currencyQuery(query) == nil, "\(query)")
    }

    @Test func currencyDetailsAndNotices() {
        func detail(_ query: String, failed: Bool = false) -> String? {
            guard case .result(let result)? = currency(query, CurrencyRateState(rates: Self.rates, failed: failed, isLoading: false)) else { return nil }
            return result.detail
        }
        #expect(detail("500 usd in uah") == "1 USD = 40 UAH · Frankfurter · 2027-01-02")
        #expect(detail("5 uah to eur") == "1 UAH = 0.02 EUR · Frankfurter · 2026-12-31", "the older day of the two")
        #expect(detail("5 idr to usd") == "1 IDR = 0.000054136 USD · Frankfurter · 2027-01-02")
        #expect(detail("500 usd in uah", failed: true) == "1 USD = 40 UAH · Frankfurter · cached 2027-01-02")

        func notice(_ query: String, _ state: CurrencyRateState) -> [String] {
            guard case .notice(let title, let detail)? = currency(query, state) else { return [] }
            return [title, detail]
        }
        let known = CurrencyRateState(rates: Self.rates, isLoading: false)
        #expect(notice("1 usd to uah", CurrencyRateState()).first == "Loading exchange rates…")
        #expect(notice("1 usd to uah", CurrencyRateState(failed: true, isLoading: false)).first == "Exchange rates unavailable")
        #expect(notice("1 usd to gbp", known) == ["No exchange rate for GBP", "Not in the current Frankfurter table"])
        // In the table, but no currency; a typo. Both are known without rates.
        for (query, code) in [("1 btc to usd", "BTC"), ("1 usd to xau", "XAU"), ("1 usd to zzz", "ZZZ")] {
            for state in [known, CurrencyRateState()] {
                #expect(notice(query, state) == ["No exchange rate for \(code)", "Not a supported currency code"])
            }
        }
    }

    @Test(arguments: [
        "", "{}", "[]", "[1]", #"[{"date":"2027-01-02","base":"USD","quote":"USD","rate":1}]"#,
        table.replacingOccurrences(of: "40}", with: "0}"), table.replacingOccurrences(of: "40}", with: "-40}"),
        table.replacingOccurrences(of: "40}", with: "null}"), table.replacingOccurrences(of: "1.0}", with: "1.1}"),
        table.replacingOccurrences(of: #""USD","quote":"UAH""#, with: #""EUR","quote":"UAH""#),
        table.replacingOccurrences(of: "IDR", with: "UAH"), table.replacingOccurrences(of: "2026-12-31", with: "yesterday"),
    ])
    func invalidRateTablesAreRefused(table: String) {
        #expect(throws: CurrencyRates.Problem.self) { try CurrencyRates.decode(Data(table.utf8), fetchedAt: Self.now) }
    }

    /// A fake Frankfurter, clock and file.
    final class RateServer: @unchecked Sendable {
        private let lock = NSLock()
        private var _requests: [URLRequest] = []
        private var _now = ConverterTests.now
        private var _answer: (status: Int, body: String)? = (200, ConverterTests.table)
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private var held = false
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ting-rates-\(UUID().uuidString)/rates.json")

        var requests: [URLRequest] { lock.withLock { _requests } }
        var now: Date { get { lock.withLock { _now } } set { lock.withLock { _now = newValue } } }
        /// nil: no connection.
        var answer: (status: Int, body: String)? { get { lock.withLock { _answer } } set { lock.withLock { _answer = newValue } } }

        func hold() { lock.withLock { held = true } }
        func release() {
            let all = lock.withLock { held = false; defer { waiting = [] }; return waiting }
            all.forEach { $0.resume() }
        }

        func store() -> CurrencyRateStore {
            CurrencyRateStore(file: file, now: { self.now }) { request in
                self.lock.withLock { self._requests.append(request) }
                await withCheckedContinuation { continuation in
                    let waits = self.lock.withLock { if self.held { self.waiting.append(continuation) }; return self.held }
                    if !waits { continuation.resume() }
                }
                guard let answer = self.answer else { throw URLError(.notConnectedToInternet) }
                return (Data(answer.body.utf8), HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!)
            }
        }

        deinit { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    }

    @Test func rateStoreSharesOneFixedRequestAndKeepsTheTableAfterARestart() async {
        let server = RateServer()
        let store = server.store()
        #expect(await store.current() == CurrencyRateState(), "no request on its own")
        #expect(server.requests.isEmpty)

        server.hold()
        async let first = store.updated()
        while server.requests.isEmpty { await Task.yield() }
        async let second = store.updated()
        for _ in 0..<50 { await Task.yield() }
        server.release()
        let both = await [first, second]
        let loaded = CurrencyRateState(rates: Self.rates, isLoading: false)
        #expect(both == [loaded, loaded])

        // The request has the base and nothing of a query.
        #expect(server.requests.count == 1)
        let request = server.requests[0]
        #expect(request.url?.absoluteString == "https://api.frankfurter.dev/v2/rates?base=USD")
        #expect(request.httpMethod == "GET" && request.httpBody == nil)
        #expect(request.allHTTPHeaderFields == ["Accept": "application/json", "Accept-Language": "en", "User-Agent": "Ting"])

        // Ting starts again: the saved table with its time, exact, and no request.
        let restarted = server.store()
        #expect(await restarted.current() == loaded)
        #expect(await restarted.updated() == loaded)
        #expect(server.requests.count == 1)

        // A broken file is only a lost cache.
        try? Data("broken".utf8).write(to: server.file)
        let repaired = server.store()
        #expect(await repaired.current().rates == nil)
        #expect(await repaired.updated() == loaded)
        #expect(await server.store().current() == loaded)
    }

    @Test func rateStoreRefreshesAfterTwelveHoursAndKeepsGoodRatesOnFailure() async {
        let server = RateServer()
        let store = server.store()
        // Nothing saved and no connection: unavailable, and no request for every key.
        server.answer = nil
        #expect(await store.updated() == CurrencyRateState(failed: true, isLoading: false))
        #expect(await store.updated() == CurrencyRateState(failed: true, isLoading: false))
        #expect(server.requests.count == 1)
        server.now += CurrencyRateStore.retryDelay
        #expect(await store.current() == CurrencyRateState(failed: true, isLoading: true))
        server.answer = (200, Self.table)
        let fetchedAt = server.now
        #expect(await store.updated().rates?.fetchedAt == fetchedAt)

        server.now = fetchedAt + CurrencyRateStore.maxAge - 1
        #expect(await store.updated().isLoading == false)
        #expect(server.requests.count == 2)

        // Twelve hours later each kind of failure keeps the old table, also in the file.
        server.now = fetchedAt + CurrencyRateStore.maxAge
        let old = await store.current()
        #expect(old.isLoading && old.rates?.fetchedAt == fetchedAt, "the old rates show at once")
        for (index, answer) in [nil, (503, Self.table), (200, "<html>"), (200, Self.table.replacingOccurrences(of: "40}", with: "0}"))].enumerated() {
            server.answer = answer
            let state = await store.updated()
            #expect(state.failed && !state.isLoading && state.rates?.fetchedAt == fetchedAt, "failure \(index)")
            #expect(server.requests.count == 3 + index)
            #expect(await server.store().current().rates?.fetchedAt == fetchedAt, "failure \(index)")
            server.now += CurrencyRateStore.retryDelay
        }

        server.answer = (200, Self.table.replacingOccurrences(of: "40}", with: "41}"))
        let fresh = await store.updated()
        #expect(!fresh.failed)
        #expect(fresh.rates?.table["UAH"]?.value == 41)
        // A clock that was set back does not keep the table forever.
        server.now = fetchedAt
        #expect(await store.current().isLoading)
    }
}
