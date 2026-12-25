import AppKit
import SwiftUI
import TurnstileCore

private let NX_KEYTYPE_BRIGHTNESS_UP = 2, NX_KEYTYPE_BRIGHTNESS_DOWN = 3
private let NX_KEYTYPE_ILLUMINATION_UP = 21, NX_KEYTYPE_ILLUMINATION_DOWN = 22

extension AdjustOp {
    var label: String {
        switch self {
        case .scroll: "Scroll"
        case .zoom: "Zoom"
        case .undo: "Undo and redo"
        case .seek: "Skip back and forward"
        case .tabs: "Switch tabs"
        case .brightness: "Screen brightness"
        case .backlight: "Keyboard backlight"
        case .custom: "Custom"
        }
    }

    /// What turning left and right does, as symbols.
    var directions: (left: String, right: String) {
        switch self {
        case .scroll: ("arrow.up", "arrow.down")
        case .zoom: ("minus", "plus")
        case .undo: ("arrow.uturn.backward", "arrow.uturn.forward")
        case .seek: ("backward.fill", "forward.fill")
        case .tabs: ("chevron.left", "chevron.right")
        case .brightness: ("sun.min", "sun.max")
        case .backlight: ("light.min", "light.max")
        case .custom: ("chevron.left", "chevron.right")
        }
    }

    /// One notch of a built-in adjustment, `gap` seconds after the last. Acts on the app in front; scrolling acts on whatever
    /// is under the pointer.
    func step(_ delta: Int, gap: Double) {
        if let keys = keys(delta) {
            Keys.press(keys)
        } else if self == .brightness {
            postMediaKey(delta > 0 ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN)
        } else if self == .backlight {
            postMediaKey(delta > 0 ? NX_KEYTYPE_ILLUMINATION_UP : NX_KEYTYPE_ILLUMINATION_DOWN)
        } else if let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: Int32(-delta * Self.scrollLines(gap: gap)), wheel2: 0, wheel3: 0) {
            e.flags = [] // with a modifier, apps zoom or scroll sideways instead
            e.setIntegerValueField(.eventSourceUserData, value: ownEventMarker)
            e.post(tap: .cghidEventTap)
        }
    }
}

/// The small dial shown beside the pointer while the knob is adjusting something.
final class AdjustDial {
    static let size: CGFloat = 148
    private let model = DialModel()
    private let panel: NSPanel

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.size, height: Self.size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true // scrolling and clicks reach what is underneath
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let host = NSHostingView(rootView: DialView(model: model))
        host.sizingOptions = [] // or the panel shrinks to nothing while the dial is hidden
        panel.contentView = host
    }

    private var slice = Slice(title: "")
    private var queue = NotchQueue()

    func show(_ op: AdjustOp, for slice: Slice) {
        self.slice = slice
        let title = slice.title
        model.op = op
        model.title = title
        // Recorded keys say more than arrows: "[" and "]", or "⌘←".
        let keys = [slice.turnLeft, slice.turnRight].map { $0.flatMap(Keystroke.init)?.symbols }
        model.keyLabels = op == .custom && slice.turnKind == .keys ? keys : [nil, nil]
        model.notches = 0
        model.direction = 0
        model.lastTurn = .now
        let pointer = NSEvent.mouseLocation
        if let area = (NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.screens.first)?.visibleFrame {
            panel.setFrameOrigin(besidePointer(pointer, size: Self.size, in: area))
        }
        panel.orderFrontRegardless()
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: "\(title): turn to adjust, click when done", .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    /// Does one notch and shows it.
    func turn(_ delta: Int) {
        guard let op = model.op else { return }
        if op == .custom {
            run(queue.turned(delta))
        } else {
            op.step(delta, gap: Date.now.timeIntervalSince(model.lastTurn))
        }
        model.lastTurn = .now
        model.notches += delta
        model.direction = delta
    }

    private func run(_ direction: Int?) {
        guard let direction else { return }
        slice.turn(direction) { [weak self] in
            guard let self else { return }
            self.run(self.queue.finished())
        }
    }

    func hide() {
        panel.orderOut(nil)
        queue.clear()
        model.op = nil // stops the countdown drawing
    }
}

@Observable
private final class DialModel {
    var op: AdjustOp?
    var title = ""
    var keyLabels: [String?] = [nil, nil]
    var notches = 0
    var direction = 0
    var lastTurn = Date.now
}

private struct DialView: View {
    let model: DialModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let op = model.op {
                Circle().fill(.regularMaterial)
                ticks
                    .rotationEffect(.degrees(Double(model.notches) * 15))
                    .animation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0.3), value: model.notches)
                countdown(op.timeout)
                VStack(spacing: 5) {
                    HStack(spacing: 14) {
                        side(op.directions.left, model.keyLabels[0], -1)
                        side(op.directions.right, model.keyLabels[1], 1)
                    }
                    Text(model.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    Text("click when done").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                .frame(width: 92)
            }
        }
        .padding(6)
        .frame(width: AdjustDial.size, height: AdjustDial.size)
    }

    /// The direction just turned lights up.
    private func side(_ symbol: String, _ label: String?, _ direction: Int) -> some View {
        Group {
            if let label { Text(label).lineLimit(1).minimumScaleFactor(0.5) } else { Image(systemName: symbol) }
        }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(model.direction == direction ? Color.accentColor : Color.secondary)
            .frame(width: 38, height: 22)
    }

    private var ticks: some View {
        ZStack {
            ForEach(0..<24, id: \.self) { i in
                Capsule().fill(.primary.opacity(i == 0 ? 0.9 : 0.28)).frame(width: i == 0 ? 3 : 1.5, height: i == 0 ? 9 : 6)
                    .offset(y: -57)
                    .rotationEffect(.degrees(Double(i) * 15))
            }
        }
    }

    /// The outline drains until the knob goes back to the volume, and refills with every turn.
    private func countdown(_ timeout: Double) -> some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 30)) { t in
            let left = max(0, 1 - t.date.timeIntervalSince(model.lastTurn) / timeout)
            Circle().inset(by: 1.5).trim(from: 0, to: left)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}
