// The Lingva side of `call: lingva:languages` and `call: lingva:translate` in micro-apps. It uses the engine,
// key and languages of Settings, and translates the text exactly as given: the layout fix, the spelling
// correction and the synonyms belong to the panel, where the person sees and can undo them.
import Foundation
import TingCore

@MainActor
final class LingvaMicroCalls {
    /// Requests of one call on their way at the same time.
    static let maxConcurrent = 4
    /// Each language is one more request with the whole text.
    static let maxLanguages = 24

    private let store: LingvaStore
    private let makeEngine: (LingvaSettings, [LingvaLanguage]) -> any LingvaEngine

    init(store: LingvaStore,
         makeEngine: @escaping (LingvaSettings, [LingvaLanguage]) -> any LingvaEngine = { $0.translationEngine(languages: $1) }) {
        self.store = store
        self.makeEngine = makeEngine
    }

    /// `approvedEngine`: the engine named in the approval this run started with.
    func run(_ request: MicroAppBuiltinRequest, approvedEngine: LingvaSettings.Engine?) async throws -> String {
        guard store.settings.enabled else { throw LingvaFailure("Lingva is off. Turn it on in Settings › Lingva") }
        switch request {
        case .lingvaLanguages:
            let items = try configuredLanguages().map {
                "{\"code\":\(MicroAppJSON.quote($0.code)),\"name\":\(MicroAppJSON.quote($0.name))}"
            }
            return "[" + items.joined(separator: ",") + "]"
        case .lingvaTranslate(let text, let from, let to):
            return try await translate(text, from: from, to: to, approvedEngine: approvedEngine)
        }
    }

    /// Lingva's languages in row order. Settings decode any text as a language, so a wrong code in config.json
    /// is reported here instead of being sent to an engine.
    private func configuredLanguages() throws -> [LingvaLanguage] {
        let languages = store.languages
        guard languages.allSatisfy({ LingvaLanguage(validating: $0.code) != nil }) else {
            throw LingvaFailure("Settings › Lingva has a language with a wrong code. Remove it there")
        }
        return languages
    }

    // MARK: Translation

    private func translate(_ text: String, from: LingvaLanguage?, to: LingvaLanguage?,
                           approvedEngine: LingvaSettings.Engine?) async throws -> String {
        // One language needs no list, so a wrong code in it does not matter then.
        let targets = try to.map { [$0] } ?? configuredLanguages()
        guard targets.count <= Self.maxLanguages else {
            throw LingvaFailure("Lingva has more than \(Self.maxLanguages) languages. Give `to` in the step")
        }
        let settings = store.settings
        // The local guess needs at least one language. When no configured code is valid, `to` was given.
        let valid = store.languages.filter { LingvaLanguage(validating: $0.code) != nil }
        let known = valid.isEmpty ? targets : valid
        var source = from
        if source == nil, settings.engine == .apple {
            // Apple does not detect the source. Lingva's own guess answers only with a configured language, so
            // alone it would take a Russian text for English when English is the only row.
            let detected = LingvaGuess.detect(text)
            source = detected ?? LingvaGuess.guess(text, among: known)
            // Unsure, and the guess says that there is nothing to translate: ask instead of passing the text on.
            if detected == nil, let to, source == to {
                throw LingvaFailure("Apple: the language of the text is not clear. Give `from` in the step")
            }
        }
        // Asked before the key: a run that may not send anything should not open the Keychain either.
        try Self.check(store, approvedEngine)
        let key = store.apiKey
        guard !key.isEmpty || !settings.engine.needsKey else {
            throw LingvaFailure("\(settings.engine.title) needs an API key. Add it in Settings › Lingva")
        }
        let job = Job(store: store, approvedEngine: approvedEngine,
                      client: makeEngine(settings, known), key: key, text: text, source: source)
        do {
            if let to {
                let result = try await job.translation(to: to).text
                try Task.checkCancellation()
                return result
            }
            let rows = try await Self.translations(job, into: targets)
            try Task.checkCancellation()
            // In row order, for a person who reads the JSON; `entries` of a `json` step sorts by code.
            let items = targets.compactMap { language in
                rows[language].map { "\(MicroAppJSON.quote(language.code)):\(MicroAppJSON.quote($0))" }
            }
            return "{" + items.joined(separator: ",") + "}"
        } catch {
            // URLSession reports a stopped run as its own error.
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw Self.shown(error, engine: settings.engine)
        }
    }

