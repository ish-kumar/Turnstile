import Foundation

/// One decoded knob event. `.press` is the knob click (Mute, or F18 if remapped in VIA).
public enum KnobKey: Equatable, Sendable { case volumeUp, volumeDown, press }

public struct KnobEvent: Equatable, Sendable {
    public var key: KnobKey
    public var isDown: Bool
    public var isRepeat: Bool
    public init(_ key: KnobKey, down: Bool, repeat isRepeat: Bool = false) {
        self.key = key; self.isDown = down; self.isRepeat = isRepeat
    }
}

/// Click / hold / turn state machine. Pure: the tap feeds it events and performs the returned actions.
///
/// QMK sends Mute and Volume in one consumer-key slot, so turning while the knob is held makes the host
/// see a Mute release right before each turn, and the real release never arrives. So a release is only
/// trusted after `settleDelay` with no turn; a turn inside that window latches the menu open, and the
/// next knob click commits. (With the click remapped to F18 the release is real and hold-turn-release works.)
public struct KnobMachine: Sendable {
    public enum State: Equatable, Sendable {
        case idle
        case pending                 // held, waiting for the long-press timer
        case open                    // menu open, knob still held
        case released(wasOpen: Bool) // release seen; waiting to learn if it was really a turn
        case latched                 // menu open after a turn-while-held; next click commits
        case adjusting               // menu closed; turns change something until a click or a pause
    }

    public enum Action: Equatable, Sendable {
        case armTimer(TimeInterval) // replaces any running timer; call timerFired() when it fires
        case cancelTimer
        case repostClick            // quick click: give the system its mute back
        case openMenu
        case move(Int)              // selection step, +1 / -1
        case commit                 // run the selected slice and close
        case adjust(Int)            // one notch, +1 / -1
        case endAdjust
        case lock                   // menu is now latched open: releasing no longer picks, the next click does
    }

    public static let holdDelay: TimeInterval = 0.25
    /// Hold this long (from the press) and the menu locks open, so letting go no longer picks a slice.
    public static let defaultLockDelay: TimeInterval = 0.7
    public static let settleDelay: TimeInterval = 0.06

    public private(set) var state: State = .idle
    /// Adjusting ends by itself after this long without a turn, so a forgotten knob goes back to being the volume.
    private var adjustTimeout: TimeInterval = 4
    public var lockDelay = KnobMachine.defaultLockDelay
    /// A quick click opens the menu instead of muting: for knobs that can't report being held.
    public var openOnClick = false
    public init() {}

    private var lockTimer: Action { .armTimer(max(lockDelay - Self.holdDelay, 0.05)) } // armed once the menu opens

    /// True while the ring is up, so the tap knows to claim Tab.
    public var isMenuOpen: Bool {
        switch state {
        case .open, .latched, .released(wasOpen: true): true
        default: false
        }
    }

    /// Returns whether to swallow the event, and what to do.
    public mutating func handle(_ e: KnobEvent) -> (swallow: Bool, actions: [Action]) {
        let d = e.key == .volumeUp ? 1 : -1
        switch (state, e.key) {
        case (.idle, .press):
            guard e.isDown, !e.isRepeat else { return (true, []) } // orphan up/repeat after commit or cancel
            state = .pending
            return (true, [.armTimer(Self.holdDelay)])
        case (.idle, _):
            return (false, [])

        case (.pending, .press), (.open, .press):
            guard !e.isDown else { return (true, []) } // auto-repeat while held
            state = .released(wasOpen: state == .open)
            return (true, [.armTimer(Self.settleDelay)])
        case (.pending, _):
            guard e.isDown else { return (true, []) }
            state = .open // turned while held, before the timer: open right away
            // shortcut: the machine has no clock, so the lock timer restarts here and fires up to holdDelay late.
            return (true, [.openMenu, lockTimer, .move(d)])
        case (.open, _), (.latched, .volumeUp), (.latched, .volumeDown):
            guard e.isDown else { return (true, []) }
            return (true, [.move(d)])

        case (.released(let wasOpen), .volumeUp), (.released(let wasOpen), .volumeDown):
            guard e.isDown else { return (true, []) }
            state = .latched // that "release" was the turn displacing Mute
            return (true, [.cancelTimer] + (wasOpen ? [] : [.openMenu]) + [.lock, .move(d)])
        case (.adjusting, .press):
            guard e.isDown, !e.isRepeat else { return (true, []) } // still the click that chose the slice
            state = .idle
            return (true, [.cancelTimer, .endAdjust])
        case (.adjusting, _):
            guard e.isDown else { return (true, []) }
            return (true, [.adjust(d), .armTimer(adjustTimeout)])

        case (.released(wasOpen: false), .press) where e.isDown && !e.isRepeat && !openOnClick:
            state = .pending // second click of a fast double: give back the first mute, then time this one
            return (true, [.repostClick, .armTimer(Self.holdDelay)])
        case (.released, .press):
            return (true, [])

        case (.latched, .press):
            guard e.isDown, !e.isRepeat else { return (true, []) }
            state = .idle
            return (true, [.commit])
        }
    }

