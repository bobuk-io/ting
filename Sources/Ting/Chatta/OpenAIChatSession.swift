import BobukSystem
import Foundation
import Observation
import TingCore

@MainActor
@Observable
final class OpenAIChatSession {
    private(set) var messages: [OpenAIChatClient.Message] = []
    private(set) var pendingPrompt: String?
    private(set) var partialReply = ""
    private(set) var error: String?
    private(set) var focusRequest = 0
    var draft = ""

    @ObservationIgnored private var request: Task<Void, Never>?

    var canSend: Bool {
        pendingPrompt == nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func send(_ connection: ChattaSettings.OpenAICompatible?) {
        guard canSend, let connection else { return }
        let prompt = draft
        let user = OpenAIChatClient.Message(role: .user, content: prompt)
        do {
            let endpoint = try OpenAIChatEndpoint(connection.baseURL)
            let urlRequest = try OpenAIChatClient.request(
                endpoint: endpoint, model: connection.model, key: endpoint.credential.readString(),
                messages: messages + [user]
            )
            draft = ""
            error = nil
            pendingPrompt = prompt
            request = Task { [weak self] in
                do {
                    let reply = try await OpenAIChatClient.complete(urlRequest) { delta in
                        guard !Task.isCancelled else { return }
                        self?.partialReply += delta
                    }
                    try Task.checkCancellation()
                    self?.messages += [user, .init(role: .assistant, content: reply)]
                    self?.finish()
                } catch {
                    guard !Task.isCancelled, let self else { return }
                    if self.draft.isEmpty { self.draft = prompt }
                    self.error = (error as? OpenAIChatError)?.errorDescription
                        ?? "Could not connect to the provider. Check the API URL and your connection."
                    self.finish()
                }
            }
        } catch {
            self.error = (error as? OpenAIChatError)?.errorDescription
                ?? (error as? KeychainError)?.errorDescription
                ?? "Could not prepare the chat request."
        }
    }

    func stop() {
        request?.cancel()
        if draft.isEmpty, let pendingPrompt { draft = pendingPrompt }
        finish()
    }

    func reset() {
        stop()
        messages = []
        draft = ""
        error = nil
    }

    func requestComposerFocus() { focusRequest += 1 }

    private func finish() {
        request = nil
        pendingPrompt = nil
        partialReply = ""
    }
}
