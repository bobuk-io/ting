import AppKit
import BobukSystem
import BobukUI
import EventKit
import SwiftUI
import TingCore

final class SchedulePanel: BobukPanel {
    /// ⌘+ / ⌘− (1 or -1) and ⌘0 (0): the panel text scale.
    var onTextZoom: ((Int) -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let steps = PanelTextScale.zoomSteps(event), let onTextZoom { onTextZoom(steps); return true }
        return super.performKeyEquivalent(with: event)
    }

    /// The standard width; the card fills the window, so the visible edge is the resize edge.
    static let width: CGFloat = 600

    /// What a key does in the shown view, given whether an input method is composing; nil passes the key on.
    var actionForKey: ((NSEvent, Bool) -> ScheduleKeyAction?)?
    var onAction: ((ScheduleKeyAction) -> Void)?
    var onRefresh: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    /// ⌘K: the actions menu.
    var onShowActions: (() -> Void)?
    /// The header was dragged to another place, or double-clicked (`ScheduleDragArea`).
    var onMoved: (() -> Void)?
    var onResetPlace: (() -> Void)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 620), kind: .launcher)
        // A titled window, as Chatta's: macOS puts its resize zone on the edge and a few points outside it.
        // A borderless one only resizes from a thin band inside the edge, over the content.
        styleMask.formUnion([.titled, .fullSizeContentView, .resizable])
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }
        // Only the header moves it, see `ScheduleDragArea`.
        isMovable = false
        onCommandKey = { [unowned self] event, _ in
            if KeyEquivalent.isCommand(event, latin: "r") {
                if !event.isARepeat { onRefresh?() }
                return true
            }
            if SettingsOpener.isShortcut(latin: KeyEquivalent.latin(of: event), flags: event.modifierFlags) {
                if !event.isARepeat { onOpenSettings?() }
                return true
            }
            if PanelActionMenu.isShortcut(event) {
                if !event.isARepeat { onShowActions?() }
                return true
            }
            // Its own ⌘ keys: the panel swallows the rest, so they would never reach `sendEvent`.
            return event.modifierFlags.contains(.command) && handleKey(event)
        }
    }

    /// A double-click on the hidden title bar zooms a titled window (System Settings › Desktop & Dock);
    /// the panel keeps the size the person dragged.
    override func zoom(_ sender: Any?) {}

    /// Day: a sideways two-finger scroll slides the days.
    var slidesDays: (() -> Bool)?
    private var sideways: CGFloat = 0
    private static let pointsPerDay: CGFloat = 60

    /// Days to slide by for a sideways scroll, 0 while it adds up; nil for any other scroll. The momentum after the
    /// fingers lift is dropped, so the days stop where the fingers do.
    private func sidewaysDays(_ event: NSEvent) -> Int? {
        if event.phase == .began { sideways = 0 }
        guard event.hasPreciseScrollingDeltas, slidesDays?() == true,
              abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return nil }
        guard event.momentumPhase.isEmpty else { return 0 }
        sideways -= event.scrollingDeltaX
        let days = Int(sideways / Self.pointsPerDay)
        sideways -= CGFloat(days) * Self.pointsPerDay
        return days
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, let days = sidewaysDays(event) {
            if days != 0 { onAction?(.slideDays(days)) }
            return
        }
        if event.type == .keyDown, handleKey(event) { return }
        super.sendEvent(event)
    }

    /// The panel's own keys (`ScheduleKeys`); true when the key is taken.
    func handleKey(_ event: NSEvent) -> Bool {
        guard let action = actionForKey?(event, KeyEquivalent.isComposing(in: self)) else { return false }
        // A held key goes on with moves only: H, Space and the views would flicker.
        if !event.isARepeat || action.repeats { onAction?(action) }
        return true
    }
}

private extension ScheduleKeyAction {
    var repeats: Bool {
        switch self {
        case .move, .moveEvent, .moveEventDay, .focusEvent, .jumpInDay, .scrollDetails: true
        default: false
        }
    }
}

