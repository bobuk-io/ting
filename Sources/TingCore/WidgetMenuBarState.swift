import Foundation

/// What the menu bar item of one widget says, from facts Ting already has in memory: no AppKit,
/// no source and no clock of its own. Every state has words and a symbol, never only a color.
public struct WidgetMenuBarState: Equatable, Sendable {
    /// Why the selected block cannot update.
    public enum Problem: Equatable, Sendable {
        case approval(micro: String)
        case accessibility
        /// The resident failed three times in a minute.
        case stopped
        case failed(String)

        /// Errors off for a block hides the marks of these; a lock or a stopped Widga stays visible.
        var respectsErrorsSwitch: Bool {
            switch self {
            case .accessibility, .failed: true
            case .approval, .stopped: false
            }
        }
    }

    /// The last word of the resident about the selected block.
    public enum Report: Equatable, Sendable {
        /// Nothing yet since a reload or a restart.
        case unknown
        case waiting, refreshing, current
        case problem(Problem)
    }

    /// The symbol beside the icon and the text.
    public enum Mark: Equatable, Sendable {
        case waiting, stale, failure, locked

        public var symbolName: String {
            switch self {
            case .waiting: "ellipsis"
            case .stale: "clock.badge.exclamationmark"
            case .failure: "exclamationmark.triangle"
            case .locked: "lock"
            }
        }
    }

    public enum Action: CaseIterable, Sendable {
        case refresh, approve, allowAccess, reload

        public var title: String {
            switch self {
            case .refresh: "Refresh Now"
            case .approve: "Review Approval…"
            case .allowAccess: "Allow Accessibility…"
            case .reload: "Reload Widga"
            }
        }
    }

    public struct Input: Sendable {
        public var name: String
        public var icon: String?
        /// The texts bound to the last good data; nil without data or without a template.
        public var text: String?
        public var tooltip: String?
        public var hasData = false
        public var report = Report.unknown
        /// The data is from before a failure, a restart or a new source. See `WidgetMenuBarFreshness`.
        public var isOutdated = false
        /// A periodic source is late.
        public var isOverdue = false
        /// Errors is off for the block.
        public var hidesErrors = false
        public var canRefresh = false
        public var usesMicroApp = false
        public var usesAccessibility = false

        public init(name: String) { self.name = name }
    }

    /// Longer texts end with an ellipsis: one item must not push the others out of the menu bar.
    public static let titleLimit = 40
    public static let tooltipLimit = 1000

    public let name: String
    public let icon: String?
    /// Empty only beside an icon.
    public let title: String
    public let mark: Mark?
    /// The data on the item may be old.
    public let isStale: Bool
    public let status: String
    public let reason: String?
    public let tooltip: String
    public let accessibilityLabel: String
    public let listedActions: [Action]
    public let enabledActions: Set<Action>

    public init(_ input: Input) {
        let problem: Problem? = if case .problem(let problem) = input.report { problem } else { nil }
        let isLocked = if case .approval = problem { true } else { false }
        // As in Selecta, a lock replaces the data of a program that may no longer run.
        let hasData = input.hasData && !isLocked
        let isQuiet = problem.map { $0.respectsErrorsSwitch && input.hidesErrors } ?? false
        let isLate = input.isOutdated || input.isOverdue
        let isStale = hasData && (isLate || (problem != nil && !isQuiet))

        let refreshing = input.report == .refreshing
        var status: String
        var reason: String?
        var mark: Mark?
        switch problem {
        case .approval(let micro):
            status = "Needs approval"
            reason = "Review the micro-app \(micro) before it can run."
            mark = .locked
        case .accessibility:
            status = "Needs Accessibility access"
            mark = .locked
        case .stopped:
            status = "Widga stopped"
            reason = "It failed repeatedly. Reload Widga to retry."
            mark = .failure
        case .failed(let detail):
            status = "Update failed"
            reason = detail
            mark = .failure
        case nil:
            if !hasData {
                status = refreshing ? "Refreshing…" : "Waiting for data"
                mark = .waiting
            } else if isStale {
                status = refreshing ? "Refreshing…" : input.isOutdated ? "Waiting for new data" : "Update is overdue"
                mark = .stale
            } else {
                status = refreshing ? "Refreshing…" : "Up to date"
            }
        }
        if isQuiet { mark = isStale ? .stale : nil }
        if isStale { status += " · showing old data" }

        let text = hasData ? input.text.map { Self.line($0, limit: Self.titleLimit) } ?? "" : ""
        name = input.name
        icon = input.icon
        title = text.isEmpty && input.icon == nil ? input.name : text
        self.mark = mark
        self.isStale = isStale
        self.status = status
        self.reason = reason
        let custom = hasData ? input.tooltip.map { Self.clipped($0, limit: Self.tooltipLimit) } ?? "" : ""
        tooltip = [custom, "\(input.name): \(status)", reason ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
        accessibilityLabel = [input.name, text, status, reason ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")

        listedActions = Action.allCases.filter {
            switch $0 {
            case .refresh, .reload: true
            case .approve: input.usesMicroApp
            case .allowAccess: input.usesAccessibility
            }
        }
        var enabled = Set<Action>()
        switch problem {
        case .approval: enabled = [.approve]
        case .stopped: enabled = [.reload]
        case .accessibility:
            enabled = [.allowAccess]
            if input.canRefresh { enabled.insert(.refresh) }
        case .failed:
            enabled = [.reload]
            if input.canRefresh { enabled.insert(.refresh) }
        case nil:
            if input.canRefresh { enabled = [.refresh] }
        }
        enabledActions = enabled
    }

    /// One line: line breaks and runs of spaces become one space.
    static func line(_ text: String, limit: Int) -> String {
        // A record may have 32 KiB; only its start can fit.
        let words = text.prefix(limit * 20).split { $0.isWhitespace || $0.isNewline }
        return clipped(words.joined(separator: " "), limit: limit)
    }

    static func clipped(_ text: String, limit: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > limit ? trimmed.prefix(limit - 1) + "…" : trimmed
    }
}

/// Decides whether the retained data of one item is from before a failure or a new source.
/// The resident reports "retrying" or "waiting" after a failure or a reload, which alone does not
/// say that the shown data is old, so this remembers the data that the failure left behind.
public struct WidgetMenuBarFreshness: Equatable, Sendable {
    /// The time of the data that was on the item at the last settled report.
    private var settled: Date?
    private var failed: Date?

    public init() {}

    /// `updated` is the time of the retained data. Returns whether that data is outdated.
    public mutating func observe(_ report: WidgetMenuBarState.Report, updated: Date?, hidesErrors: Bool = false) -> Bool {
        guard let updated else {
            self = Self()
            return false
        }
        switch report {
        case .current:
            settled = updated
            failed = nil
            return false
        case .problem(let problem):
            settled = updated
            failed = problem.respectsErrorsSwitch && hidesErrors ? nil : updated
            return failed != nil
        case .waiting:
            // A new subscription: data that was already there belongs to the previous one.
            return updated == settled
        case .refreshing, .unknown:
            return updated == failed
        }
    }
}
