import CoreGraphics

/// Type sizes shared by the views and the right pane (times the panel text scale).
enum ScheduleType {
    static let title: CGFloat = 17
    static let dayHeader: CGFloat = 13
    static let weekday: CGFloat = 10.5
    static let dayEventTitle: CGFloat = 12.5
    /// Week columns are about 75 points wide: the largest size that keeps two title lines readable.
    static let weekEventTitle: CGFloat = 11
    static let allDay: CGFloat = 11
    /// Times, hours and secondary lines.
    static let time: CGFloat = 10.5
}
