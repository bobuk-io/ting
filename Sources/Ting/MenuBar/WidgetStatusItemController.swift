// One native menu bar item for each enabled widget with a `menuBar` in layout.yaml. The items only
// read what the resident already sent to Ting; Refresh Now goes to the resident's own schedule.
import AppKit
import Observation
import TingCore
import TingWidga

/// The native half of one item. Tests replace it and never put anything into the menu bar.
@MainActor protocol WidgetStatusItemPresenting: AnyObject {
    var menu: NSMenu? { get set }
    func show(_ state: WidgetMenuBarState)
    func remove()
}

@MainActor final class WidgetStatusItemController {
    typealias MakeItem = @MainActor (_ widgetID: String) -> WidgetStatusItemPresenting
    typealias Perform = @MainActor (WidgetMenuBarState.Action, WidgetLayout.Widget) -> Void

    private let model: AppModel
    private let makeItem: MakeItem
    private let perform: Perform
    private let now: () -> Date
    private var items: [String: WidgetStatusItem] = [:]
    private var tracking = false
    private var stopped = false
    private var wakeup: Task<Void, Never>?
    /// When the next periodic source becomes overdue without another result.
    private(set) var nextCheck: Date?

    init(model: AppModel, makeItem: @escaping MakeItem = { NativeWidgetStatusItem(widgetID: $0) },
         perform: Perform? = nil, now: @escaping () -> Date = { Date() }) {
        self.model = model
        self.makeItem = makeItem
        self.perform = perform ?? { [weak model] action, widget in
            if let model { Self.perform(action, widget, model: model) }
        }
        self.now = now
        refresh()
    }

    /// Before Ting quits: the items keep their last state until the process ends, which removes them.
    /// Removing them here could make macOS forget the places the person gave them.
    func stop() {
        stopped = true
        wakeup?.cancel()
    }

    /// The existing flows of Settings and Selecta. None of them grants an approval by itself.
    private static func perform(_ action: WidgetMenuBarState.Action, _ widget: WidgetLayout.Widget, model: AppModel) {
        guard let block = widget.menuBar?.block else { return }
        switch action {
        case .refresh: model.retryWidget(block)
        case .reload: model.reloadWidgaCatalog()
        case .approve:
            guard let source = model.widgaCatalog?.entries.first(where: { $0.id == block })?.definition?.source else { return }
            // Let the menu finish closing first, so the panel keeps keyboard focus.
            DispatchQueue.main.async { model.openWidgetLock(.approval(micro: source.micro), widgetID: widget.id) }
        case .allowAccess:
            DispatchQueue.main.async { model.openWidgetLock(.accessibility, widgetID: widget.id) }
        }
    }

    /// Brings the items in line with the settings, the catalog, the states and the data, and
    /// subscribes to their next change.
    func refresh() {
        guard !stopped else { return }
        if tracking {
            update()
        } else {
            tracking = true
            withObservationTracking { update() } onChange: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.tracking = false
                    self?.refresh()
                }
            }
        }
    }

    private func update() {
        let settings = model.config.widga
        let catalog = settings.enabled ? model.widgaCatalog : nil
        let widgets = (catalog?.layout?.menuBarWidgets(disabled: Set(settings.disabled)) ?? [])
            .filter { settings.isMenuBarVisible($0.id) }
        let kept = Set(widgets.map(\.id))
        for (id, item) in items where !kept.contains(id) {
            item.remove()
            items[id] = nil
        }
        let time = now()
        var next: Date?
        for widget in widgets {
            let item = items[widget.id] ?? WidgetStatusItem(makeItem(widget.id), now: now, perform: perform)
            items[widget.id] = item
            if let due = item.update(widget, model: model, now: time) { next = min(next ?? due, due) }
        }
        nextCheck = next
        wakeup?.cancel()
        wakeup = next.map { due in
            // Slightly late on purpose: data is overdue only after this moment.
            Task { [weak self, delay = max(0, due.timeIntervalSince(time)) + 0.1] in
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                self?.refresh()
            }
        }
    }
}

