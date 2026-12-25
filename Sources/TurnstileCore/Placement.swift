import CoreGraphics

/// Window operations. The first ten place a window inside the display it is on; the last two move it to another display.
public enum WindowOp: String, Codable, CaseIterable, Sendable {
    case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight
    case maximize, center, nextDisplay, previousDisplay
}

/// Target frame for `op` inside `area` (the display's usable area). Both rects use top-left-origin
/// coordinates, y growing down, as the Accessibility API does. Display ops return `window` unchanged.
public func frame(for op: WindowOp, window: CGRect, in area: CGRect) -> CGRect {
    let f: (x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) // fractions of `area`
    switch op {
    case .left: f = (0, 0, 0.5, 1)
    case .right: f = (0.5, 0, 0.5, 1)
    case .top: f = (0, 0, 1, 0.5)
    case .bottom: f = (0, 0.5, 1, 0.5)
    case .topLeft: f = (0, 0, 0.5, 0.5)
    case .topRight: f = (0.5, 0, 0.5, 0.5)
    case .bottomLeft: f = (0, 0.5, 0.5, 0.5)
    case .bottomRight: f = (0.5, 0.5, 0.5, 0.5)
    case .maximize: f = (0, 0, 1, 1)
    case .center:
        let w = min(window.width, area.width), h = min(window.height, area.height)
        return CGRect(x: area.midX - w / 2, y: area.midY - h / 2, width: w, height: h)
    case .nextDisplay, .previousDisplay: return window
    }
    return CGRect(x: area.minX + f.x * area.width, y: area.minY + f.y * area.height,
                  width: f.w * area.width, height: f.h * area.height)
}

/// `window` moved from display area `src` to `dst`: same size (shrunk if it doesn't fit), same relative position.
public func carry(_ window: CGRect, from src: CGRect, to dst: CGRect) -> CGRect {
    let w = min(window.width, dst.width), h = min(window.height, dst.height)
    let x = dst.minX + (window.minX - src.minX) / src.width * dst.width
    let y = dst.minY + (window.minY - src.minY) / src.height * dst.height
    return CGRect(x: min(max(x, dst.minX), dst.maxX - w), y: min(max(y, dst.minY), dst.maxY - h), width: w, height: h)
}

/// Bottom-left corner for a small panel beside the pointer, clear of what is being looked at: right of and below it,
/// flipped to the other side where the screen ends. Screen coordinates, y growing up.
public func besidePointer(_ p: CGPoint, size: CGFloat, in area: CGRect, gap: CGFloat = 28) -> CGPoint {
    let right = p.x + gap, below = p.y - gap - size
    let x = right + size <= area.maxX ? right : p.x - gap - size
    let y = below >= area.minY ? below : p.y + gap
    return CGPoint(x: min(max(x, area.minX), area.maxX - size), y: min(max(y, area.minY), area.maxY - size))
}
