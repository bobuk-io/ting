// Ting's diagnostic log at the notice level, which macOS keeps on disk, so the records survive a
// restart: hotkey presses and where they stop, launcher windows, system events and Widga failures. Read them with
// `/usr/bin/log show --predicate 'subsystem == "io.bobuk.ting"'`. Never log clipboard contents or
// typed text.
import AppKit
import BobukCore
import OSLog

enum TingLog {
    static let hotkeys = BobukLog.logger("hotkeys")
    static let windows = BobukLog.logger("windows")
    static let system = BobukLog.logger("system")
    static let widga = BobukLog.logger("widga")

    /// "Built-in Retina Display 1440×900 at (0, 0)", or "no screen".
    @MainActor static func describe(_ screen: NSScreen?) -> String {
        guard let screen else { return "no screen" }
        let frame = screen.frame
        return "\(screen.localizedName) \(Int(frame.width))×\(Int(frame.height)) at (\(Int(frame.minX)), \(Int(frame.minY)))"
    }

    /// The screens now connected, for a system event record.
    @MainActor static func screens() -> String {
        NSScreen.screens.map { describe($0) }.joined(separator: "; ")
    }
}
