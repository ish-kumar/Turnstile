import AppKit
import SwiftUI
import TurnstileCore

@Observable
final class RingModel {
    var rings: [Ring] = []
    var ring = 0
    var slices: [Slice] = []
    var visible = false
    var locked = false // latched open: the ring gets an accent outline
    var haptics = true // off for the Settings preview, where clicking a row would otherwise tick the trackpad
    private var front: String?
    var selected: Int? {
        didSet {
            guard haptics, selected != oldValue, selected != nil else { return }
            // Only felt while a finger rests on a Force Touch trackpad.
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    /// Always read the picked slice through this: it can't go out of range.
    var selectedSlice: Slice? {
        guard let selected, slices.indices.contains(selected) else { return nil }
        return slices[selected]
    }

    private var order: [Int] = [] // ring indices reachable in the current app, in Tab order
    private var pos = 0

    /// Hub text: the picked slice, else the ring's name.
    var title: String { selectedSlice?.title ?? (rings.indices.contains(ring) ? rings[ring].name : "") }

    /// Smaller hub line: what to do next.
    var hint: String {
        if slices.isEmpty { return rings.indices.contains(ring) && rings[ring].clipboard == true ? "nothing copied yet" : "empty" }
        if selected != nil { return locked ? "click to choose" : "" }
        return order.count > 1 ? "\(pos + 1) of \(order.count) · Tab" : ""
    }

    func load(_ config: Config) {
        rings = config.rings
        rings.compactMap(\.slices).joined().forEach { _ = $0.icon } // warm the icon cache, not per open
        Clipboard.setEnabled(rings.contains { $0.clipboard == true })
        start(frontmost: nil)
    }

    /// Opens on the first ring for the frontmost app: its own rings, then the general ones.
    func start(frontmost id: String?) {
        front = id
        order = visibleRings(for: id, ringApps: rings.map { $0.apps ?? [] })
        show(0)
    }

    /// Tab / Shift-Tab.
    func cycle(_ delta: Int) {
        guard order.count > 1 else { return }
        show((pos + delta + order.count) % order.count)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    private func show(_ p: Int) {
        guard order.indices.contains(p) else { selected = nil; slices = []; return }
        pos = p
        ring = order[p]
        selected = nil
        let r = rings[ring]
        slices = r.recent == true ? Recents.slices(excluding: front)
            : r.clipboard == true ? Clipboard.slices()
            : r.slices ?? []
    }
}

/// Borderless, non-activating panel, built once and only shown/hidden.
final class MenuPanel {
    let model = RingModel()
    private let size: CGFloat = 340
    private let deadZone = 30.0
    private let panel: NSPanel
    private var center: NSPoint = .zero
    private var monitors: [Any] = []
    private var mouseLeftCenter = false
    var onCancel: () -> Void = {}

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: size, height: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: RadialView(model: model))
    }

    var isOpen: Bool { panel.isVisible }

    func open() {
        guard !isOpen else { return }
        model.start(frontmost: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        let mouse = NSEvent.mouseLocation
        guard !model.rings.isEmpty,
              let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.screens.first
        else { return onCancel() } // nothing to show: tell the knob, or it keeps swallowing the volume
        let vf = screen.visibleFrame
        let half = size / 2
        center = NSPoint(x: min(max(mouse.x, vf.minX + half), vf.maxX - half),
                         y: min(max(mouse.y, vf.minY + half), vf.maxY - half))
        panel.setFrameOrigin(NSPoint(x: center.x - half, y: center.y - half))
        mouseLeftCenter = false
        model.locked = false
        panel.orderFrontRegardless()
        withAnimation(.easeOut(duration: 0.12)) { model.visible = true }

        // Global monitors miss events in our own windows (Settings), so listen locally too.
        let mouseEvents: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .rightMouseDown]
        let onMouse: (NSEvent) -> Void = { [weak self] e in
            if e.type == .leftMouseDown || e.type == .rightMouseDown { self?.cancel() } else { self?.mouseMoved() }
        }
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: mouseEvents, handler: onMouse),
            NSEvent.addLocalMonitorForEvents(matching: mouseEvents) { onMouse($0); return $0 },
        ].compactMap { $0 }
    }

    func lock() {
        guard isOpen else { return }
        model.locked = true
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    func move(_ delta: Int) {
        guard isOpen else { return }
        model.selected = step(model.selected, by: delta, count: model.slices.count)
    }

    /// Closes and returns the slice to run, if any.
    func close() -> Slice? {
        let pick = model.selectedSlice
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        panel.orderOut(nil)
        model.locked = false
        model.visible = false // already hidden, so the next open animates from the start state
        return pick
    }

    func cancel() {
        guard isOpen else { return }
        _ = close()
        onCancel()
    }

    private func mouseMoved() {
        let m = NSEvent.mouseLocation
        let idx = sliceIndex(dx: m.x - center.x, dy: m.y - center.y, count: model.slices.count, deadZone: deadZone)
        if let idx { mouseLeftCenter = true; model.selected = idx }
        else if mouseLeftCenter { model.selected = nil } // back to centre = cancel; ignore jitter before leaving it
    }
}