    /// Every row or none: the first failure leaves the group, which cancels the requests still on their way.
    private static func translations(_ job: Job, into targets: [LingvaLanguage]) async throws -> [LingvaLanguage: String] {
        try await withThrowingTaskGroup(of: Row.self) { group in
            var waiting = targets.makeIterator()
            for _ in 0..<maxConcurrent {
                guard let language = waiting.next() else { break }
                group.addTask { try await job.translation(to: language) }
            }
            var rows: [LingvaLanguage: String] = [:]
            while let row = try await group.next() {
                rows[row.language] = row.text
                if let language = waiting.next() { group.addTask { try await job.translation(to: language) } }
            }
            return rows
        }
    }

    /// Before every request: the text goes only to the engine the person approved for this micro-app, also when
    /// Settings change while a question of the run is open or between two rows.
    fileprivate static func check(_ store: LingvaStore, _ approvedEngine: LingvaSettings.Engine?) throws {
        guard store.settings.enabled else { throw LingvaFailure("Lingva is off. Turn it on in Settings › Lingva") }
        guard let approvedEngine, store.settings.engine == approvedEngine else {
            throw LingvaFailure("Lingva's engine changed. Start the micro-app again to review it")
        }
    }

    /// The error for the result panel, without words of the server, which can repeat the text.
    private static func shown(_ error: Error, engine: LingvaSettings.Engine) -> LingvaFailure {
        switch error {
        case let failure as LingvaFailure: LingvaFailure(failure.summary)
        case let error as URLError where error.code == .timedOut: LingvaFailure("\(engine.title) did not answer in time")
        case is URLError: LingvaFailure("\(engine.title) cannot be reached")
        default: LingvaFailure("\(engine.title) could not translate the text")
        }
    }

    private struct Row: Sendable {
        var language: LingvaLanguage
        var text: String
    }

    /// What the requests of one call share. A class, so that a child task captures a reference and not an
    /// `any LingvaEngine`: see `LingvaModel.translation` for what Swift 6.4.2's optimizer does with that.
    @MainActor
    private final class Job {
        let store: LingvaStore
        let approvedEngine: LingvaSettings.Engine?
        let client: any LingvaEngine
        let key: String
        let text: String
        /// nil: the engine detects it.
        let source: LingvaLanguage?

        init(store: LingvaStore, approvedEngine: LingvaSettings.Engine?, client: any LingvaEngine, key: String,
             text: String, source: LingvaLanguage?) {
            self.store = store
            self.approvedEngine = approvedEngine
            self.client = client
            self.key = key
            self.text = text
            self.source = source
        }

        /// The text in `language`; the text itself when it is in that language already.
        func translation(to language: LingvaLanguage) async throws -> Row {
            if source == language { return Row(language: language, text: text) }
            try Task.checkCancellation()
            try LingvaMicroCalls.check(store, approvedEngine)
            let result = try await client.translate(text, to: language, from: source, key: key)
            // The source is known only from the answer, never from a local guess: a guess can only name a
            // configured language, and a wrong one would return the text untranslated.
            let isSource = source == nil && result.detected.map { Self.names($0, language) } == true
            return Row(language: language, text: isSource ? text : result.text)
        }

        /// Whether a detected code ("EN", "zh-CN") is `language`. DeepL says "ZH" for both scripts of Chinese;
        /// then the engine's text stands, which is in the script asked for.
        private static func names(_ detected: String, _ language: LingvaLanguage) -> Bool {
            if language.base == "zh", !detected.contains("-"), !detected.contains("_") { return false }
            return LingvaLanguage(detected) == language
        }
    }
}
