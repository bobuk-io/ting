import XCTest
@testable import Ting

final class OpenAIReplyBlockTests: XCTestCase {
    func testOpenAIReplyMarkdownKeepsHeadingsAndCodeBlocks() {
        let reply = "# Example\r\nUse **this** binding.\r\n```json\r\n{\"key\": \"g\"}\r\n````\r\nDone."
        XCTAssertEqual(OpenAIReplyBlock.parse(reply), [
            .heading("Example", level: 1), .prose("Use **this** binding."), .code(#"{"key": "g"}"#), .prose("Done."),
        ])
    }

    func testOpenAIReplyMarkdownHandlesAStreamingCodeBlock() {
        XCTAssertEqual(OpenAIReplyBlock.parse("Take a look\n~~~yaml\nname: Example"), [
            .prose("Take a look"), .code("name: Example"),
        ])
    }
}
