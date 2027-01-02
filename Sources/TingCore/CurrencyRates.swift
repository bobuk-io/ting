// Currency conversion of launcha: the query, the reference rates of Frankfurter for currencies, the market prices of
// CoinLore for coins, and the store that fetches each of them when it is due and keeps its last valid table.
//
// Each source has one request, always the same, that asks for its whole table: the amount, the query and the chosen
// currencies never leave the Mac. Every cross-rate is calculated here, through the US dollar.
import Foundation

extension Converter {
    /// `500 usd in uah` or `0.05 btc in usdt`: an amount and two codes, in capitals.
    public struct CurrencyQuery: Equatable, Sendable {
        public var amount: Decimal
        public var from: String
        public var to: String

        /// The codes that are no supported currency or coin: other crypto, metals or a typo. No request is needed to say so.
        public var unknownCodes: [String] {
            (from == to ? [from] : [from, to]).filter { !CurrencyRates.currencies.contains($0) && !CoinRates.isCoin($0) }
        }

        /// A coin always has its price from CoinLore.
        public var needsCoins: Bool { CoinRates.isCoin(from) || CoinRates.isCoin(to) }
        /// CoinLore prices coins in dollars, so a coin needs Frankfurter only for another currency.
        public var needsCurrencies: Bool {
            !needsCoins || [from, to].contains { !CoinRates.isCoin($0) && $0 != CurrencyRates.base }
        }
    }

    /// What launcha shows for a currency query.
    public enum CurrencyAnswer: Equatable, Sendable {
        case result(Result)
        /// Nothing to copy: the rates are loading, are unavailable, or have no such currency.
        case notice(title: String, detail: String)
    }

    /// More digits would not stay exact in `Decimal`.
    static let maxCurrencyDigits = 24

    /// The currency conversion `query` asks for, or nil when it is not complete, is another conversion, or
    /// names no known currency at all: `2 cat in hat` stays a search.
    public static func currencyQuery(_ query: String) -> CurrencyQuery? {
        guard query.count <= maxLength else { return nil }
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        // `500 usd in uah` or `500usd in uah`.
        guard words.count == 3 || words.count == 4, connectors.contains(words[words.count - 2]) else { return nil }
        var scanner = Scanner(words[..<(words.count - 2)].joined(separator: " "))
        guard let amount = currencyAmount(&scanner), let from = currencyCode(scanner.rest),
              let to = currencyCode(words[words.count - 1]) else { return nil }
        let currency = CurrencyQuery(amount: amount, from: from, to: to)
        guard currency.unknownCodes.count < (from == to ? 1 : 2), evaluate(query) == nil else { return nil }
        return currency
    }

