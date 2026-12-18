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
    private(set) var proposal: LocalConfigureWorkspace.Proposal?
    var draft = ""

    @ObservationIgnored private var request: Task<Void, Never>?

    var canSend: Bool {
        pendingPrompt == nil && proposal == nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func send(_ connection: ChattaSettings.OpenAICompatible?, workspace: LocalConfigureWorkspace? = nil) {
        guard canSend, let connection else { return }
        let prompt = draft
        let user = OpenAIChatClient.Message(role: .user, content: prompt)
        do {
            let endpoint = try OpenAIChatEndpoint(connection.baseURL)
            if workspace != nil && !endpoint.isLocal { throw OpenAIChatError.localEndpointRequired }
            let key = try endpoint.credential.readString()
            let history = messages + [user]
            draft = ""
            error = nil
            pendingPrompt = prompt
            request = Task { [weak self] in
                do {
                    let reply: String
                    if let workspace {
                        let result = try await workspace.run(history: history) { messages, tools, timeout in
                            try await OpenAIChatClient.completeWithTools(
                                endpoint: endpoint, model: connection.model, key: key,
                                messages: messages, tools: tools, timeout: timeout
                            )
                        }
                        try Task.checkCancellation()
                        self?.proposal = result.proposal
                        reply = result.text
                    } else {
                        let urlRequest = try OpenAIChatClient.request(
                            endpoint: endpoint, model: connection.model, key: key, messages: history
                        )
                        reply = try await OpenAIChatClient.complete(urlRequest) { delta in
                            guard !Task.isCancelled else { return }
                            self?.partialReply += delta
                        }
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
        proposal = nil
        draft = ""
        error = nil
    }

    func requestComposerFocus() { focusRequest += 1 }

    func discardProposal() {
        guard let proposal else { return }
        messages.append(.init(role: .user, content: "I discarded the proposed change to \(proposal.path)."))
        self.proposal = nil
        error = nil
    }

    func applyProposal(in workspace: LocalConfigureWorkspace) {
        guard let proposal else { return }
        do {
            try workspace.apply(proposal)
            messages.append(.init(role: .user, content: "I applied the proposed change to \(proposal.path)."))
            self.proposal = nil
            error = nil
        } catch {
            self.error = (error as? LocalConfigureWorkspace.WorkspaceError)?.errorDescription
                ?? "Ting could not save the proposed change."
        }
    }

    private func finish() {
        request = nil
        pendingPrompt = nil
        partialReply = ""
    }
}
