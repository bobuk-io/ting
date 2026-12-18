import AppKit
import BobukCore
import BobukUI
import SwiftUI

struct OpenAIChatView: View {
    @Bindable var controller: ChattaController
    @Bindable var chat: OpenAIChatSession
    let tokens: ThemeTokens
    let emptyTitle: String
    let starters: [String]
    let onSettings: () -> Void
    @FocusState private var composerFocused: Bool
    @State private var hostWindow = WindowReference()

    var body: some View {
        if let connection = controller.openAIConnection {
            VStack(spacing: 0) {
                if chat.messages.isEmpty && chat.pendingPrompt == nil {
                    emptyCanvas(model: connection.model)
                } else {
                    OpenAIChatTranscript(messages: chat.messages, prompt: chat.pendingPrompt,
                                         partialReply: chat.partialReply, tokens: tokens, scale: controller.textScale)
                }

                if let proposal = chat.proposal, let workspace = controller.localWorkspace {
                    proposalReview(proposal, workspace: workspace)
                } else if let error = chat.error {
                    errorBanner(error)
                }

                composer(model: connection.model)
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
            }
            .foregroundStyle(tokens.inkColor)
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

    private func scaled(_ size: Double) -> Double { size * controller.textScale }

    private func emptyCanvas(model: String) -> some View {
        VStack(spacing: 16) {
            Spacer(minLength: 12)
            VStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: scaled(18), weight: .light))
                    .foregroundStyle(tokens.accentColor)
                    .frame(width: 36, height: 36)
                    .background(tokens.accentSurfaceColor, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text(emptyTitle)
                    .font(.system(size: scaled(17), weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(controller.localWorkspace == nil ? "Start a conversation with \(model)."
                     : "\(model) can read Ting files and propose an edit for your review.")
                    .font(.system(size: scaled(12.5)))
                    .foregroundStyle(tokens.mutedColor)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
            VStack(spacing: 6) {
                ForEach(starters, id: \.self) { starter in
                    Button {
                        chat.draft = starter
                        composerFocused = true
                    } label: {
                        HStack(spacing: 8) {
                            Text(starter)
                                .font(.system(size: scaled(12.5)))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: scaled(10)))
                                .foregroundStyle(tokens.mutedColor)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(tokens.elevatedColor, in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 320)
            Spacer(minLength: 12)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func composer(model: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(chat.pendingPrompt == nil ? placeholder : "Waiting for reply…", text: $chat.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: scaled(13.5)))
                .lineLimit(1...5)
                .focused($composerFocused)
                .frame(minHeight: 22)
                .onKeyPress(.upArrow) { chat.recallPreviousPrompt() ? .handled : .ignored }
                .onKeyPress(.downArrow) { chat.recallNextPrompt() ? .handled : .ignored }
                .onKeyPress(.return, phases: .down, action: handleReturn)

            HStack(spacing: 8) {
                Menu {
                    Button("API Connection Settings…", action: onSettings)
                } label: {
                    Label(model, systemImage: "chevron.up.chevron.down")
                        .lineLimit(1)
                }
                .menuStyle(.borderlessButton)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 230, alignment: .leading)
                .help("OpenAI-compatible API model")
                if let folder = controller.localWorkspace?.configURL.deletingLastPathComponent() {
                    Label(folder.lastPathComponent, systemImage: "folder")
                        .font(.system(size: scaled(11)))
                        .foregroundStyle(tokens.mutedColor)
                        .lineLimit(1)
                        .help(folder.path)
                }
                Spacer(minLength: 4)
                if chat.pendingPrompt != nil {
                    Button { chat.stop() } label: { Image(systemName: "stop.fill") }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityLabel("Stop")
                        .help("Stop")
                } else {
                    Button(action: send) { Image(systemName: "arrow.up") }
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(!chat.canSend)
                        .accessibilityLabel("Send")
                        .help("Send")
                }
            }
            .buttonStyle(QuietButtonStyle(palette: tokens.pickerPalette(), height: 24))
        }
        .padding(.horizontal, 13)
        .padding(.top, 11)
        .padding(.bottom, 9)
        .background(tokens.fieldColor, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(chat.canSend ? tokens.accentColor.opacity(0.55) : tokens.lineColor)
        }
    }

    private var placeholder: String {
        controller.localWorkspace == nil ? "Message…" : "Describe a Ting change or micro-app…"
    }

    private func errorBanner(_ error: String) -> some View {
        Label(error, systemImage: "exclamationmark.triangle")
            .font(.system(size: scaled(12.5)))
            .foregroundStyle(tokens.dangerColor)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(tokens.dangerColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .textSelection(.enabled)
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
                if let error = chat.error { Text(error).font(.caption).foregroundStyle(tokens.dangerColor) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tokens.elevatedColor, in: RoundedRectangle(cornerRadius: 9))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func send() {
        chat.send(controller.openAIConnection, workspace: controller.localWorkspace)
    }

    private func handleReturn(_ press: KeyPress) -> KeyPress.Result {
        let action = controller.sendKey.returnAction(
            shift: press.modifiers.contains(.shift), option: press.modifiers.contains(.option),
            command: press.modifiers.contains(.command), control: press.modifiers.contains(.control),
            composing: KeyEquivalent.isComposing(in: hostWindow.window)
        )
        switch action {
        case .system: return .ignored
        case .newLine:
            guard let editor = hostWindow.window?.firstResponder as? NSTextView else { return .ignored }
            editor.insertNewlineIgnoringFieldEditor(nil)
        case .send:
            send()
        }
        return .handled
    }
}

struct OpenAIChatTranscript: View {
    let messages: [OpenAIChatClient.Message]
    let prompt: String?
    let partialReply: String
    let tokens: ThemeTokens
    let scale: Double
    @State private var pinnedToBottom = true
    @State private var scrollGeometry: TranscriptGeometry?

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    ScrollView(.vertical) {
                        document
                            .background {
                                GeometryReader { content in
                                    let frame = content.frame(in: .named("api-transcript"))
                                    Color.clear.preference(key: TranscriptGeometryKey.self, value: TranscriptGeometry(
                                        contentHeight: frame.height,
                                        viewportHeight: viewport.size.height,
                                        contentBottom: frame.maxY
                                    ))
                                }
                            }
                    }
                    .coordinateSpace(name: "api-transcript")
                    .onPreferenceChange(TranscriptGeometryKey.self) { next in
                        guard let next else { return }
                        let resized = next.contentHeight != scrollGeometry?.contentHeight
                            || next.viewportHeight != scrollGeometry?.viewportHeight
                        scrollGeometry = next
                        if resized && pinnedToBottom && next.distanceFromBottom > 0.5 {
                            proxy.scrollTo("chat-end", anchor: .bottom)
                        } else {
                            pinnedToBottom = next.isNearBottom
                        }
                    }
                    .onChange(of: prompt) { _, next in
                        if next != nil {
                            pinnedToBottom = true
                            proxy.scrollTo("chat-end", anchor: .bottom)
                        }
                    }

                    if !pinnedToBottom {
                        Button {
                            pinnedToBottom = true
                            proxy.scrollTo("chat-end", anchor: .bottom)
                        } label: {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 11 * scale, weight: .semibold))
                                .frame(width: 28, height: 28)
                                .background(tokens.elevatedColor, in: Circle())
                                .overlay { Circle().strokeBorder(tokens.lineColor) }
                        }
                        .buttonStyle(.plain)
                        .padding(12)
                        .help("Jump to bottom")
                        .accessibilityLabel("Jump to bottom")
                    }
                }
            }
        }
        .clipped()
    }

