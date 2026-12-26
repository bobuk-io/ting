import Foundation
import Testing
@testable import TingCore

/// The optional `author` key of a micro-app and the `author` of a gallery listing.
@Suite struct MicroAppAuthorTests {
    private static let body = "format: ting.microapp/2\ndescription: d\ninput: none\ncommand: echo hi\noutput:\n  to: [panel]\n"

    private func check(_ text: String, _ libraries: [MicroAppLibrarySource] = []) -> Result<MicroApp, MicroAppFailure> {
        MicroAppChecker.check(text, fileName: "app.yaml", libraries: MicroAppLibraries(libraries))
    }

    private func library(_ extra: String = "") -> MicroAppLibrarySource {
        MicroAppLibrarySource(name: "hello", file: MicroAppLibraries.file(for: "hello"),
                              text: "format: ting.microlib/1\ndescription: Say hi.\n\(extra)steps:\n  - command: echo hi\n    id: hi\n")
    }

    // MARK: The file

    @Test(arguments: [
        ("Jane Doe", "Jane Doe"), ("Олена Петренко", "Олена Петренко"), ("Jane Doe # a comment", "Jane Doe"),
        ("\"@Disconnecter\"", "@Disconnecter"), ("'@Disconnecter'", "@Disconnecter"),
        // Quotes make any value text; a plain value that only starts like a number is text too.
        ("\"42\"", "42"), ("'true'", "true"), ("\"null\"", "null"), ("\"~\"", "~"), ("'3.14'", "3.14"),
        ("4chan fan", "4chan fan"), ("1.2.3", "1.2.3"), ("Trueman", "Trueman"), ("Null Island", "Null Island"), ("e5", "e5"),
        ("|-\n  Jane Doe", "Jane Doe"),
    ])
    func acceptsNamesAndHandles(yaml: String, author: String) throws {
        #expect(try check(Self.body + "author: \(yaml)\n").get().author == author)
    }

    @Test func aFileWithStepsKeepsItsAuthor() throws {
        let text = "format: ting.microapp/2\nauthor: Jane\ndescription: d\ninput: none\nsteps:\n  - command: echo hi\n"
        #expect(try check(text).get().author == "Jane")
    }

    @Test func aFileWithoutAuthorStaysGood() throws {
        #expect(try check(Self.body).get().author == nil)
    }

    @Test(arguments: [
        // Empty and blank.
        "\"\"", "''", "\"   \"", "\"\\t\"",
        // More than one line.
        "|\n  Jane\n  John", "|\n  Jane", "\"Jane\\nJohn\"", "\"Jane\\rJohn\"", "\"Jane\\r\\nJohn\"", "\"Jane\\u2028John\"",
        // Null.
        "", "~", "null", "Null", "NULL", "# only a comment",
        // Numbers.
        "42", "-1", "+7", "007", "3.14", ".5", "1.", "1e5", "-2.5E-3", "0x1F", "0o17", ".inf", "-.INF", ".nan",
        // Booleans.
        "true", "True", "TRUE", "false", "False", "FALSE",
        // A list and a map.
        "[Jane, John]", "[]",
    ])
    func refusesOtherValues(yaml: String) {
        guard case .failure(let failure) = check("author: \(yaml)\n" + Self.body) else {
            Issue.record("accepted author: \(yaml)")
            return
        }
        #expect(failure.issues.count == 1, "\(failure)")
        #expect(failure.issues.first?.line == 1)
        #expect(failure.issues.first?.message.contains("`author`") == true)
        #expect(failure.description.hasPrefix("app.yaml:1: "))
    }

    /// The line is that of the value, as for every other key.
    @Test(arguments: ["  - Jane\n  - John\n", "  name: Jane\n"])
    func refusesBlockCollections(value: String) {
        guard case .failure(let failure) = check("author:\n" + value + Self.body) else {
            Issue.record("accepted \(value)")
            return
        }
        #expect(failure.issues.map(\.description) == ["app.yaml:2: `author` must be a text value"])
    }

