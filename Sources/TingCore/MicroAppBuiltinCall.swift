import Foundation

/// A function of Ting that a `call` step runs: `call: lingva:translate`. A library name is
/// kebab-case and never holds a `:`, so a built-in call cannot hide or replace a library.
public enum MicroAppBuiltinCall: String, CaseIterable, Sendable {
    /// The languages set up in Lingva, as a JSON list of `code` and `name`.
    case lingvaLanguages = "lingva:languages"
    /// Translates with Lingva's engine: into one language, or into all of Lingva's.
    case lingvaTranslate = "lingva:translate"

    /// `true` for a `call` value that can only mean a built-in call, known or not.
    public static func isBuiltinName(_ name: String) -> Bool { name.contains(":") }

    /// The names a step can give in `params`; every one is optional.
    public var params: [String] {
        switch self {
        case .lingvaLanguages: []
        case .lingvaTranslate: ["text", "from", "to"]
        }
    }

    /// The params that hold a language code: a literal one is checked with the file.
    public var languageParams: [String] {
        switch self {
        case .lingvaLanguages: []
        case .lingvaTranslate: ["from", "to"]
        }
    }

    public struct InvalidArgument: Error, Equatable, Sendable, CustomStringConvertible {
        public var description: String
    }

    static let languageHint = "a language code such as `en`, `uk` or `zh-Hant`"

    /// The request of one run. `arguments` holds only the params that the step writes, with their
    /// variables filled in; `input` is the step's input, the default `text`.
    ///
    /// A written `to` or `from` that turns out empty is an error, not "left out": leaving `to` out
    /// means every language, so an empty variable would send the text more often and change the
    /// output from text to JSON. The messages never quote a value, which can be the person's text.
    public func request(arguments: [String: String], input: String) throws -> MicroAppBuiltinRequest {
        switch self {
        case .lingvaLanguages:
            return .lingvaLanguages
        case .lingvaTranslate:
            func language(_ name: String) throws -> LingvaLanguage? {
                guard let value = arguments[name] else { return nil }
                guard let language = LingvaLanguage(validating: value) else {
                    throw InvalidArgument(description: "`\(name)` of `\(rawValue)` is not \(Self.languageHint)")
                }
                return language
            }
            let text = arguments["text"] ?? input
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw InvalidArgument(description: "`\(rawValue)` has no text to translate")
            }
            return .lingvaTranslate(text: text, from: try language("from"), to: try language("to"))
        }
    }
}

/// A checked built-in call, ready for the app.
public enum MicroAppBuiltinRequest: Equatable, Sendable {
    case lingvaLanguages
    /// `from` nil: the engine detects it. `to` nil: every language of Lingva, as a JSON object.
    case lingvaTranslate(text: String, from: LingvaLanguage?, to: LingvaLanguage?)
}

extension MicroApp {
    /// `true` when a step, also of a called library, is a built-in call. Only Ting itself can run it.
    public var usesBuiltinCalls: Bool { allSteps.contains { $0.builtinCall != nil } }

    /// `true` when a step, also of a called library, hands text to Lingva's engine. The approval of
    /// such a micro-app holds for one engine only: see `MicroAppEntry.approvalHash(translationEngine:)`.
    public var translates: Bool {
        allSteps.contains { $0.builtinCall == .lingvaTranslate }
    }
}

extension MicroAppEntry {
    /// The hash an approval of this file is stored under. Lingva's engine decides who gets the text
    /// of a translating micro-app, and it is chosen in Settings, outside the reviewed file; so it is
    /// part of the hash, and another engine asks again. All other micro-apps keep `contentHash`, and
    /// with it their approvals. An unknown engine gives an empty hash, which is never approved.
    public func approvalHash(translationEngine: LingvaSettings.Engine?) -> String {
        guard let app, app.translates, !contentHash.isEmpty else { return contentHash }
        guard let translationEngine else { return "" }
        return MicroAppApprovals.hash(Data("\(contentHash)\n\(MicroAppBuiltinCall.lingvaTranslate.rawValue)\n\(translationEngine.rawValue)".utf8))
    }
}

extension LingvaSettings.Engine {
    /// Where a translating micro-app sends its text, for the approval.
    public var microAppReview: String {
        switch self {
        case .deepl, .google: "text with \(title), which receives it; another engine in Settings › Lingva asks again"
        case .apple: "text with Apple on this Mac; another engine in Settings › Lingva asks again"
        case .mock: "text with the built-in test table; another engine in Settings › Lingva asks again"
        }
    }
}
