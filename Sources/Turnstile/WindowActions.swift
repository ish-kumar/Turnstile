import AppKit
import ApplicationServices
import TurnstileCore

/// Moves and resizes the frontmost app's focused window through the Accessibility API.
/// The ring panel never activates, so the frontmost app is still the one you were in.
enum WindowActions {
    /// Returns false when there was no window to move or it refused.
    static func perform(_ op: WindowOp) -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return false }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 1) // a hung app must not freeze the knob for the default 6 s
        guard let focused = attr(ax, kAXFocusedWindowAttribute), let current = axFrame(focused as! AXUIElement) else {
            log.error("no focused window to move in \(app.localizedName ?? "?", privacy: .public)")
            return false
        }
        let window = focused as! AXUIElement
        // A full-screen window accepts a new frame and then ignores it.
        if attr(window, "AXFullScreen") as? Bool == true { return false }

        // AX uses top-left-origin global coordinates; NSScreen is bottom-left from the primary display's bottom.
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return false }
        let primaryHeight = screens[0].frame.height
        func topLeft(_ r: NSRect) -> CGRect {
            CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
        }
        let center = CGPoint(x: current.midX, y: current.midY)
        let here = screens.firstIndex { topLeft($0.frame).contains(center) } ?? 0

        let target: CGRect
        switch op {
        case .nextDisplay, .previousDisplay:
            let there = (here + (op == .nextDisplay ? 1 : screens.count - 1)) % screens.count
            target = carry(current, from: topLeft(screens[here].visibleFrame), to: topLeft(screens[there].visibleFrame))
        default:
            target = frame(for: op, window: current, in: topLeft(screens[here].visibleFrame))
        }
        return set(window, target)
    }

    private static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private static func axFrame(_ w: AXUIElement) -> CGRect? {
        var pt = CGPoint.zero, sz = CGSize.zero
        guard let p = attr(w, kAXPositionAttribute), let s = attr(w, kAXSizeAttribute),
              AXValueGetValue(p as! AXValue, .cgPoint, &pt), AXValueGetValue(s as! AXValue, .cgSize, &sz)
        else { return nil }
        return CGRect(origin: pt, size: sz)
    }

    private static func set(_ w: AXUIElement, _ r: CGRect) -> Bool {
        var pt = r.origin, sz = r.size
        guard let p = AXValueCreate(.cgPoint, &pt), let s = AXValueCreate(.cgSize, &sz) else { return false }
        // Size, position, size again: a window moving to a smaller display gets clamped by the first size.
        var moved = false
        for (name, value) in [(kAXSizeAttribute, s), (kAXPositionAttribute, p), (kAXSizeAttribute, s)] {
            let err = AXUIElementSetAttributeValue(w, name as CFString, value)
            if err == .success { moved = true } else { log.error("window \(name, privacy: .public) not settable: \(err.rawValue)") }
        }
        return moved
    }
}
