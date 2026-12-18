import Foundation
import XCTest
@testable import Ting

final class LocalConfigureWorkspaceTests: XCTestCase {
    func testLocalConfigureStagesAndValidatesBeforeWriting() async throws {
        let workspace = try temporaryWorkspace()
        let original = #"{"leader":"f20","items":[]}"#
        let update = #"{"leader":"f20","items":[{"key":"g","label":"Example","url":"https://example.com"}]}"#
        try original.write(to: workspace.configURL, atomically: true, encoding: .utf8)

        let result = try await workspace.run(history: [.init(role: .user, content: "Add a binding for Example.")]) {
            messages, _, _ in
            let outputs = messages.filter { $0.role == "tool" }
            switch outputs.count {
            case 0:
                return self.call("list_files")
            case 1:
                XCTAssertEqual(outputs.last?.content, "config.json")
                return self.call("read_file", ["path": "config.json"])
            case 2:
                XCTAssertEqual(outputs.last?.content, original)
                return self.call("stage_file", ["path": "config.json", "content": "not JSON"])
            case 3:
                XCTAssertTrue(outputs.last?.content?.hasPrefix("Error: ") == true)
                return self.call("stage_file", ["path": "config.json", "content": update])
            default:
                XCTAssertEqual(outputs.last?.toolCallID, "call_stage_file")
                XCTAssertEqual(outputs.last?.content, "Validation passed. The edit is staged for user review.")
                return .init(role: "assistant", content: "I staged the binding.")
            }
        }

        let proposal = try XCTUnwrap(result.proposal)
        XCTAssertEqual(try String(contentsOf: workspace.configURL, encoding: .utf8), original)
        XCTAssertEqual(proposal.diff, "- " + original + "\n+ " + update)
        try workspace.apply(proposal)
        XCTAssertEqual(try String(contentsOf: workspace.configURL, encoding: .utf8), update)
        XCTAssertThrowsError(try workspace.apply(proposal))
    }

    func testLocalConfigureRejectsTraversalAndLimitsToolCalls() async throws {
        let workspace = try temporaryWorkspace()
        let result = try await workspace.run(history: []) { messages, _, _ in
            guard let output = messages.last, output.role == "tool" else {
                return self.call("stage_file", ["path": "micro/../outside.yaml", "content": "test"])
            }
            XCTAssertTrue(output.content?.hasPrefix("Error: ") == true)
            return .init(role: "assistant", content: "The path was rejected.")
        }
        XCTAssertNil(result.proposal)
        XCTAssertFalse(FileManager.default.fileExists(atPath: workspace.microAppsURL.deletingLastPathComponent()
            .appendingPathComponent("outside.yaml").path))

        var requests = 0
        do {
            _ = try await workspace.run(history: []) { _, _, _ in
                requests += 1
                return self.call("list_files")
            }
            XCTFail("Expected the tool call limit to stop the loop")
        } catch OpenAIChatError.toolLimit {
            XCTAssertEqual(requests, 9)
        }
    }

    func testLocalConfigureRefusesSymlinkedMicroApps() async throws {
        let workspace = try temporaryWorkspace()
        let target = workspace.configURL.deletingLastPathComponent().appendingPathComponent("outside.yaml")
        try "private text".write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: workspace.microAppsURL, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: workspace.microAppsURL.appendingPathComponent("test.yaml"),
                                                   withDestinationURL: target)
        let result = try await workspace.run(history: []) { messages, _, _ in
            guard let output = messages.last, output.role == "tool" else {
                return self.call("read_file", ["path": "micro/test.yaml"])
            }
            XCTAssertTrue(output.content?.hasPrefix("Error: ") == true)
            return .init(role: "assistant", content: "The symlink was rejected.")
        }
        XCTAssertNil(result.proposal)
    }

    private func temporaryWorkspace() throws -> LocalConfigureWorkspace {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ting-configure-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return LocalConfigureWorkspace(configURL: folder.appendingPathComponent("config.json"),
                                       microAppsURL: folder.appendingPathComponent("config.json.micro"),
                                       maxTimeLimit: 300)
    }

    private func call(_ name: String, _ arguments: [String: String] = [:]) -> OpenAIChatClient.ToolMessage {
        let data = try! JSONEncoder().encode(arguments)
        return .init(role: "assistant", toolCalls: [
            .init(id: "call_" + name, type: "function",
                  function: .init(name: name, arguments: String(decoding: data, as: UTF8.self)))
        ])
    }
}
