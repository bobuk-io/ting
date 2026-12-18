import SwiftUI
import TingCore

struct OpenAIChatSettings: View {
    @Environment(AppModel.self) private var app
    @State private var baseURL = ""
    @State private var modelID = ""
    @State private var apiKey = ""
    @State private var hasKey = false
    @State private var error: String?

    private var connection: ChattaSettings.OpenAICompatible? { app.config.chatta.openAICompatible }

    private var hasEdits: Bool {
        baseURL != (connection?.baseURL ?? "") || modelID != (connection?.model ?? "")
    }

    var body: some View {
        Section {
            TextField("Base URL", text: $baseURL, prompt: Text("http://localhost:11434/v1"))
            TextField("Model ID", text: $modelID)
            Button("Save Connection", action: saveConnection)
                .disabled(!hasEdits)
            if connection != nil && !hasEdits {
                SecureField("API key", text: $apiKey, prompt: Text(hasKey ? "Saved in Keychain" : "Optional"))
                HStack {
                    Button("Save API Key", action: saveKey).disabled(apiKey.isEmpty)
                    if hasKey { Button("Remove API Key", action: removeKey) }
                }
                Text("Changing the API key starts a new chat.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            Text("Enter the base URL including any version path, such as /v1. Chat sends messages to this endpoint. You can leave the API key blank for a server that allows unauthenticated requests.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: { SettingsSectionTitle("OpenAI-compatible API") }
        .onAppear(perform: loadConnection)
        .onChange(of: connection) { _, _ in loadConnection() }
        .onChange(of: baseURL) { _, _ in apiKey = "" }
    }

    private func loadConnection() {
        baseURL = connection?.baseURL ?? ""
        modelID = connection?.model ?? ""
        apiKey = ""
        hasKey = false
        error = nil
        guard let connection else { return }
        do {
            hasKey = try OpenAIChatEndpoint(connection.baseURL).credential.read() != nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveConnection() {
        do {
            let endpoint = try OpenAIChatEndpoint(baseURL)
            let name = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw OpenAIChatError.missingModel }
            let next = ChattaSettings.OpenAICompatible(baseURL: endpoint.baseURL.absoluteString, model: name)
            app.update { $0.chatta.openAICompatible = next }
            if connection == next {
                loadConnection()
            } else {
                error = app.configError
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveKey() {
        guard let connection, !hasEdits else { return }
        do {
            let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { throw OpenAIChatError.invalidKey }
            try OpenAIChatClient.validateKey(key)
            try OpenAIChatEndpoint(connection.baseURL).credential.write(key)
            app.chatta.openAIChat.reset()
            loadConnection()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func removeKey() {
        guard let connection, !hasEdits else { return }
        do {
            try OpenAIChatEndpoint(connection.baseURL).credential.delete()
            app.chatta.openAIChat.reset()
            loadConnection()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