@MainActor
final class ScheduleController: NSObject {
    typealias OpenURL = (URL) -> Bool
    typealias CanOpenAppURL = (URL) -> Bool

    let model: ScheduleModel
    private(set) var panel: SchedulePanel?
    private let defaults: UserDefaults
    private var sizeAtDragStart: CGSize?
    private var observers: [NSObjectProtocol] = []
    private var clockLoop: Task<Void, Never>?
    private var safetyRefreshLoop: Task<Void, Never>?
    private var eventRefresh: Task<Void, Never>?
    private var viewLoad: Task<Void, Never>?
    private var glanceEnabled = false
    private let presentsWindow: Bool
    private let openURL: OpenURL
    private let canOpenAppURL: CanOpenAppURL
    private var openTarget: ScheduleOpenTarget = .mySchedule
    var onOpenSettings: (() -> Void)?
    /// The gear or ⌘K: the actions menu over the panel.
    var onShowActions: (() -> Void)?
    var onGlanceChanged: (() -> Void)?
    /// Why a key did nothing: over the panel, so that nothing in it moves.
    var onToast: ((String, ToastKind) -> Void)?

    /// The usable part of the screen the panel is on; a test gives its own, for a panel that is on none.
    var visibleFrame: (SchedulePanel) -> NSRect? = { $0.screen?.visibleFrame }

    var isOpen: Bool { model.isOpen }

    /// The actions of the panel and its selected event; each runs what its key does.
    func panelActions() -> [PanelMenuAction] {
        ScheduleView.actions(model: model, onRefresh: { [weak self] in self?.refresh() }, onClose: { [weak self] in self?.close() },
                             perform: { [weak self] in self?.perform($0) })
    }

