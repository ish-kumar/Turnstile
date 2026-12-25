/// What turning the knob can change once an "adjust" slice is chosen.
public enum AdjustOp: String, Codable, CaseIterable, Sendable {
    case scroll, zoom, undo, seek, tabs, brightness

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
