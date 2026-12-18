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
            SecureField("API Key", text: $apiKey,
                        prompt: Text(hasKey && baseURL == connection?.baseURL ? "Saved in Keychain" : "If required by your provider"))
            HStack {
                Button("Save Connection", action: saveConnection)
                    .disabled(!hasEdits && apiKey.isEmpty)
                if hasKey && !hasEdits { Button("Remove API Key", action: removeKey) }
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            Text("Include the API version path, such as /v1. Ting stores the API key in Keychain. Use HTTPS when possible to encrypt your key and messages in transit.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: { SettingsSectionTitle("OpenAI-compatible API") }
        .onAppear(perform: loadConnection)
        .onChange(of: connection) { _, _ in
            if hasEdits { loadConnection() }
        }
    }

    private func loadConnection() {
        baseURL = connection?.baseURL ?? ""
        modelID = connection?.model ?? ""
        apiKey = ""
        error = nil
        hasKey = false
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
            let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !apiKey.isEmpty {
                guard !key.isEmpty else { throw OpenAIChatError.invalidKey }
                try OpenAIChatClient.validateKey(key)
            }
            let next = ChattaSettings.OpenAICompatible(baseURL: endpoint.baseURL.absoluteString, model: name)
            app.update { $0.chatta.openAICompatible = next }
            guard connection == next else {
                error = app.configError
                return
            }
            baseURL = next.baseURL
            modelID = next.model
            if !key.isEmpty {
                hasKey = false
                try endpoint.credential.write(key)
                app.chatta.openAIChat.reset()
            }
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