    init(model: ScheduleModel, presentsWindow: Bool = true,
         canOpenAppURL: CanOpenAppURL? = nil, openURL: OpenURL? = nil,
         defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.model = model
        self.presentsWindow = presentsWindow
        self.canOpenAppURL = canOpenAppURL ?? { NSWorkspace.shared.urlForApplication(toOpen: $0) != nil }
        self.openURL = openURL ?? { NSWorkspace.shared.open($0) }
        super.init()
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            })
        observers.append(NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.calendarStoreDidChange() }
            })
    }

    deinit {
        clockLoop?.cancel()
        safetyRefreshLoop?.cancel()
        eventRefresh?.cancel()
        viewLoad?.cancel()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    func configure(_ config: Config) {
        let changedInputs = model.selectedCalendarIDs != config.schedule.calendars || model.meetingHosts != config.schedule.meetingHosts
        model.configure(config)
        openTarget = config.schedule.openTarget
        let enabled = config.schedule.showInSelecta && config.schedule.calendars != []
        if enabled != glanceEnabled {
            glanceEnabled = enabled
            safetyRefreshLoop?.cancel()
            safetyRefreshLoop = enabled ? Task { [weak self] in
                while !Task.isCancelled {
                    await self?.refreshIfIdle()
                    do { try await Task.sleep(for: .seconds(15 * 60)) } catch { return }
                    if self == nil { return }
                }
            } : nil
        } else if enabled && changedInputs && !isOpen {
            refreshGlanceIfNeeded()
        }
        if changedInputs && isOpen { refresh() }
        if !enabled && !isOpen {
            eventRefresh?.cancel()
            eventRefresh = nil
        }
        onGlanceChanged?()
    }

    func glance(at date: Date = Date()) -> ScheduleGlance? {
        glanceEnabled ? model.glance(at: date) : nil
    }

    func refreshGlanceIfNeeded() {
        guard glanceEnabled, eventRefresh == nil, model.isSnapshotStale || glance() == nil else { return }
        Task { await refreshIfIdle() }
    }

    @discardableResult
    func joinFromSelecta(_ shown: ScheduleGlance.Join, at date: Date = Date()) -> Bool {
        guard !model.isSnapshotStale, let current = glance(at: date)?.join(for: shown.eventID),
              current.url == shown.url, current.nativeAppURL == shown.nativeAppURL else { return false }
        return openMeetingURL(current.url, nativeAppURL: current.nativeAppURL)
    }

    private func openMeetingURL(_ url: URL, nativeAppURL: URL?) -> Bool {
        if let appURL = nativeAppURL, canOpenAppURL(appURL) {
            return openURL(appURL) || openURL(url)
        }
        return openURL(url)
    }

    private func refreshIfIdle() async {
        guard eventRefresh == nil, !model.isLoading else { return }
        await refreshSchedule()
    }

    private func refreshSchedule(at date: Date = Date(), calendar: Calendar = .current) async {
        await model.refresh(at: date, calendar: calendar)
        onGlanceChanged?()
        // While the panel is closed only selecta reads the calendar, and only its days.
        if isOpen { await model.loadBrowse() }
    }

    /// Every key and button of the panel.
    func perform(_ action: ScheduleKeyAction) {
        switch model.apply(action) {
        case .handled: break
        case .load: browse()
        case .join: join()
        case .open: openEvent()
        }
    }

    /// Reads what the view shows now, instead of what an earlier key asked for.
    private func browse() {
        guard isOpen else { return }
        viewLoad?.cancel()
        viewLoad = Task { [weak self] in await self?.model.loadBrowse() }
    }

    func keyAction(_ event: NSEvent, composing: Bool) -> ScheduleKeyAction? {
        let flags = event.modifierFlags
        var modifiers: ScheduleKeyModifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        let browser = model.browser
        return ScheduleKeys.action(keyCode: event.keyCode, latin: KeyEquivalent.latin(of: event), modifiers: modifiers,
                                   composing: composing, mode: model.mode, dayCount: browser.dayCount,
                                   paneShown: browser.paneShown, paneFocused: browser.paneFocused,
                                   hasFocusedEvent: browser.focusedEventID != nil, eventIsPicked: browser.hasPickedEvent)
    }

    func advanceClock(to date: Date = Date(), calendar: Calendar = .current) async {
        guard isOpen else { return }
        let viewMoved = model.updateNow(date, calendar: calendar)
        guard eventRefresh == nil else { return }
        // A new local day or time zone moves selecta's days too.
        if model.needsNewScheduleWindow(at: date, calendar: calendar) {
            await refreshSchedule(at: date, calendar: calendar)
        } else if viewMoved {
            browse()
        }
    }

    /// Just past it, so that the minute shown is the new one.
    nonisolated static func untilNextMinute(from date: Date) -> TimeInterval {
        60 - date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60) + 0.02
    }

    private func calendarStoreDidChange() {
        model.calendarStoreDidChange()
        guard isOpen || glanceEnabled else { return }
        eventRefresh?.cancel()
        eventRefresh = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard let self else { return }
            self.eventRefresh = nil
            await self.refreshSchedule()
        }
    }

    func toggle() {
        if isOpen { close(keepSearch: true) } else { open() }
    }

    /// Opens a still-visible Selecta event in My Schedule or Calendar.
    func openFromSelecta(eventID: String, at date: Date = Date()) -> Bool {
        guard !model.isSnapshotStale, let glance = glance(at: date),
              let event = [glance.current, glance.next].compactMap({ $0 }).first(where: { $0.id == eventID }) else { return false }
        switch openTarget {
        case .mySchedule:
            open(eventID: event.id, at: date)
            return true
        case .calendar:
            guard let url = event.calendarURL else { return false }
            return openURL(url)
        }
    }

    func open(eventID: String? = nil, at date: Date = Date()) {
        if isOpen {
            if let eventID {
                model.selectEvent(eventID)
                browse()
            }
            return
        }
        model.updateNow(date)
        model.setOpen(true)
        if let eventID { model.selectEvent(eventID) }
        // A pending refresh after a calendar change reads selecta's days itself.
        if eventRefresh == nil { Task { await refreshSchedule() } } else { browse() }
        clockLoop?.cancel()
        clockLoop = Task { [weak self] in
            while !Task.isCancelled {
                // On the minute, as the clock in the menu bar.
                do { try await Task.sleep(for: .seconds(Self.untilNextMinute(from: Date())), tolerance: .milliseconds(50)) } catch { return }
                guard let self, self.isOpen else { return }
                await self.advanceClock()
            }
        }
        guard presentsWindow else { return }
        let panel = self.panel ?? makePanel()
        place(panel, in: Screens.underPointer?.visibleFrame)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    /// Hides My Schedule and forgets the day and event it was left on. A focus loss, its hotkey, the leader and a switch
    /// to another Ting panel pass `keepSearch: true`: they stay for `Config.keepSearchFor`.
    func close(keepSearch: Bool = false) {
        guard isOpen else { return }
        clockLoop?.cancel()
        clockLoop = nil
        viewLoad?.cancel()
        // First: hiding resigns key, and that focus loss must find the panel already closed.
        model.setOpen(false, keepsPlace: keepSearch)
        firstVisible = nil
        panel?.orderOut(nil)
    }

    /// Drops the place kept by an earlier close: the next open starts on today.
    func forgetSearch() { model.forgetPlace() }

    func refresh() {
        eventRefresh?.cancel()
        eventRefresh = nil
        model.browser.invalidate()
        Task { await refreshSchedule() }
    }
    func requestAccess() {
        Task {
            await model.requestAccess()
            onGlanceChanged?()
        }
    }

    /// ↩: join the selected event's meeting, with H too. A message stays after the next key, which can be H, so none
    /// names an event or a service.
    func join() {
        guard canActOnEvents(), let event = model.actionTarget else { return }
        guard let meeting = event.meeting else { return notify("No meeting link found in this event.", .warning) }
        guard openMeetingURL(meeting.url, nativeAppURL: meeting.nativeAppURL) else { return notify("Could not open the meeting.", .error) }
        close()
    }

    /// ⌘O: the selected event in Calendar. Not a day: only a script can show one, and that asks to control Calendar.
    func openEvent() {
        guard canActOnEvents(), !model.browser.eventsHidden, let event = model.actionTarget else { return }
        guard let url = event.calendarURL, openURL(url) else { return notify("Could not open the event in Calendar.", .error) }
        close()
    }

    private func canActOnEvents() -> Bool {
        guard model.isStale else { return true }
        notify("Calendar changed. Try again after it refreshes.", .warning)
        return false
    }

    private func notify(_ message: String, _ kind: ToastKind) { onToast?(message, kind) }

    func openPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") else { return }
        NSWorkspace.shared.open(url)
    }

    /// Size and place the panel: on open, on the screen under the pointer, and again on its own screen after
    /// ⌘+ / ⌘− / ⌘0, which change the text and widen the panel only below the minimum width for that text.
    func place(_ panel: SchedulePanel, in visible: NSRect?) {
        guard let visible else { return }
        let offset = storedPanelOffset
        // Moved from its own place, it may fill the screen.
        let available = offset != nil ? visible.size
            : CGSize(width: visible.width - 40, height: PanelPlacement.top(in: visible, anchor: .upper()) - visible.minY - 20)
        let scale = PanelTextScale.ting.value
        let size = SchedulePanelSize.size(stored: storedPanelSize, available: available, textScale: scale)
        panel.minSize = SchedulePanelSize.minimumSize(available: available, textScale: scale)
        model.maxCardWidth = size.width
        panel.setFrame(SchedulePanelSize.frame(size: size, in: visible, offset: offset), display: false)
    }

    /// The header was dragged: the panel opens there next time, on any screen.
    func panelDidMove(_ panel: SchedulePanel, in visible: NSRect?) {
        beforeCommands = nil
        guard let visible else { return }
        storedPanelOffset = SchedulePanelSize.offset(of: panel.frame, in: visible)
    }

    func resetPlace(_ panel: SchedulePanel, in visible: NSRect?) {
        beforeCommands = nil
        storedPanelOffset = nil
        place(panel, in: visible)
    }

    private static let beforeCommandsKey = "scheduleCardBeforeCommands"

    /// The stored size and place before the first window command, for `restore`, also after a restart; nil when there is
    /// nothing to restore. A value that was not stored then has no entry, so an empty dictionary is a starting point too.
    /// What the person does by hand (a drag, a resize, a double-click on the header) removes it: the next command starts anew.
    private var beforeCommands: (size: CGSize?, offset: CGSize?)? {
        get {
            guard let saved = defaults.dictionary(forKey: Self.beforeCommandsKey) else { return nil }
            func value(_ key: String) -> CGSize? {
                guard let pair = saved[key] as? [Double], pair.count == 2, pair.allSatisfy(\.isFinite) else { return nil }
                return CGSize(width: pair[0], height: pair[1])
            }
            return (value("size"), value("offset"))
        }
        set {
            firstVisible = nil
            guard let newValue else { return defaults.removeObject(forKey: Self.beforeCommandsKey) }
            let values = ["size": newValue.size, "offset": newValue.offset].compactMapValues { $0 }
            defaults.set(values.mapValues { [Double($0.width), Double($0.height)] }, forKey: Self.beforeCommandsKey)
        }
    }

    /// The screen the panel was on before the first command. Only until it closes: it opens on the one under the pointer.
    private var firstVisible: NSRect?

    /// A window command while the panel is open. `WindowManager` cannot do it: it moves the window of the app in front, and
    /// the panel never brings Ting there. The result is kept as if it was dragged; another display keeps the size and the
    /// place, as on the next open. `strip` is the one of Stage Manager to leave free.
    func run(_ command: WindowCommand, gap: Double, displays: [WindowDisplay], strip: StageManagerLayout?) {
        guard isOpen, let panel else { return }
        do {
            let screen = try WindowAccessibilityWorker.display(of: panel.frame, among: displays)
            let visible = displays[screen].visibleFrame
            if command == .restore {
                guard let before = beforeCommands else { throw WindowManagementError.noRestoreFrame }
                let target = firstVisible ?? visible
                (storedPanelSize, storedPanelOffset, beforeCommands) = (before.size, before.offset, nil)
                return place(panel, in: target)
            }
            let target = try WindowAccessibilityWorker.destination(of: command, current: panel.frame, on: screen,
                                                                   displays: displays.map { $0.reservingStageManager(strip) }, gap: gap)
            if beforeCommands == nil {
                beforeCommands = (storedPanelSize, storedPanelOffset)
                firstVisible = visible
            }
            if target.display == screen {
                storedPanelSize = SchedulePanelSize.stored(from: target.frame.size)
                storedPanelOffset = SchedulePanelSize.offset(of: target.frame, in: visible)
            }
            place(panel, in: displays[target.display].visibleFrame)
        } catch { notify(error.localizedDescription, .error) }
    }

    private static let panelSizeKey = "scheduleCardSize"

    /// The size dragged last, in points; one size for every screen.
    private var storedPanelSize: CGSize? {
        get {
            guard let pair = defaults.array(forKey: Self.panelSizeKey) as? [Double], pair.count == 2 else { return nil }
            return CGSize(width: pair[0], height: pair[1])
        }
        set {
            guard let newValue else { return defaults.removeObject(forKey: Self.panelSizeKey) }
            defaults.set([Double(newValue.width), Double(newValue.height)], forKey: Self.panelSizeKey)
        }
    }

    private static let panelOffsetKey = "scheduleCardOffset"

    /// How far the panel was dragged from its own place; nil when it was not.
    private var storedPanelOffset: CGSize? {
        get {
            guard let pair = defaults.array(forKey: Self.panelOffsetKey) as? [Double], pair.count == 2,
                  pair.allSatisfy(\.isFinite) else { return nil }
            return CGSize(width: pair[0], height: pair[1])
        }
        set {
            guard let newValue else { return defaults.removeObject(forKey: Self.panelOffsetKey) }
            defaults.set([Double(newValue.width), Double(newValue.height)], forKey: Self.panelOffsetKey)
        }
    }

    private func panelDidResize(_ panel: SchedulePanel, ended: Bool) {
        model.maxCardWidth = panel.frame.width
        guard ended else { return }
        defer { sizeAtDragStart = nil }
        guard let before = sizeAtDragStart, panel.frame.size != before else { return }
        beforeCommands = nil
        storedPanelSize = SchedulePanelSize.stored(after: panel.frame.size, before: before, previous: storedPanelSize)
        // The left and the top edge move the place of a dragged panel; one in its own place is centered again.
        if storedPanelOffset != nil { panelDidMove(panel, in: visibleFrame(panel)) }
    }

    func makePanel() -> SchedulePanel {
        let panel = SchedulePanel()
        panel.bindTheme(.ting)
        panel.onTextZoom = { [weak self, weak panel] steps in
            PanelTextScale.ting.zoom(steps)
            if let self, let panel { self.place(panel, in: self.visibleFrame(panel)) }
        }
        for (name, ended) in [(NSWindow.didResizeNotification, false), (NSWindow.didEndLiveResizeNotification, true)] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: panel, queue: .main) {
                [weak self, weak panel] _ in
                MainActor.assumeIsolated {
                    guard let self, let panel, panel.inLiveResize || ended else { return }
                    self.panelDidResize(panel, ended: ended)
                }
            })
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willStartLiveResizeNotification, object: panel, queue: .main) { [weak self, weak panel] _ in
                MainActor.assumeIsolated { self?.sizeAtDragStart = panel?.frame.size }
            })
        panel.onMoved = { [weak self, weak panel] in
            if let self, let panel { self.panelDidMove(panel, in: self.visibleFrame(panel)) }
        }
        panel.onResetPlace = { [weak self, weak panel] in
            if let self, let panel { self.resetPlace(panel, in: self.visibleFrame(panel)) }
        }
        panel.onDismiss = { [weak self] reason in self?.close(keepSearch: reason == .resignedKey) }
        panel.actionForKey = { [weak self] event, composing in self?.keyAction(event, composing: composing) }
        panel.onAction = { [weak self] in self?.perform($0) }
        panel.slidesDays = { [weak self] in self?.model.mode == .day }
        panel.onRefresh = { [weak self] in self?.refresh() }
        panel.onOpenSettings = { [weak self] in self?.onOpenSettings?() }
        panel.onShowActions = { [weak self] in self?.onShowActions?() }
        let view = ScheduleView(model: model,
                                onRefresh: { [weak self] in self?.refresh() },
                                onRequestAccess: { [weak self] in self?.requestAccess() },
                                onOpenPrivacy: { [weak self] in self?.openPrivacySettings() },
                                onSelect: { [weak self] id in self?.model.select(id) },
                                onFocusEvent: { [weak self] id in self?.model.browser.focus(id) },
                                onFocusInPane: { [weak self] id in self?.model.browser.focusInPane(id) },
                                onClose: { [weak self] in self?.close() },
                                onShowActions: { [weak self] in self?.onShowActions?() },
                                perform: { [weak self] in self?.perform($0) })
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        // The hidden title bar would push the card down by its height, away from the panel's top edge.
        hosting.safeAreaRegions = []
        // Not the content view itself: in an app with a SwiftUI `App`, SwiftUI resizes the window of such a view
        // to the card's fixed width, also with no `sizingOptions`. That looped in layout until AppKit threw.
        let container = NSView(frame: panel.contentLayoutRect)
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        panel.contentView = container
        self.panel = panel
        return panel
    }
}