    private static func currencyAmount(_ scanner: inout Scanner) -> Decimal? {
        let negative = scanner.take("-") || scanner.take("−")
        if !negative { _ = scanner.take("+") }
        let whole = scanner.digits()
        let fraction = scanner.take(".") || scanner.take(",") ? scanner.digits() : ""
        guard let fraction, whole != nil || !fraction.isEmpty,
              (whole ?? "").count + fraction.count <= maxCurrencyDigits else { return nil }
        return Decimal(string: "\(negative ? "-" : "")\(whole ?? "0").\(fraction.isEmpty ? "0" : fraction)",
                       locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Three letters, or the longer code of a coin (`USDT`): another word of four letters is a search.
    private static func currencyCode(_ text: String) -> String? {
        let code = text.uppercased()
        return text.count == 3 && text.allSatisfy { $0.isASCII && $0.isLetter } || CoinRates.isCoin(code) ? code : nil
    }

    /// The answer to `query` with what is known now. Times are shown in `timeZone`.
    public static func answer(_ query: CurrencyQuery, _ state: ExchangeRateState, timeZone: TimeZone = .current) -> CurrencyAnswer {
        if !query.unknownCodes.isEmpty { return noRate(query.unknownCodes, "Not a supported currency code") }
        // What is missing, by source: a source that is not needed says nothing.
        var loading: [String] = [], unavailable: [String] = []
        func check<Table>(_ source: RateState<Table>, _ name: String, needed: Bool) {
            guard needed, source.rates == nil else { return }
            if source.isLoading { loading.append(name) } else { unavailable.append(name) }
        }
        check(state.coins, CoinRates.sourceName, needed: query.needsCoins)
        check(state.currencies, CurrencyRates.sourceName, needed: query.needsCurrencies)
        if !unavailable.isEmpty {
            return .notice(title: "Exchange rates unavailable",
                           detail: "\(unavailable.joined(separator: " and ")) did not answer. Try again later.")
        }
        if !loading.isEmpty {
            return .notice(title: "Loading exchange rates…", detail: "Reference rates from \(loading.joined(separator: " and "))")
        }

        func dollars(_ code: String) -> Dollars? {
            if CoinRates.isCoin(code) { return state.coins.rates?.prices[code].map { Dollars(dollars: $0, units: 1) } }
            if !query.needsCurrencies { return Dollars(dollars: 1, units: 1) }
            return state.currencies.rates?.table[code].map { Dollars(dollars: 1, units: $0.value) }
        }
        let missing = [query.from, query.to].filter { dollars($0) == nil }
        guard missing.isEmpty, let from = dollars(query.from), let to = dollars(query.to),
              let amount = Dollars.convert(query.amount, from, to), let unit = Dollars.convert(1, from, to) else {
            return noRate(missing, "Not in the current Frankfurter table")
        }
        // Only the two numbers shown are rounded, each once.
        let value: String, unitRate: String
        if CoinRates.isCoin(query.to) {
            (value, unitRate) = (amount.rounded(significant: coinDigits), unit.rounded(significant: coinDigits))
        } else {
            (value, unitRate) = (amount.rounded(places: 2), unit.rounded(places: max(2, 5 - unit.orderOfMagnitude)))
        }
        // The rate, then each source with its time. Short lines: launcha cuts one that is wider than its row.
        let moment = DateFormatter()
        moment.locale = Locale(identifier: "en_US_POSIX")
        moment.calendar = Calendar(identifier: .gregorian)
        moment.timeZone = timeZone
        moment.dateFormat = "yyyy-MM-dd HH:mm"
        var lines = ["1 \(query.from) = \(unitRate) \(query.to)"]
        if query.needsCoins, let coins = state.coins.rates {
            lines.append("\(CoinRates.sourceName) · \(state.coins.failed ? "cached " : "")snapshot \(moment.string(from: coins.syncedAt))")
        }
        if query.needsCurrencies, let rates = state.currencies.rates, let day = rates.day(of: query) {
            lines.append("\(CurrencyRates.sourceName) · \(state.currencies.failed ? "cached " : "")\(day)")
            lines.append("\(CurrencyRates.sourceName) · retrieved \(moment.string(from: rates.fetchedAt))")
        }
        return .result(Result(value: value, display: "\(value) \(query.to)", detail: lines.joined(separator: "\n")))
    }

    /// An amount of a coin has at most this many significant digits, however small it is.
    private static let coinDigits = 8

    private static func noRate(_ codes: [String], _ reason: String) -> CurrencyAnswer {
        let names = codes.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: " and ")
        return .notice(title: "No exchange rate for \(names)", detail: reason)
    }
}

/// What one unit of a currency is worth: `dollars` US dollars for `units` of it. A fraction, so that a rate such as 40
/// UAH for a dollar is never turned into a rounded 0.025.
private struct Dollars {
    var dollars: Decimal
    var units: Decimal

    /// Multiplied first: 500 EUR at 0.8 and 40 is exact. nil when it does not fit in a `Decimal`.
    static func convert(_ amount: Decimal, _ from: Dollars, _ to: Dollars) -> Decimal? {
        let result = amount * from.dollars * to.units / (from.units * to.dollars)
        return result.isFinite ? result : nil
    }
}

private extension Decimal {
    /// The place of the first digit that is not zero: 2 for 400, -3 for 0.004.
    var orderOfMagnitude: Int { isZero ? 0 : magnitude.significand.description.count - 1 + exponent }

    /// Plain digits without grouping or zeros at the end: `20000`, `12.5`.
    func rounded(places: Int) -> String {
        var source = self
        var result = Decimal()
        NSDecimalRound(&result, &source, places, .plain)
        return result.isZero ? "0" : result.description
    }

    func rounded(significant digits: Int) -> String { rounded(places: digits - 1 - orderOfMagnitude) }
}

/// A valid table of Frankfurter: how much of each currency one US dollar buys.
public struct CurrencyRates: Equatable, Sendable {
    /// One row of the response, and of the saved file.
    public struct Row: Codable, Equatable, Sendable {
        public var date: String
        public var base: String
        public var quote: String
        public var rate: Decimal
    }

    public enum Problem: Error, Equatable {
        case badStatus, tooLarge, malformed, invalidRate(String)
    }

    struct Rate: Equatable, Sendable {
        var value: Decimal
        /// The day of the rate, `2027-01-02`. Currencies of one table can have different days.
        var date: String
    }

    static let base = "USD"
    static let sourceName = "Frankfurter"