    private var document: some View {
        // The end anchor follows the fully measured reply and its padding.
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(messages.indices, id: \.self) { index in
                    let message = messages[index]
                    turn(message.content, role: message.role)
                }
                if let prompt {
                    turn(prompt, role: .user)
                    if !partialReply.isEmpty {
                        turn(partialReply, role: .assistant)
                    }
                    ProgressView(partialReply.isEmpty ? "Waiting for reply…" : "Receiving reply…")
                        .controlSize(.small)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear.frame(height: 1)
                .id("chat-end")
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func turn(_ content: String, role: OpenAIChatClient.Message.Role) -> some View {
        Group {
            if role == .user {
                Text(content)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .background(tokens.elevatedColor, in: RoundedRectangle(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(tokens.lineColor) }
                    .padding(.trailing, 36)
            } else {
                OpenAIReplyMarkdown(text: content, tokens: tokens, scale: scale)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.system(size: 13.5 * scale))
        .lineSpacing(3.5)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .contextMenu { Button("Copy Markdown") { copy(content) } }
    }

    private func copy(_ content: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(content, forType: .string)
    }
}

private struct TranscriptGeometry: Equatable {
    let contentHeight: CGFloat
    let viewportHeight: CGFloat
    let contentBottom: CGFloat

    var distanceFromBottom: CGFloat { contentBottom - viewportHeight }
    var isNearBottom: Bool { distanceFromBottom <= 48 }
}

private enum TranscriptGeometryKey: PreferenceKey {
    static let defaultValue: TranscriptGeometry? = nil

    static func reduce(value: inout TranscriptGeometry?, nextValue: () -> TranscriptGeometry?) {
        if let next = nextValue() { value = next }
    }
}

private struct OpenAIReplyMarkdown: View {
    let text: String
    let tokens: ThemeTokens
    let scale: Double

    var body: some View {
        let blocks = OpenAIReplyBlock.parse(text)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks.indices, id: \.self) { index in
                switch blocks[index] {
                case .prose(let text):
                    Text(inlineMarkdown(text))
                case .heading(let text, let level):
                    Text(inlineMarkdown(text))
                        .font(.system(size: max(14, 19 - Double(level)) * scale, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                case .code(let text):
                    Text(text)
                        .font(.system(size: 12 * scale, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(tokens.fieldColor, in: RoundedRectangle(cornerRadius: 7))
                }
            }
        }
        .tint(tokens.accentColor)
    }

    private func inlineMarkdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}
