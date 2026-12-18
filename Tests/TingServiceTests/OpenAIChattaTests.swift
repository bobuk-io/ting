import Foundation
import XCTest
@testable import Ting

final class OpenAIChattaTests: XCTestCase {
    func testEndpointScopesCredentialsAndBuildsMultiTurnRequest() throws {
        let local = try OpenAIChatEndpoint(" http://LOCALHOST:11434/v1/ ")
        XCTAssertEqual(local.completionsURL.absoluteString, "http://localhost:11434/v1/chat/completions")
        XCTAssertEqual(local.credential, try OpenAIChatEndpoint("http://localhost:11434/v1/chat/completions").credential)
        XCTAssertNotEqual(local.credential, try OpenAIChatEndpoint("http://localhost:11434/other/v1").credential)
        XCTAssertNotEqual(local.credential, try OpenAIChatEndpoint("https://provider.example/v1").credential)
        XCTAssertEqual(try OpenAIChatEndpoint("http://[::1]:8080/v1").completionsURL.absoluteString,
                       "http://[::1]:8080/v1/chat/completions")
        let lan = try OpenAIChatEndpoint("http://192.168.10.20:9998/v1")
        XCTAssertEqual(lan.completionsURL.absoluteString, "http://192.168.10.20:9998/v1/chat/completions")
        XCTAssertNotEqual(lan.credential, try OpenAIChatEndpoint("https://192.168.10.20:9998/v1").credential)
        for address in ["10.0.0.5", "172.16.0.1", "172.31.0.1", "[fd00::1]"] {
            XCTAssertNoThrow(try OpenAIChatEndpoint("http://\(address)/v1"))
        }
        for invalid in ["http://provider.example/v1", "http://172.32.0.1/v1", "https://key@provider.example/v1",
                        "https://provider.example/v1?key=x", "https://provider.example/v1#key", "/v1"] {
            XCTAssertThrowsError(try OpenAIChatEndpoint(invalid))
        }

        let messages: [OpenAIChatClient.Message] = [
            .init(role: .user, content: "Remember the number"),
            .init(role: .assistant, content: "Seven"),
            .init(role: .user, content: "What was it?"),
        ]
        let request = try OpenAIChatClient.request(endpoint: local, model: " model-id ", key: "test-key", messages: messages)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
        let data = try XCTUnwrap(request.httpBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "model-id")
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertEqual(body["messages"] as? [[String: String]], messages.map { ["role": $0.role.rawValue, "content": $0.content] })
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("test-key"))
        let anonymous = try OpenAIChatClient.request(endpoint: local, model: "model-id", key: nil, messages: messages)
        XCTAssertNil(anonymous.value(forHTTPHeaderField: "Authorization"))
        let hosted = try OpenAIChatClient.request(endpoint: OpenAIChatEndpoint("https://provider.example/v1"),
                                                  model: "model-id", key: "hosted-key", messages: messages)
        XCTAssertEqual(hosted.value(forHTTPHeaderField: "Authorization"), "Bearer hosted-key")
        XCTAssertThrowsError(try OpenAIChatClient.request(endpoint: local, model: "model-id", key: "x\r\ny", messages: messages))
    }

    @MainActor
    func testReadsStreamingAndJSONReplies() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        var chunks: [String] = []
        let stream = try await complete("stream", using: session) { chunks.append($0) }
        XCTAssertEqual(stream, "Hello, world")
        XCTAssertEqual(chunks, ["Hello", ", world"])
        let json = try await complete("json", using: session) { _ in XCTFail("Unexpected stream chunk") }
        XCTAssertEqual(json, "JSON reply")
    }

    func testRejectsRedirectsAndIncompleteStreams() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        for (route, message) in [("redirect", OpenAIChatError.httpStatus(307).errorDescription),
                                 ("truncated", OpenAIChatError.interruptedStream.errorDescription),
                                 ("auth", OpenAIChatError.httpStatus(401).errorDescription)] {
            do {
                _ = try await complete(route, using: session) { _ in }
                XCTFail("Unexpected success for \(route)")
            } catch {
                XCTAssertEqual((error as? OpenAIChatError)?.errorDescription, message)
            }
        }
    }

    func testLocalConfigureDecodesStructuredToolCalls() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let result = try await OpenAIChatClient.completeWithTools(
            endpoint: OpenAIChatEndpoint("http://localhost/tools"),
            model: "test", key: nil, messages: [.init(role: "user", content: "List files.")],
            tools: [.init("list_files", "List workspace files.")], timeout: 5, using: session
        )
        XCTAssertEqual(result.toolCalls?.first?.id, "call_1")
        XCTAssertEqual(result.toolCalls?.first?.function.name, "list_files")
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OpenAIChatStub.self]
        return URLSession(configuration: configuration)
    }

    private func complete(
        _ route: String, using session: URLSession, onText: @MainActor (String) -> Void
    ) async throws -> String {
        let endpoint = try OpenAIChatEndpoint("https://provider.example/\(route)")
        let request = try OpenAIChatClient.request(endpoint: endpoint, model: "test", key: "test-key", messages: [])
        return try await OpenAIChatClient.complete(request, using: session, onText: onText)
    }
}

private final class OpenAIChatStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let route = url.pathComponents.dropFirst().first
        if route == "redirect", let target = URL(string: "https://other.example/json/chat/completions") {
            let response = HTTPURLResponse(url: url, statusCode: 307, httpVersion: nil,
                                           headerFields: ["Location": target.absoluteString])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }

        let streaming = route == "stream" || route == "truncated"
        let streamStart = #"data: {"choices":[{"delta":{"content":"Hello"},"finish_reason":null}]}"# + "\r\n\r\n"
        let streamEnd = #"data: {"choices":[{"delta":{"content":", world"},"finish_reason":"stop"}]}"# + "\n\ndata: [DONE]\n\n"
        let body: String
        switch route {
        case "stream": body = streamStart + streamEnd
        case "truncated": body = streamStart
        case "tools":
            body = #"{"choices":[{"finish_reason":"tool_calls","message":{"role":"assistant","content":null,"tool_calls":[{"id":"call_1","type":"function","function":{"name":"list_files","arguments":"{}"}}]}}]}"#
        default: body = #"{"choices":[{"message":{"content":"JSON reply"}}]}"#
        }
        let response = HTTPURLResponse(url: url, statusCode: route == "auth" ? 401 : 200, httpVersion: nil,
                                       headerFields: ["Content-Type": streaming ? "text/event-stream" : "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
