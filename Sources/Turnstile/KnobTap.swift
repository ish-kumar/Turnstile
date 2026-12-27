import AppKit
import TurnstileCore

private let NX_SYSDEFINED: UInt32 = 14
private let NX_KEYTYPE_SOUND_UP = 0, NX_KEYTYPE_SOUND_DOWN = 1, NX_KEYTYPE_MUTE = 7
private let kVK_F18: Int64 = 0x4F, kVK_Tab: Int64 = 0x30, kVK_Escape: Int64 = 0x35
private let kVK_Return: Int64 = 0x24, kVK_KeypadEnter: Int64 = 0x4C
private let kVK_Left: Int64 = 0x7B, kVK_Right: Int64 = 0x7C, kVK_Down: Int64 = 0x7D, kVK_Up: Int64 = 0x7E
/// Marks events we post ourselves so the tap lets them through ("turn").
let ownEventMarker: Int64 = 0x7475_726E

/// Active CGEventTap on media-key events. Runs on the main run loop.
final class KnobTap {
    var onOpen: () -> Void = {}
    var onMove: (Int) -> Void = { _ in }
    var onCommit: () -> Void = {}
    var onRing: (Int) -> Void = { _ in } // Tab / Shift-Tab while the menu is open
    var onLock: () -> Void = {}          // menu latched open (held long enough, or turned while held)
    var onEscape: () -> Void = {}
    var onAdjust: (Int) -> Void = { _ in }
    var onAdjustEnd: () -> Void = {}
    var onAccessLost: () -> Void = {}    // Accessibility was switched off while running

    var lockDelay: TimeInterval {
        get { machine.lockDelay }
        set { machine.lockDelay = newValue }
    }

    var openOnClick: Bool {
        get { machine.openOnClick }
        set { machine.openOnClick = newValue }
    }

    private var machine = KnobMachine()
    private var claimedKeys: Set<Int64> = [] // pressed while the menu was up: their repeats and release are ours too
    private var lastEvent: UInt64 = 0
    private var tap: CFMachPort?
    private var timer: DispatchWorkItem?
    private let probe: Bool

    init(probe: Bool = false) { self.probe = probe }