/// One widget's item: its retained good texts, its state and its menu.
@MainActor private final class WidgetStatusItem: NSObject, NSMenuDelegate {
    /// What the bound texts depend on. The same data is not decoded again for every change nearby.
    private struct Key: Equatable {
        let menuBar: WidgetLayout.MenuBar
        let decode: WidgetDefinition.Decode
        let data: Data
    }

    private let item: WidgetStatusItemPresenting
    private let now: () -> Date
    private let perform: WidgetStatusItemController.Perform
    private var widget: WidgetLayout.Widget?
    private var state: WidgetMenuBarState?
    private var freshness = WidgetMenuBarFreshness()
    private var bound: (key: Key, result: Result<WidgetMenuBarContent, WidgetError>)?
    /// The last texts that did bind, and when their data arrived.
    private var good: (menuBar: WidgetLayout.MenuBar, content: WidgetMenuBarContent, at: Date)?

    init(_ item: WidgetStatusItemPresenting, now: @escaping () -> Date, perform: @escaping WidgetStatusItemController.Perform) {
        self.item = item
        self.now = now
        self.perform = perform
        super.init()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
    }

    func remove() { item.remove() }

    /// Returns when the data becomes overdue, if that is still ahead.
    func update(_ widget: WidgetLayout.Widget, model: AppModel, now: Date) -> Date? {
        guard let menuBar = widget.menuBar else { return nil }
        self.widget = widget
        let entry = model.widgaCatalog?.entries.first { $0.id == menuBar.block }
        let source = entry?.definition?.source
        let record = model.widgaPanelData[menuBar.block]
        let hidesErrors = model.config.widga.isFailureSuppressed(menuBar.block)
        let local = bind(menuBar, source: source, record: record)
        let resident = model.widgaStates[menuBar.block]

        var input = WidgetMenuBarState.Input(name: widget.id)
        input.icon = menuBar.icon.flatMap { NativeWidgetStatusItem.symbol($0) == nil ? nil : $0 }
        input.text = good?.content.text
        input.tooltip = good?.content.tooltip
        input.hasData = good != nil
        input.report = report(entry, model: model, resident: resident, local: local)
        input.isOutdated = freshness.observe(input.report, updated: good?.at, hidesErrors: hidesErrors)
            || (good != nil && record?.previousRun == true)
        input.hidesErrors = hidesErrors
        input.usesMicroApp = source.map { $0.system == nil } ?? false
        input.usesAccessibility = source?.isBadges ?? false
        // A stream decides itself when to report, and the clock is always current.
        input.canRefresh = source.map { !$0.isStream && !$0.isClock } ?? false && resident?.canRefresh ?? false
        var due: Date?
        if let source, let at = good?.at {
            input.isOverdue = WidgetPanels.isOverdue(source, at: at, now: now)
            if !input.isOverdue { due = WidgetPanels.overdueDate(source, at: at) }
        }
        let next = WidgetMenuBarState(input)
        if next != state {
            state = next
            item.show(next)
        }
        return due
    }

    /// Binds a new record and keeps the last good texts. Returns why this record has none.
    /// On the main thread: a record has at most 32 KiB and comes at most once a second.
    private func bind(_ menuBar: WidgetLayout.MenuBar, source: WidgetDefinition.Source?, record: WidgetPanelEntry?) -> String? {
        if good?.menuBar != menuBar { good = nil }
        guard let record, let source else {
            good = nil
            bound = nil
            return nil
        }
        guard let data = record.data else {
            return record.tooLarge ? "The result is larger than \(WidgetPanelData.byteLimit / 1024) KiB, too large for the menu bar." : nil
        }
        let key = Key(menuBar: menuBar, decode: source.decode, data: data)
        if bound?.key != key {
            bound = (key, Result { try WidgetMenuBarContent(menuBar, decode: source.decode, data: data) }
                .mapError { $0 as? WidgetError ?? WidgetError(String(describing: $0)) })
        }
        switch bound?.result {
        case .success(let content): good = (menuBar, content, record.at)
        case .failure(let error): return error.description
        case nil: break
        }
        return nil
    }

