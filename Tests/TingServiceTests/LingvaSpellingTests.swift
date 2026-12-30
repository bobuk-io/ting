import AppKit
import XCTest
import TingCore
@testable import Ting

@MainActor
final class LingvaSpellingTests: XCTestCase {
    private let polish = LingvaLanguage("pl")

    /// The recognizer reads "preciesldy" as Polish; only the English checker can fix it.
    func testATypoTheGuessCannotFixGoesToTheLanguageThatCan() async throws {
        guard let polishCode = LingvaSpelling.code(for: polish), let english = LingvaSpelling.code(for: .en) else { throw XCTSkip("no checkers") }
        try await waitForCheckers(of: "preciesldy", misspelledIn: polishCode, correctedIn: english)
        let (source, correction) = LingvaSpelling.correct("preciesldy", guess: polish, among: [.en, polish])
        XCTAssertEqual(source, .en)
        XCTAssertEqual(correction.text, "precisely")
    }

    func testAWordTheGuessKnowsStays() throws {
        try XCTSkipIf(LingvaSpelling.code(for: polish) == nil, "no Polish checker")
        let (source, correction) = LingvaSpelling.correct("dziękuję", guess: polish, among: [.en, polish])
        XCTAssertEqual(source, polish)
        XCTAssertFalse(correction.isChanged)
    }

    /// The spell service of macOS loads a language's model in the background and lets it go when it is not used. Without
    /// it a checker has no correction for a hard typo, and some call every word correct for the first 0.1 s; then the
    /// guess stands and no other language is asked. Asked past Ting's own code, so that a fault there still fails the test.
    private func waitForCheckers(of word: String, misspelledIn guess: String, correctedIn language: String) async throws {
        let checker = NSSpellChecker.shared
        let range = NSRange(location: 0, length: (word as NSString).length)
        let end = ContinuousClock.now + .seconds(15)
        while checker.checkSpelling(of: word, startingAt: 0, language: guess, wrap: false,
                                    inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
            || checker.correction(forWordRange: range, in: word, language: language, inSpellDocumentWithTag: 0) == nil {
            try XCTSkipIf(ContinuousClock.now > end, "macOS has no checkers ready for \(word)")
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
