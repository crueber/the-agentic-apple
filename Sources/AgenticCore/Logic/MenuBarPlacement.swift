import CoreGraphics
import Foundation

/// Keeping the status item at the left end of the menu bar (`keepLeftmost`).
///
/// macOS has no API to pin a status item. What it does (verified on macOS 26):
/// a newly created item without a saved position lands left of every other
/// item, and items created later land further left. A saved
/// `NSStatusItem Preferred Position <autosaveName>` does not move an item to
/// the left end, so with the setting on the app removes that key and, whenever
/// another item appears left of its own, recreates its item.
///
/// Public API:
/// - `MenuBarPlacement.preferredPositionKey(autosaveName:)` — the defaults key
///   macOS saves a ⌘-dragged position under.
/// - `MenuBarPlacement.othersLeft(of:in:screen:)` — whether another menu bar
///   item sits left of ours on the same menu bar (all in CG global coordinates:
///   top-left origin, y down, as `CGWindowListCopyWindowInfo` reports them).
/// - `MenuBarPlacement.Throttle` — at most one recreation per `minInterval`
///   and `maxPerWindow` per `window`, so two apps that both want the left end
///   can't trade places forever.
public enum MenuBarPlacement {
    public static func preferredPositionKey(autosaveName: String) -> String {
        "NSStatusItem Preferred Position \(autosaveName)"
    }

    /// `ours` is our item's window, `windows` every on-screen status-level
    /// window (ours included), `screen` the display our item is on.
    public static func othersLeft(of ours: CGRect, in windows: [CGRect], screen: CGRect) -> Bool {
        guard ours.width > 0, ours.height > 0 else { return false }
        return windows.contains { w in
            // Same menu bar: the same row on the same display.
            guard abs(w.minY - ours.minY) <= 2, abs(w.height - ours.height) <= 4,
                  w.minX >= screen.minX - 0.5, w.maxX <= screen.maxX + 0.5 else { return false }
            // Our own window.
            if abs(w.minX - ours.minX) < 1 && abs(w.width - ours.width) < 1 { return false }
            return w.maxX <= ours.minX + 1 && w.width > 0
        }
    }

    /// AppKit screen coordinates (bottom-left origin) → CG global coordinates,
    /// given the height of the primary display (`NSScreen.screens[0]`).
    public static func cgRect(fromAppKit rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public struct Throttle: Sendable {
        public var minInterval: TimeInterval
        public var window: TimeInterval
        public var maxPerWindow: Int
        public private(set) var history: [Date] = []

        public init(minInterval: TimeInterval = 15, window: TimeInterval = 600, maxPerWindow: Int = 4) {
            self.minInterval = minInterval
            self.window = window
            self.maxPerWindow = maxPerWindow
        }

        public func allows(_ now: Date) -> Bool {
            if let last = history.last, now.timeIntervalSince(last) < minInterval { return false }
            return history.filter { now.timeIntervalSince($0) < window }.count < maxPerWindow
        }

        public mutating func record(_ now: Date) {
            history = history.filter { now.timeIntervalSince($0) < window } + [now]
        }
    }
}