    /// Only `author` tells `42` from `"42"`; the other text keys read a plain value as before.
    @Test func otherKeysStillTakePlainNumbers() throws {
        let app = try check("name: 42\n" + Self.body.replacingOccurrences(of: "description: d", with: "description: true")).get()
        #expect(app.name == "42")
        #expect(app.description == "true")
    }

    // MARK: Libraries

    @Test func aLibraryHasNoAuthor() {
        #expect(!MicroAppChecker.libraryKeys.contains("author"))
        guard case .failure(let failure) = MicroAppChecker.checkLibrary(library("author: Jane\n").text, fileName: "hello.yaml") else {
            Issue.record("a library took `author`")
            return
        }
        #expect(failure.issues.contains { $0.line == 3 && $0.message.contains("unknown key `author`") }, "\(failure)")
    }

    @Test func inheritingGivesNoAuthorAndKeepsTheFilesOwn() throws {
        let child = "format: ting.microapp/2\ninherit: hello\ninput: none\n"
        #expect(try check(child, [library()]).get().author == nil)
        #expect(try check(child + "author: \"@Jane\"\n", [library()]).get().author == "@Jane")

        // Even a library that somehow had the key would not pass it on.
        let base = try #require(YAMLSubset.parse(library("author: Library Author\n").text).mappingEntries)
        let own = try #require(YAMLSubset.parse(child).mappingEntries)
        let merged = try MicroAppInheritance.merge(base: base, child: own, childLine: 1, library: "hello")
        #expect(merged.mappingEntries?.contains { $0.key == "author" } == false)
        #expect(merged.mappingEntries?.contains { $0.key == "steps" } == true)
    }

    // MARK: The gallery catalog

    private func gallery(_ authors: [(id: String, author: Any?)]) throws -> MicroAppGallery {
        let listings = authors.map { id, author in
            var row: [String: Any] = [
                "id": id, "title": "Tool \(id)", "description": "Swaps letters.", "dataAccess": "None.", "requirements": "None.",
                "minimumTingVersion": "0.7.28", "sha256": String(repeating: "a", count: 64),
            ]
            row["author"] = author
            return row
        }
        return try MicroAppGallery.decode(JSONSerialization.data(withJSONObject: ["version": 1, "listings": listings]))
    }

    @Test func aCatalogWithoutAuthorsStillDecodes() throws {
        let old = try gallery([("one", nil), ("two", nil)])
        #expect(old.listings.map(\.author) == [nil, nil])
        #expect(old.matching("letters").map(\.id) == ["one", "two"])
        #expect(old.matching("disconnecter").isEmpty)
        #expect(try gallery([("one", "@Disconnecter"), ("two", nil)]).listings.map(\.author) == ["@Disconnecter", nil])
    }

    @Test func aCatalogAuthorFollowsTheRuleOfTheFile() {
        for author in ["", "  ", "Jane\nJohn", 42, ["Jane"]] as [Any] {
            #expect(throws: MicroAppGallery.Problem.invalidCatalog, "\(author)") { try gallery([("one", author)]) }
        }
    }

    @Test func searchFindsAuthors() throws {
        let gallery = try gallery([("one", "@Disconnecter"), ("two", "@Disconnecter"), ("three", "Jane Doe"), ("four", nil)])
        for query in ["disconnecter", "DISCONNECTER", "@Disconnecter", "connect"] {
            #expect(gallery.matching(query).map(\.id) == ["one", "two"], "\(query)")
        }
        // Every word must match, in the title or in the author.
        #expect(gallery.matching("two disconnecter").map(\.id) == ["two"])
        #expect(gallery.matching("doe three").map(\.id) == ["three"])
        #expect(gallery.matching("four disconnecter").isEmpty)
        #expect(gallery.matching(" ").map(\.id) == ["one", "two", "three", "four"])
        #expect(gallery.matching("swaps").count == 4)
    }
}
