/// What turning the knob can change once an "adjust" slice is chosen.
public enum AdjustOp: String, Codable, CaseIterable, Sendable {
    case scroll, zoom, undo, seek, tabs, brightness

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
        case .scroll, .brightness: return nil
        }
    }
}