    /// Fails (returns false) until Accessibility is granted.
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << NX_SYSDEFINED)
            | CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.keyUp.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: probe ? .listenOnly : .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                let me = Unmanaged<KnobTap>.fromOpaque(refcon!).takeUnretainedValue()
                return me.handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    /// Hands the knob to an "adjust" slice until a click, Esc or a pause.
    func beginAdjusting(timeout: TimeInterval) {
        for action in machine.beginAdjusting(timeout: timeout) { perform(action) }
    }

    private func endAdjusting() {
        cancel()
        onAdjustEnd()
    }

    /// Esc / click outside.
    func cancel() {
        timer?.cancel()
        machine.cancel()
    }

    func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            guard let tap else { return Unmanaged.passUnretained(event) }
            if AXIsProcessTrusted() {
                CGEvent.tapEnable(tap: tap, enable: true)
            } else {
                // Re-enabling a tap we no longer have permission for can stall all keyboard input.
                CFMachPortInvalidate(tap)
                self.tap = nil
                onEscape()
                endAdjusting()
                onAccessLost()
            }
            return Unmanaged.passUnretained(event)
        }
        guard event.getIntegerValueField(.eventSourceUserData) != ownEventMarker else { return Unmanaged.passUnretained(event) }
        if !probe, claimsKey(type, event) { return nil }
        guard let knob = decode(type, event) else { return Unmanaged.passUnretained(event) }

        if probe {
            print("knob \(knob.key) \(knob.isDown ? "down" : "up")\(knob.isRepeat ? " repeat" : "")")
            return Unmanaged.passUnretained(event)
        }

        let (swallow, actions) = machine.handle(knob)
        // ms since the previous knob event. Synthetic events can carry an older (or zero) timestamp: never underflow.
        let gap = lastEvent == 0 || event.timestamp < lastEvent ? 0 : (event.timestamp - lastEvent) / 1_000_000
        lastEvent = event.timestamp
        log.info("+\(gap)ms \(String(describing: knob), privacy: .public) -> \(String(describing: self.machine.state), privacy: .public) \(String(describing: actions), privacy: .public)")
        for action in actions { perform(action) }
        return swallow ? nil : Unmanaged.passUnretained(event)
    }

    /// While the ring is up, these keys drive it instead of reaching the app underneath. True = swallow.
    private func claimsKey(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard type == .keyDown || type == .keyUp else { return false }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp { return claimedKeys.remove(key) != nil }
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        if !isRepeat { claimedKeys.remove(key) } // a new press: the release we were waiting for got lost
        if machine.state == .adjusting, key == kVK_Escape, !isRepeat {
            endAdjusting()
            claimedKeys.insert(key)
            return true
        }
        guard machine.isMenuOpen else { return isRepeat && claimedKeys.contains(key) }
        guard event.flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate]) else { return false }

        switch key {
        case kVK_Tab: if !isRepeat { onRing(event.flags.contains(.maskShift) ? -1 : 1) }
        case kVK_Right, kVK_Down: onMove(1)
        case kVK_Left, kVK_Up: onMove(-1)
        case kVK_Escape: onEscape()
        case kVK_Return, kVK_KeypadEnter:
            cancel() // the knob's own release is now an orphan
            onCommit()
        default: return false
        }
        claimedKeys.insert(key)
        return true
    }

    private func decode(_ type: CGEventType, _ event: CGEvent) -> KnobEvent? {
        if type == .keyDown || type == .keyUp {
            guard event.getIntegerValueField(.keyboardEventKeycode) == kVK_F18 else { return nil }
            let rep = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            return KnobEvent(.press, down: type == .keyDown, repeat: rep)
        }
        guard type.rawValue == NX_SYSDEFINED,
              let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return nil }
        let code = (ns.data1 & 0xFFFF_0000) >> 16
        let flags = ns.data1 & 0xFFFF
        let down = (flags & 0xFF00) >> 8 == 0x0A
        let rep = flags & 0x1 == 1
        switch code {
        case NX_KEYTYPE_SOUND_UP: return KnobEvent(.volumeUp, down: down, repeat: rep)
        case NX_KEYTYPE_SOUND_DOWN: return KnobEvent(.volumeDown, down: down, repeat: rep)
        case NX_KEYTYPE_MUTE: return KnobEvent(.press, down: down, repeat: rep)
        default: return nil
        }
    }

    private func perform(_ action: KnobMachine.Action) {
        switch action {
        case .armTimer(let delay):
            timer?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                let actions = self.machine.timerFired()
                log.info("timer -> \(String(describing: self.machine.state), privacy: .public) \(String(describing: actions), privacy: .public)")
                for action in actions { self.perform(action) }
            }
            timer = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        case .cancelTimer: timer?.cancel()
        case .repostClick: postMediaKey(NX_KEYTYPE_MUTE) // a quick F18 click is given back as Mute too
        case .openMenu: onOpen()
        case .move(let d): onMove(d)
        case .commit: onCommit()
        case .lock: onLock()
        case .adjust(let d): onAdjust(d)
        case .endAdjust: onAdjustEnd()
        }
    }
}

/// Presses one of the keyboard's special keys (NX_KEYTYPE_*), as the system's own keys would.
func postMediaKey(_ key: Int) {
    for state in [0x0A, 0x0B] { // down, up
        guard let e = NSEvent.otherEvent(
            with: .systemDefined, location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
            timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
            data1: (key << 16) | (state << 8), data2: -1
        )?.cgEvent else { continue }
        e.setIntegerValueField(.eventSourceUserData, value: ownEventMarker)
        e.post(tap: .cghidEventTap)
    }
}
