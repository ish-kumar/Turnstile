import AppKit
import TurnstileCore

private let NX_KEYTYPE_BRIGHTNESS_UP = 2, NX_KEYTYPE_BRIGHTNESS_DOWN = 3

extension AdjustOp {
    var label: String {
        switch self {
        case .scroll: "Scroll"
        case .zoom: "Zoom"
        case .undo: "Undo and redo"
        case .seek: "Skip back and forward"
        case .tabs: "Switch tabs"
        case .brightness: "Screen brightness"
        }
    }

    /// One notch of the knob. Acts on the app in front; scrolling acts on whatever is under the pointer.
    func step(_ delta: Int) {
        if let keys = keys(delta) {
            Keys.press(keys)
        } else if self == .brightness {
            postMediaKey(delta > 0 ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN)
        } else if let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: Int32(-3 * delta), wheel2: 0, wheel3: 0) {
            e.flags = [] // with a modifier, apps zoom or scroll sideways instead
            e.setIntegerValueField(.eventSourceUserData, value: ownEventMarker)
            e.post(tap: .cghidEventTap)
        }
    }
}
