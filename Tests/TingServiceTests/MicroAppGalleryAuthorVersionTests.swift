import Foundation
import XCTest
import TingCore

extension MicroAppGalleryTests {
    /// The first Ting that knows the top-level `author` key; older versions reject it as an unknown
    /// key. The last test compares the two guides with it.
    static let firstTingWithAuthor = "0.11.0"

    /// The listings whose YAML has an `author` but whose minimum Ting version is too low.
    private func listingsBelowTheAuthorFloor(_ listings: [MicroAppGallery.Listing],
                                             yaml: (MicroAppGallery.Listing) throws -> String) throws -> [String] {
        try listings.filter { listing in
            try MicroAppChecker.check(yaml(listing), fileName: listing.fileName).get().author != nil
                && listing.minimumTingVersion.compare(Self.firstTingWithAuthor, options: .numeric) == .orderedAscending
        }.map { "\($0.id) needs minimumTingVersion \(Self.firstTingWithAuthor) or later, not \($0.minimumTingVersion)" }
    }

    func testPublishedListingsWithAuthorNeedTheTingThatKnowsIt() throws {
        XCTAssertEqual(try listingsBelowTheAuthorFloor(index().listings, yaml: publishedYAML), [])
    }

    func testAuthorFloorComparesVersionsAsNumbers() throws {
        func problems(_ minimum: String, author: String? = "@Disconnecter") throws -> [String] {
            let (listing, yaml) = try syntheticListing(catalogAuthor: author, yamlAuthor: author, minimumTingVersion: minimum)
            return try listingsBelowTheAuthorFloor([listing]) { _ in yaml }
        }
        // Below: as text, 0.9.9 would not sort before 0.11.0.
        for minimum in ["0.7.28", "0.9.9", "0.10.0", "0.10.12"] {
            XCTAssertEqual(try problems(minimum).count, 1, minimum)
            XCTAssertEqual(try problems(minimum, author: nil), [], "\(minimum) without an author")
        }
        for minimum in [Self.firstTingWithAuthor, "0.11.1", "0.11.10", "1.0.0"] {
            XCTAssertEqual(try problems(minimum), [], minimum)
        }
    }

    func testBothGuidesNameTheSameFirstVersion() throws {
        for (guide, facts) in [
            ("../FORMAT.md", ["`author` needs Ting \(Self.firstTingWithAuthor) or later"]),
            ("README.md", ["`author` needs Ting \(Self.firstTingWithAuthor) or later",
                           "\"minimumTingVersion\": \"\(Self.firstTingWithAuthor)\""]),
        ] {
            let text = try String(contentsOf: Self.folder.appendingPathComponent(guide), encoding: .utf8)
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            for fact in facts { XCTAssertTrue(text.contains(fact), "\(guide): \(fact)") }
        }
    }
}
