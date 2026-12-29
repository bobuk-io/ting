import AppKit
import XCTest
import TingCore
@testable import Ting

@MainActor
final class LingvaSpellingTests: XCTestCase {
    private let polish = LingvaLanguage("pl")

    /// The recognizer reads "preciesldy" as Polish; only the English checker can fix it.
    func testATypoTheGuessCannotFixGoesToTheLanguageThatCan() async throws {
        guard LingvaSpelling.code(for: polish) != nil, let english = LingvaSpelling.code(for: .en) else { throw XCTSkip("no checkers") }
        try await waitForCorrection(of: "preciesldy", in: english)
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

    /// The spell service of macOS loads a language's model in the background, lets it go when it is not used, and has no
    /// correction for a hard typo without it. Asked past Ting's own code, so that a fault there still fails the test.
    private func waitForCorrection(of word: String, in language: String) async throws {
        let range = NSRange(location: 0, length: (word as NSString).length)
        let end = ContinuousClock.now + .seconds(15)
        while NSSpellChecker.shared.correction(forWordRange: range, in: word, language: language, inSpellDocumentWithTag: 0) == nil {
            try XCTSkipIf(ContinuousClock.now > end, "macOS has no correction for \(word)")
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