    /// The codes of type `currency` in the table of Frankfurter v2 (`/v2/currencies`). The table itself does not
    /// say which of its codes are crypto (`BTC`) or metals (`XAU`); those are left out. Coins come from `CoinRates`.
    public static let currencies = Set("""
        AED AFN ALL AMD ANG AOA ARS AUD AWG AZN BAM BBD BDT BHD BIF BMD BND BOB BRL BSD BTN BWP BYN BZD CAD CDF CHF \
        CLP CMD CNH CNY COP CRC CUP CVE CZK DJF DKK DOP DZD EGP ERN ETB EUR FJD FKP GBP GEL GGP GHS GIP GMD GNF GTQ \
        GYD HKD HNL HTG HUF IDR ILS IMP INR IQD IRR ISK JEP JMD JOD JPY KES KGS KHR KMF KPW KRW KWD KYD KZT LAK LBP \
        LKR LRD LSL LYD MAD MDL MGA MKD MMK MNT MOP MRU MUR MVR MWK MXN MYR MZN NAD NGN NIO NOK NPR NZD OMR PAB PEN \
        PGK PHP PKR PLN PYG QAR RON RSD RUB RWF SAR SBD SCR SDG SEK SGD SHP SLE SOS SRD SSP STN SVC SYP SZL THB TJS \
        TMT TND TOP TRY TTD TWD TZS UAH UGX USD UYU UZS VES VND VUV WST XAF XCD XCG XDR XOF XPF YER ZAR ZMW ZWG
        """.split(separator: " ").map(String.init))

    let table: [String: Rate]
    public let fetchedAt: Date

    /// Throws when any currency row is not valid: a table is taken whole or not at all.
    public init(rows: [Row], fetchedAt: Date) throws {
        var table: [String: Rate] = [:]
        for row in rows where Self.currencies.contains(row.quote) {
            guard row.base == Self.base, table[row.quote] == nil,
                  row.date.wholeMatch(of: #/[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])/#) != nil else { throw Problem.malformed }
            guard row.rate.isFinite, row.rate > 0, row.quote != Self.base || row.rate == 1 else { throw Problem.invalidRate(row.quote) }
            table[row.quote] = Rate(value: row.rate, date: row.date)
        }
        guard let latest = table.filter({ $0.key != Self.base }).values.map(\.date).max() else { throw Problem.malformed }
        if table[Self.base] == nil { table[Self.base] = Rate(value: 1, date: latest) }
        self.table = table
        self.fetchedAt = fetchedAt
    }

    /// Reads a response of `endpoint`.
    public static func decode(_ data: Data, fetchedAt: Date) throws -> CurrencyRates {
        guard let rows = try? JSONDecoder().decode([Row].self, from: data) else { throw Problem.malformed }
        return try CurrencyRates(rows: rows, fetchedAt: fetchedAt)
    }

    /// The day of the rates of `query`. The dollar is the base of the table and has no day of its own; a cross-rate is
    /// as old as its older half.
    func day(of query: Converter.CurrencyQuery) -> String? {
        [query.from, query.to].filter { $0 != Self.base }.compactMap { table[$0]?.date }.min() ?? table[Self.base]?.date
    }
}

/// The saved file: the rows as they came, checked again when they are read.
extension CurrencyRates: Codable {
    private enum CodingKeys: String, CodingKey { case fetchedAt, rates }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(rows: container.decode([Row].self, forKey: .rates), fetchedAt: container.decode(Date.self, forKey: .fetchedAt))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(fetchedAt, forKey: .fetchedAt)
        let rows = table.sorted { $0.key < $1.key }.map { Row(date: $0.value.date, base: Self.base, quote: $0.key, rate: $0.value.value) }
        try container.encode(rows, forKey: .rates)
    }
}

/// A valid snapshot of CoinLore: the market price of each supported coin in US dollars. USDT and USDC have one too; they
/// are never taken for a dollar.
public struct CoinRates: Equatable, Sendable {
    public enum Problem: Error, Equatable { case malformed, invalidPrice(String) }

    static let sourceName = "CoinLore"

    /// The supported coins with their fixed numbers in CoinLore, in the order of the request.
    static let coins: [(code: String, id: String)] = [
        ("BTC", "90"), ("ETH", "80"), ("USDT", "518"), ("USDC", "33285"), ("BNB", "2710"), ("SOL", "48543"),
        ("XRP", "58"), ("TON", "54683"), ("DOGE", "2"), ("ADA", "257"), ("TRX", "2713"), ("LTC", "1"),
    ]
    private static let codes = Set(coins.map(\.code))

