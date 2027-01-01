import AppKit
import SwiftUI

struct AccessibilitySettingsRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let access = model.accessibility.access
        let state = access.state
        LabeledContent {
            HStack(spacing: 8) {
                if state == .on {
                    Label(state.status, systemImage: "checkmark.circle").foregroundStyle(.secondary)
                } else {
                    Text(state.status).foregroundStyle(Color.tingAmber)
                }
                if let title = state.guideButton { Button(title) { model.accessibility.showGuide() } }
            }
        } label: {
            Text("Accessibility")
            if let note = state.note { Text(note) }
        }
        .onAppear { access.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access.refresh()
        }
    }
}
