import BobukCore
import BobukUI
import SwiftUI

struct OpenAIChatView: View {
    @Bindable var controller: ChattaController
    @Bindable var chat: OpenAIChatSession
    let tokens: ThemeTokens
    let onSettings: () -> Void
    @FocusState private var composerFocused: Bool
    @State private var hostWindow = WindowReference()

    var body: some View {
        if let connection = controller.openAIConnection {
            transcript(model: connection.model)
            Divider()
            if let proposal = chat.proposal, let workspace = controller.localWorkspace {
                proposalReview(proposal, workspace: workspace)
                Divider()
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextEditor(text: $chat.draft)
                    .font(.system(size: 13 * controller.textScale))
                    .frame(height: 64 * controller.textScale)
                    .scrollContentBackground(.hidden)
                    .background(tokens.fieldColor, in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityLabel("Message")
                    .focused($composerFocused)
                    .onKeyPress(.return, phases: .down, action: handleReturn)
                if chat.pendingPrompt != nil {
                    Button("Stop") { chat.stop() }
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button("Send", action: send)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(!chat.canSend)
                }
            }
            .padding(14)
            .windowReference(hostWindow)
            .onAppear { composerFocused = true }
            .onChange(of: chat.focusRequest) { _, _ in composerFocused = true }
        } else {
            ContentUnavailableView {
                Label("Set up your API connection", systemImage: "bubble.left")
            } description: {
                Text("Enter the base URL and model ID in Chatta settings.")
            } actions: {
                Button("Open Chatta Settings", action: onSettings)
            }
        }
    }

    private func transcript(model: String) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if chat.messages.isEmpty && chat.pendingPrompt == nil && chat.error == nil {
                        Text(controller.localWorkspace == nil ? "Send a message to \(model)."
                             : "\(model) can read Ting files and propose an edit for your review.")
                            .foregroundStyle(tokens.mutedColor)
                    }
                    ForEach(chat.messages.indices, id: \.self) { index in
                        let message = chat.messages[index]
                        turn(message.content, role: message.role)
                    }
                    if let prompt = chat.pendingPrompt {
                        turn(prompt, role: .user)
                        if chat.partialReply.isEmpty {
                            ProgressView("Waiting for reply…").controlSize(.small)
                        } else {
                            turn(chat.partialReply, role: .assistant)
                        }
                    }
                    if let error = chat.error, chat.proposal == nil {
                        Text(error).foregroundStyle(.red)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .font(.system(size: 13 * controller.textScale))
                .padding(16)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: chat.pendingPrompt) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    private func proposalReview(
        _ proposal: LocalConfigureWorkspace.Proposal,
        workspace: LocalConfigureWorkspace
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Review \(proposal.path)").font(.headline)
            ScrollView([.vertical, .horizontal]) {
                Text(proposal.diff)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
            }
            .frame(height: 110)
            .background(tokens.fieldColor, in: RoundedRectangle(cornerRadius: 6))
            HStack {
                Button("Apply Change") { chat.applyProposal(in: workspace) }
                Button("Discard") { chat.discardProposal() }
            }
            if let error = chat.error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func send() {
        chat.send(controller.openAIConnection, workspace: controller.localWorkspace)
    }

    private func turn(_ content: String, role: OpenAIChatClient.Message.Role) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(role == .user ? "You" : "Assistant")
                .font(.system(size: 11 * controller.textScale, weight: .semibold))
                .foregroundStyle(tokens.mutedColor)
            Text(content)
                .foregroundStyle(tokens.inkColor)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func handleReturn(_ press: KeyPress) -> KeyPress.Result {
        let action = controller.sendKey.returnAction(
            shift: press.modifiers.contains(.shift), option: press.modifiers.contains(.option),
            command: press.modifiers.contains(.command), control: press.modifiers.contains(.control),
            composing: KeyEquivalent.isComposing(in: hostWindow.window)
        )
        guard action == .send else { return .ignored }
        send()
        return .handled
    }
}