    /// The armed timer fired.
    public mutating func timerFired() -> [Action] {
        switch state {
        case .pending:
            state = .open
            return [.openMenu, lockTimer]
        case .open:
            state = .latched // held long enough: stays open after release, next click picks
            return [.lock]
        case .adjusting:
            state = .idle
            return [.endAdjust]
        case .released(wasOpen: false) where openOnClick:
            state = .latched
            return [.openMenu, .lock]
        case .released(let wasOpen):
            state = .idle
            return [wasOpen ? .commit : .repostClick]
        default:
            return []
        }
    }

    /// The chosen slice wants the knob: turns go to it from now on.
    public mutating func beginAdjusting(timeout: TimeInterval) -> [Action] {
        state = .adjusting
        adjustTimeout = timeout
        return [.armTimer(timeout)]
    }

    /// Esc / click outside. A later knob release is swallowed as an orphan.
    public mutating func cancel() { state = .idle }
}

/// Knob step with wraparound. From no selection, +1 lands on slice 0 and -1 on the last slice.
/// Nil on an empty ring: there is nothing to select.
public func step(_ selected: Int?, by delta: Int, count: Int) -> Int? {
    guard count > 0 else { return nil }
    let base = selected ?? (delta > 0 ? -1 : 0)
    return ((base + delta) % count + count) % count
}

/// Rings reachable while `bundleID` is frontmost, in the order Tab cycles them: rings that list the app come
/// first, then rings with no app list. Rings listing only other apps are hidden. If nothing qualifies,
/// every ring is shown so the menu is never empty.
public func visibleRings(for bundleID: String?, ringApps: [[String]]) -> [Int] {
    let mine = bundleID.map { id in ringApps.indices.filter { ringApps[$0].contains(id) } } ?? []
    let order = mine + ringApps.indices.filter { ringApps[$0].isEmpty }
    return order.isEmpty ? Array(ringApps.indices) : order
}

/// The address a "website" slice opens. People type "example.com" or "localhost:3000", which need a scheme added
/// (local servers rarely have https); real schemes such as "mailto:" and "tel:5551234" are left alone.
public func webURL(_ text: String) -> URL? {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return nil }
    let matches = { (pattern: String) in t.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
    if matches(#"^[a-z][a-z0-9+.-]*:(?!\d{1,5}([/?#]|$))"#) { return URL(string: t) } // digits there are a port
    return URL(string: (matches(#"^(localhost|127\.0\.0\.1)([:/?#]|$)"#) ? "http://" : "https://") + t)
}

/// Slice under a pointer offset (dx right, dy up, Cocoa coordinates). Slice 0 is at 12 o'clock, then clockwise.
/// Returns nil inside the dead zone.
public func sliceIndex(dx: Double, dy: Double, count: Int, deadZone: Double) -> Int? {
    guard count > 0, dx * dx + dy * dy > deadZone * deadZone else { return nil }
    var angle = atan2(dx, dy) // 0 at top, increasing clockwise
    if angle < 0 { angle += 2 * .pi }
    let width = 2 * .pi / Double(count)
    return Int((angle + width / 2) / width) % count
}