    /// Settings › Widga explains the block's problems before the first resident report; so does the item.
    private func report(_ entry: WidgetCatalog.Entry?, model: AppModel, resident: WidgetRuntimeState?,
                        local: String?) -> WidgetMenuBarState.Report {
        guard let entry, let source = entry.definition?.source else {
            return .problem(.failed("Its block file has an error. See Settings › Widga."))
        }
        let row = WidgaRow(entry, model: model)
        switch row.status {
        case .approval: return .problem(.approval(micro: source.micro))
        case .accessibility: return .problem(.accessibility)
        case .stopped: return .problem(.stopped)
        case .failed, .invalid, .layoutError, .unsupported, .unplaced: return .problem(.failed(row.detail))
        case .waiting, .retrying, .visible, .hidden, .hiddenBySelecta, .hiddenByStyle, .disabled, .off: break
        }
        // Until the resident reports a result, a record that does not bind is from an earlier source.
        if row.status == .waiting { return resident == nil ? .unknown : .waiting }
        if let local { return .problem(.failed(local)) }
        return row.status == .retrying ? .refreshing : .current
    }

    // MARK: Menu

    /// Built when it opens: name, state, reason, last update, then the actions.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let state else { return }
        menu.addItem(note(state.name))
        menu.addItem(note(state.status, symbol: state.mark?.symbolName))
        if let reason = state.reason { menu.addItem(note(reason)) }
        menu.addItem(note(good.map { "Updated " + WidgetPanels.ageText(now().timeIntervalSince($0.at)) } ?? "No data yet"))
        menu.addItem(.separator())
        for (tag, action) in WidgetMenuBarState.Action.allCases.enumerated() where state.listedActions.contains(action) {
            let row = NSMenuItem(title: action.title, action: #selector(choose), keyEquivalent: "")
            row.target = self
            row.tag = tag
            row.isEnabled = state.enabledActions.contains(action)
            menu.addItem(row)
        }
    }

    private func note(_ text: String, symbol: String? = nil) -> NSMenuItem {
        let row = NSMenuItem(title: text.count > 90 ? String(text.prefix(89)) + "…" : text, action: nil, keyEquivalent: "")
        row.isEnabled = false
        row.toolTip = text
        row.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        return row
    }

    @objc private func choose(_ sender: NSMenuItem) {
        let action = WidgetMenuBarState.Action.allCases[sender.tag]
        // The state may have changed while the menu was open.
        guard let widget, state?.enabledActions.contains(action) == true else { return }
        perform(action, widget)
    }
}

/// An `NSStatusItem` with a template image, so it follows the menu bar's own colors.
@MainActor final class NativeWidgetStatusItem: WidgetStatusItemPresenting {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    var menu: NSMenu? {
        get { item.menu }
        set { item.menu = newValue }
    }

    init(widgetID: String) {
        // macOS keeps the place the person gave this widget, whatever the order of creation.
        item.autosaveName = "widga." + widgetID
        item.isVisible = true
        // Equal digit widths: a clock or a counter does not move its neighbors.
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    }

    func remove() { NSStatusBar.system.removeStatusItem(item) }

    func show(_ state: WidgetMenuBarState) {
        guard let button = item.button else { return }
        button.image = Self.image(icon: state.icon, mark: state.mark)
        button.title = state.title
        button.imagePosition = button.image == nil ? .noImage : state.title.isEmpty ? .imageOnly : .imageLeading
        button.appearsDisabled = state.isStale
        button.toolTip = state.tooltip
        button.setAccessibilityLabel(state.accessibilityLabel)
    }

    static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
    }

    /// The widget's icon and the state's mark side by side; nil when there is neither.
    static func image(icon: String?, mark: WidgetMenuBarState.Mark?) -> NSImage? {
        let parts = [icon, mark?.symbolName].compactMap { $0.flatMap(symbol) }
        guard !parts.isEmpty else { return nil }
        let gap: CGFloat = 3
        let size = NSSize(width: parts.map(\.size.width).reduce(CGFloat(parts.count - 1) * gap, +),
                          height: parts.map(\.size.height).max() ?? 0)
        let image = NSImage(size: size, flipped: false) { _ in
            var x: CGFloat = 0
            for part in parts {
                part.draw(in: NSRect(x: x, y: (size.height - part.size.height) / 2, width: part.size.width, height: part.size.height))
                x += part.size.width + gap
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
