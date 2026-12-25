/// What turning the knob can change once an "adjust" slice is chosen.
public enum AdjustOp: String, Codable, CaseIterable, Sendable {
    case scroll, zoom, undo, seek, tabs, brightness, backlight, custom

    /// Seconds without a turn before the knob goes back to the volume. People stop to read while scrolling.
    public var timeout: Double { self == .scroll ? 10 : 4 }

    /// Lines to scroll for one notch: 2 when turning slowly, up to 16 when spinning. `gap` is seconds since the last notch.
    public static func scrollLines(gap: Double) -> Int {
        gap > 0 ? Int(min(max((0.36 / gap).rounded(), 2), 16)) : 2
    }

    /// The keystroke for one notch, for those that work by pressing keys.
    public func keys(_ delta: Int) -> String? {
        let forward = delta > 0
        switch self {
        case .zoom: return forward ? "cmd+=" : "cmd+-"
        case .undo: return forward ? "cmd+shift+z" : "cmd+z"
        case .seek: return forward ? "right" : "left"
        case .tabs: return forward ? "ctrl+tab" : "ctrl+shift+tab"
        case .scroll, .brightness, .backlight, .custom: return nil
        }
    }
}

/// What one notch does in a custom adjustment; the slice holds one value for each direction.
public enum TurnAction: String, Codable, CaseIterable, Sendable { case keys, shortcut, shell }

/// Notches waiting for a slow action (a Shortcut takes a moment to run). One runs at a time, turning back cancels
/// what is still waiting, and a fast spin can't leave more than a few to catch up on.
public struct NotchQueue: Sendable {
    public static let limit = 5
    private var waiting = 0
    private var running = false
    public init() {}

    /// Returns the direction to start now, or nil if one is still running.
    public mutating func turned(_ delta: Int) -> Int? {
        waiting = min(max(waiting + delta, -Self.limit), Self.limit)
        return next()
    }

    /// The running action ended. Returns the next direction to start, if any.
    public mutating func finished() -> Int? {
        running = false
        return next()
    }

    /// Forget what is waiting; what is running still reports `finished`.
    public mutating func clear() { waiting = 0 }

    private mutating func next() -> Int? {
        guard !running, waiting != 0 else { return nil }
        let d = waiting.signum()
        waiting -= d
        running = true
        return d
    }
}