    static func isCoin(_ code: String) -> Bool { codes.contains(code) }

    /// US dollars for one coin.
    let prices: [String: Decimal]
    /// When CoinLore took the prices (`meta.synced_at`).
    public let syncedAt: Date
    public let fetchedAt: Date

    /// Throws when any coin has no valid price: a snapshot is taken whole or not at all.
    init(prices: [String: Decimal], syncedAt: Date, fetchedAt: Date) throws {
        for (code, _) in Self.coins {
            guard let price = prices[code], price.isFinite, price > 0 else { throw Problem.invalidPrice(code) }
        }
        self.prices = prices.filter { Self.isCoin($0.key) }
        self.syncedAt = syncedAt
        self.fetchedAt = fetchedAt
    }

    private struct Response: Decodable {
        struct Coin: Decodable {
            var id: String
            /// Decimal text, so that no digit is lost; null when CoinLore has no price.
            var prices: [String: String?]
        }
        struct Meta: Decodable {
            var syncedAt: String
            private enum CodingKeys: String, CodingKey { case syncedAt = "synced_at" }
        }
        var data: [String: Coin]
        var meta: Meta
    }

    /// Reads a response of `endpoint`.
    public static func decode(_ data: Data, fetchedAt: Date) throws -> CoinRates {
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              let syncedAt = try? Date(response.meta.syncedAt, strategy: .iso8601) else { throw Problem.malformed }
        var prices: [String: Decimal] = [:]
        for (code, id) in coins {
            // The number names the coin; CoinLore may rename its symbol.
            guard let coin = response.data[id], coin.id == id else { throw Problem.malformed }
            guard let text = coin.prices[CurrencyRates.base] ?? nil, text.wholeMatch(of: #/[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?/#) != nil,
                  let price = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else { throw Problem.invalidPrice(code) }
            prices[code] = price
        }
        return try CoinRates(prices: prices, syncedAt: syncedAt, fetchedAt: fetchedAt)
    }
}

/// The saved file: the prices as text, checked again when they are read.
extension CoinRates: Codable {
    private enum CodingKeys: String, CodingKey { case fetchedAt, syncedAt, prices }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let prices = try container.decode([String: String].self, forKey: .prices)
            .compactMapValues { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
        try self.init(prices: prices, syncedAt: container.decode(Date.self, forKey: .syncedAt),
                      fetchedAt: container.decode(Date.self, forKey: .fetchedAt))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(fetchedAt, forKey: .fetchedAt)
        try container.encode(syncedAt, forKey: .syncedAt)
        try container.encode(prices.mapValues(\.description), forKey: .prices)
    }
}

/// What launcha knows about one source.
public struct RateState<Table: Equatable & Sendable>: Equatable, Sendable {
    public var rates: Table?
    /// The last update did not work; `rates` are the ones from before, when there are any.
    public var failed: Bool
    /// An update runs, or is due and `updated()` starts it.
    public var isLoading: Bool

    public init(rates: Table? = nil, failed: Bool = false, isLoading: Bool = true) {
        self.rates = rates
        self.failed = failed
        self.isLoading = isLoading
    }
}

public typealias CurrencyRateState = RateState<CurrencyRates>
public typealias CoinRateState = RateState<CoinRates>

/// What launcha knows about both sources. Neither changes the other.
public struct ExchangeRateState: Equatable, Sendable {
    public var currencies: CurrencyRateState
    public var coins: CoinRateState

    public init(currencies: CurrencyRateState = CurrencyRateState(), coins: CoinRateState = CoinRateState()) {
        self.currencies = currencies
        self.coins = coins
    }
}

/// A source of rates: its one request, its times and how to read its answer.
public protocol RateTable: Codable, Equatable, Sendable {
    static var endpoint: URL { get }
    /// A table older than this is fetched again by the next query that needs it.
    static var maxAge: TimeInterval { get }
    /// After a failure, typing on does not send a request for every key.
    static var retryDelay: TimeInterval { get }
    /// Whether an attempt without an answer is saved, so that `retryDelay` also holds after Ting starts again.
    static var savesFailures: Bool { get }
    static func decode(_ data: Data, fetchedAt: Date) throws -> Self
    var fetchedAt: Date { get }
}

extension CurrencyRates: RateTable {
    public static let endpoint = URL(string: "https://api.frankfurter.dev/v2/rates?base=USD")!
    public static let maxAge: TimeInterval = 12 * 3_600
    public static let retryDelay: TimeInterval = 30
    public static let savesFailures = false
}

extension CoinRates: RateTable {
    /// All the coins at once, whichever one is asked for.
    public static let endpoint = URL(string: "https://api.coinlore.net/api/v2/price/?ids=" + coins.map(\.id).joined(separator: ","))!
    /// At most one attempt in five minutes, whether it works or not.
    public static let maxAge: TimeInterval = 5 * 60
    public static let retryDelay: TimeInterval = 5 * 60
    public static let savesFailures = true
}

public typealias CurrencyRateStore = RateStore<CurrencyRates>
public typealias CoinRateStore = RateStore<CoinRates>

/// The stores of both sources. Each has its own file, times and failures.
public struct ExchangeRateStores: Sendable {
    public let currencies: CurrencyRateStore
    public let coins: CoinRateStore

