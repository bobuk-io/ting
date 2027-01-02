// Currency conversion of launcha: the query, the reference rates of Frankfurter with USD as their base, and
// the store that fetches them at most every 12 hours and keeps the last valid table.
//
// The one request is always the same and asks for the whole table: the amount, the query and the chosen
// currencies never leave the Mac. Every cross-rate is calculated here.
import Foundation

extension Converter {
    /// `500 usd in uah`: an amount and two three-letter codes, in capitals.
    public struct CurrencyQuery: Equatable, Sendable {
        public var amount: Decimal
        public var from: String
        public var to: String

        /// The codes that are no supported currency: crypto, metals or a typo. No request is needed to say so.
        public var unknownCodes: [String] {
            (from == to ? [from] : [from, to]).filter { !CurrencyRates.currencies.contains($0) }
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

    private static func currencyCode(_ text: String) -> String? {
        text.count == 3 && text.allSatisfy { $0.isASCII && $0.isLetter } ? text.uppercased() : nil
    }

    /// The answer to `query` with what is known now.
    public static func answer(_ query: CurrencyQuery, _ state: CurrencyRateState) -> CurrencyAnswer {
        if !query.unknownCodes.isEmpty { return noRate(query.unknownCodes, "Not a supported currency code") }
        guard let rates = state.rates else {
            return state.isLoading
                ? .notice(title: "Loading exchange rates…", detail: "Reference rates from Frankfurter")
                : .notice(title: "Exchange rates unavailable", detail: "Frankfurter did not answer. Try again later.")
        }
        let missing = [query.from, query.to].filter { rates.table[$0] == nil }
        guard missing.isEmpty, let conversion = rates.convert(query) else {
            return noRate(missing, "Not in the current Frankfurter table")
        }
        let date = state.failed ? "cached \(conversion.date)" : conversion.date
        return .result(Result(value: conversion.amount, display: "\(conversion.amount) \(query.to)",
                              detail: "1 \(query.from) = \(conversion.unitRate) \(query.to) · Frankfurter · \(date)"))
    }

    private static func noRate(_ codes: [String], _ reason: String) -> CurrencyAnswer {
        let names = codes.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: " and ")
        return .notice(title: "No exchange rate for \(names)", detail: reason)
    }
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

    /// The codes of type `currency` in the table of Frankfurter v2 (`/v2/currencies`). The table itself does not
    /// say which of its codes are crypto (`BTC`) or metals (`XAU`); those are left out.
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

    /// Reads a response of `CurrencyRateStore.endpoint`.
    public static func decode(_ data: Data, fetchedAt: Date) throws -> CurrencyRates {
        guard let rows = try? JSONDecoder().decode([Row].self, from: data) else { throw Problem.malformed }
        return try CurrencyRates(rows: rows, fetchedAt: fetchedAt)
    }

    struct Conversion: Equatable {
        /// Two decimal places at most, no grouping: `20000`, `12.5`.
        var amount: String
        var unitRate: String
        var date: String
    }

    /// nil when a rate is missing. Only the amount shown is rounded, never a rate in between.
    func convert(_ query: Converter.CurrencyQuery) -> Conversion? {
        guard let from = table[query.from], let to = table[query.to] else { return nil }
        // Multiplied first: 500 EUR at 0.8 and 40 is exact.
        let amount = query.amount * to.value / from.value
        let unit = to.value / from.value
        guard amount.isFinite, unit.isFinite else { return nil }
        let magnitude = Int(Foundation.floor(Foundation.log10(Calculator.double(unit))))
        // The dollar is the base of the table and has no day of its own; a cross-rate is as old as its older half.
        let days = [query.from, query.to].filter { $0 != Self.base }.compactMap { table[$0]?.date }
        return Conversion(amount: Self.rounded(amount, 2), unitRate: Self.rounded(unit, max(2, 5 - magnitude)),
                          date: days.min() ?? from.date)
    }

    private static func rounded(_ value: Decimal, _ places: Int) -> String {
        var source = value
        var result = Decimal()
        NSDecimalRound(&result, &source, places, .plain)
        return result.isZero ? "0" : result.description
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

/// What launcha knows about the rates.
public struct CurrencyRateState: Equatable, Sendable {
    public var rates: CurrencyRates?
    /// The last update did not work; `rates` are the ones from before, when there are any.
    public var failed: Bool
    /// An update runs, or is due and `update()` starts it.
    public var isLoading: Bool

    public init(rates: CurrencyRates? = nil, failed: Bool = false, isLoading: Bool = true) {
        self.rates = rates
        self.failed = failed
        self.isLoading = isLoading
    }
}

/// The last valid table, in memory and in one file. All disk access and requests start here, off the main actor.
public actor CurrencyRateStore {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public static let endpoint = URL(string: "https://api.frankfurter.dev/v2/rates?base=USD")!
    /// A table older than this is fetched again by the next currency query.
    public static let maxAge: TimeInterval = 12 * 3_600
    /// After a failure, typing on does not send a request for every key.
    public static let retryDelay: TimeInterval = 30
    /// The table is about 13 KB.
    public static let maxResponseSize = 1 << 20

    private let file: URL
    private let now: @Sendable () -> Date
    private let transport: Transport
    private var rates: CurrencyRates?
    private var failedAt: Date?
    private var hasReadFile = false
    private var update: Task<CurrencyRateState, Never>?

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
    public func current() -> CurrencyRateState {
        if !hasReadFile {
            hasReadFile = true
            // An unreadable file is only a lost cache: the next update replaces it.
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            rates = (try? Data(contentsOf: file)).flatMap { try? decoder.decode(CurrencyRates.self, from: $0) }
        }
        return CurrencyRateState(rates: rates, failed: failedAt != nil, isLoading: update != nil || isDue)
    }

    /// The state after an update, when one is due. Callers at the same time share one request; it goes on when a
    /// caller stops waiting.
    public func updated() async -> CurrencyRateState {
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

    private func fetch() async -> CurrencyRateState {
        do {
            let (data, response) = try await transport(Self.request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CurrencyRates.Problem.badStatus }
            guard data.count <= Self.maxResponseSize else { throw CurrencyRates.Problem.tooLarge }
            let fresh = try CurrencyRates.decode(data, fetchedAt: now())
            rates = fresh
            failedAt = nil
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            // Without the file the rates stay in memory until Ting quits.
            if let saved = try? encoder.encode(fresh) { try? SafeFile.write(saved, to: file) }
        } catch {
            failedAt = now()
        }
        update = nil
        return current()
    }
}