struct RadialView: View {
    let model: RingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// White disappears on a yellow accent colour, so light accents get black icons.
    private var onAccent: Color {
        guard let c = NSColor.controlAccentColor.usingColorSpace(.sRGB) else { return .white }
        return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent > 0.7 ? .black : .white
    }

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) / 2 - 8
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let n = model.slices.count
            ZStack {
                Circle().fill(.ultraThinMaterial).frame(width: r * 2, height: r * 2)
                ring(r: r, c: c, n: n)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .drawingGroup() // flatten to one Metal layer; materials don't survive this, so it stays outside
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(reduceMotion ? nil : .spring(duration: 0.14, bounce: 0.25), value: model.selected)
            .animation(.easeOut(duration: 0.15), value: model.locked)
        }
        .scaleEffect(model.visible || reduceMotion ? 1 : 0.85)
        .opacity(model.visible ? 1 : 0)
    }

    @ViewBuilder
    private func ring(r: CGFloat, c: CGPoint, n: Int) -> some View {
            ZStack {
                Circle().strokeBorder(model.locked ? Color.accentColor : .white.opacity(0.15), lineWidth: model.locked ? 3 : 1)
                    .frame(width: r * 2, height: r * 2)

                if let s = model.selected {
                    Wedge(index: s, count: n, inner: r * 0.36, outer: r)
                        .fill(Color.accentColor.opacity(0.9))
                        .shadow(color: .accentColor.opacity(0.6), radius: 10)
                }

                ForEach(0..<n, id: \.self) { i in
                    let a = Double(i) / Double(n) * 2 * .pi
                    let on = model.selected == i
                    let slice = model.slices[i]
                    Group {
                        if slice.showsText {
                            Text(slice.title).font(.system(size: 10.5, weight: .medium))
                                .multilineTextAlignment(.center).lineLimit(3)
                                .frame(width: 68, height: 44)
                        } else {
                            Image(nsImage: slice.icon).resizable().interpolation(.high).scaledToFit()
                                .frame(width: 44, height: 44)
                        }
                    }
                        .foregroundStyle(on ? onAccent : .primary)
                        .scaleEffect(on ? 1.18 : 1)
                        .opacity(model.selected == nil || on ? 1 : 0.7)
                        .position(x: c.x + sin(a) * r * 0.68, y: c.y - cos(a) * r * 0.68)
                }

                Circle().fill(.black.opacity(0.5)).frame(width: r * 0.66, height: r * 0.66)
                VStack(spacing: 2) {
                    Text(model.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                    if !model.hint.isEmpty {
                        Text(model.hint).font(.system(size: 10)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                    }
                }
                .frame(width: r * 0.6)
            }
    }
}

/// Annular wedge for slice `index`, centred on its icon (slice 0 at 12 o'clock).
struct Wedge: Shape {
    var index: Int, count: Int, inner: CGFloat, outer: CGFloat

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let width = 360.0 / Double(count)
        let mid = Double(index) * width - 90 // SwiftUI angles start at 3 o'clock
        let gap = count > 1 ? 1.0 : 0
        let a0 = Angle(degrees: mid - width / 2 + gap), a1 = Angle(degrees: mid + width / 2 - gap)
        var p = Path()
        p.addArc(center: c, radius: outer, startAngle: a0, endAngle: a1, clockwise: false)
        p.addArc(center: c, radius: inner, startAngle: a1, endAngle: a0, clockwise: true)
        p.closeSubpath()
        return p
    }
}

/// Renders the ring to a PNG at 2x without showing it: `Turnstile --snapshot-ring out.png [tabs]`, where `tabs` is how
/// many times to press Tab first. Never point it at the clipboard ring: that would render your real clipboard.
/// Materials don't render this way, so the ring sits on a grey background.
@MainActor
func snapshotRing(_ model: RingModel, tabs: Int, to path: String) {
    model.start(frontmost: nil)
    for _ in 0..<tabs { model.cycle(1) }
    model.visible = true
    model.selected = 1
    let renderer = ImageRenderer(content: RadialView(model: model).frame(width: 340, height: 340).background(Color.gray))
    renderer.scale = 2
    if let image = renderer.cgImage, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: path))
    }
    NSApp.terminate(nil)
}