    public init(currencies: CurrencyRateStore, coins: CoinRateStore) {
        self.currencies = currencies
        self.coins = coins
    }
}

/// The last valid table of one source, in memory and in one file. All disk access and requests start here, off the main
/// actor.
public actor RateStore<Table: RateTable> {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public static var endpoint: URL { Table.endpoint }
    public static var maxAge: TimeInterval { Table.maxAge }
    public static var retryDelay: TimeInterval { Table.retryDelay }
    /// The table of Frankfurter is about 13 KB, that of CoinLore about 1 KB.
    public static var maxResponseSize: Int { 1 << 20 }

    private let file: URL
    private let now: @Sendable () -> Date
    private let transport: Transport
    private var rates: Table?
    private var failedAt: Date?
    private var hasReadFile = false
    private var update: Task<RateState<Table>, Never>?

    public init(file: URL, now: @escaping @Sendable () -> Date = { Date() }, transport: @escaping Transport) {
        self.file = file
        self.now = now
        self.transport = transport
    }

    /// The same for every query. It names neither Ting's version nor the languages of the Mac.
    public static var request: URLRequest {
        var request = URLRequest(url: endpoint)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        request.setValue("Ting", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// What is known now, without a request: the table in memory, or else the saved one.
    public func current() -> RateState<Table> {
        if !hasReadFile {
            hasReadFile = true
            // An unreadable file is only a lost cache: the next update replaces it.
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let saved = (try? Data(contentsOf: file)).flatMap { try? decoder.decode(SavedRates<Table>.self, from: $0) }
            rates = saved?.rates
            failedAt = saved?.failedAt
        }
        return RateState(rates: rates, failed: failedAt != nil, isLoading: update != nil || isDue)
    }

    /// The state after an update, when one is due. Callers at the same time share one request; it goes on when a
    /// caller stops waiting.
    public func updated() async -> RateState<Table> {
        let state = current()
        if let update { return await update.value }
        guard state.isLoading else { return state }
        let task = Task { await self.fetch() }
        update = task
        return await task.value
    }

    private var isDue: Bool {
        // A time in the future comes from a clock that was set back.
        if let failedAt, (0..<Self.retryDelay).contains(now().timeIntervalSince(failedAt)) { return false }
        guard let rates else { return true }
        return !(0..<Self.maxAge).contains(now().timeIntervalSince(rates.fetchedAt))
    }

    private func fetch() async -> RateState<Table> {
        // Saved before the request: Ting may quit before the answer.
        if Table.savesFailures { save(failedAt: now()) }
        do {
            let (data, response) = try await transport(Self.request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CurrencyRates.Problem.badStatus }
            guard data.count <= Self.maxResponseSize else { throw CurrencyRates.Problem.tooLarge }
            rates = try Table.decode(data, fetchedAt: now())
            failedAt = nil
            save(failedAt: nil)
        } catch {
            failedAt = now()
            if Table.savesFailures { save(failedAt: failedAt) }
        }
        update = nil
        return current()
    }

    /// Without the file the rates stay in memory until Ting quits.
    private func save(failedAt: Date?) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        if let saved = try? encoder.encode(SavedRates(rates: rates, failedAt: failedAt)) { try? SafeFile.write(saved, to: file) }
    }
}

/// The file of a store: the table itself, with the time of a failed attempt beside its fields.
private struct SavedRates<Table: RateTable>: Codable {
    var rates: Table?
    var failedAt: Date?

    private enum CodingKeys: String, CodingKey { case failedAt }

    init(rates: Table?, failedAt: Date?) {
        self.rates = rates
        self.failedAt = failedAt
    }

    init(from decoder: Decoder) throws {
        rates = try? Table(from: decoder)
        failedAt = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Date.self, forKey: .failedAt)
    }

    func encode(to encoder: Encoder) throws {
        try rates?.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(failedAt, forKey: .failedAt)
    }
}
