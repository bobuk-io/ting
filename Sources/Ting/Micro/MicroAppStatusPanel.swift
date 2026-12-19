// The capsule of a `running_panel: toast` run: looks like the toast, never takes keys, and a click on it
// shows the Running panel. BobukKit's toast is click-through, so this one is Ting's own.
import AppKit
import BobukUI
import SwiftUI

/// What the capsule shows, with the micro-app's name.
enum MicroAppStatus: Equatable {
    case running(String)
    /// The run ended with nothing to show: the capsule hides itself soon.
    case done(String)
}

@MainActor final class MicroAppStatusPanel {
    /// A click on the capsule.
    var onClick: (() -> Void)?
    private var panel: BobukPanel?
    private var hideTask: Task<Void, Never>?
    private let theme: ThemeStore

    init(theme: ThemeStore) {
        self.theme = theme
    }

    func show(_ status: MicroAppStatus) {
        hideTask?.cancel()
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.appearance = theme.chromeAppearance
        let hosting = ClickHostingView(rootView: StatusView(status: status, palette: theme.pickerPalette))
        hosting.onClick = { [weak self] in self?.onClick?() }
        panel.contentView = hosting
        // Done replaces the spinner in place: both have the same size.
        if case .running = status {
            panel.ignoresMouseEvents = false
            panel.place(size: hosting.fittingSize, anchor: .top(inset: 80), margin: 0, display: true)
            panel.orderFrontRegardless()
            return
        }
        panel.ignoresMouseEvents = true
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide() {
        hideTask?.cancel()
        panel?.orderOut(nil)
    }

    private func makePanel() -> BobukPanel {
        // A `.hud` never becomes key, so a dialog of the run keeps the focus; `show` lets it take clicks.
        BobukPanel(contentRect: .zero, kind: .hud)
    }
}

/// Takes the first click although its window is never key.
private final class ClickHostingView<Content: View>: NSHostingView<Content> {
    var onClick: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}

private struct StatusView: View {
    let status: MicroAppStatus
    let palette: PickerPalette

    var body: some View {
        HStack(spacing: 8) {
            TingMark(size: 12)
            Text(name).font(.system(size: 12)).foregroundStyle(Color(nsColor: palette.text)).lineLimit(2)
            mark.frame(width: 12, height: 12)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: 420)
        .background(Color(nsColor: palette.surface), in: Capsule())
        .overlay(Capsule().strokeBorder(Color(nsColor: palette.border), lineWidth: 0.75))
        .padding(12)
        .help(isRunning ? "Show the Running panel" : "")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isRunning ? .isButton : [])
    }

    private var name: String {
        switch status { case .running(let name), .done(let name): name }
    }

    private var isRunning: Bool {
        if case .running = status { true } else { false }
    }

    @ViewBuilder private var mark: some View {
        if isRunning {
            ProgressView().controlSize(.small).scaleEffect(12 / 16).accessibilityLabel("running")
        } else {
            Text("✓").font(.system(size: 12)).foregroundStyle(Color(nsColor: palette.text)).fixedSize()
                .accessibilityLabel("done")
        }
    }
}
