import Testing
import CoreGraphics
@testable import TurnstileCore

private let hold = KnobMachine.Action.armTimer(KnobMachine.holdDelay)
private let settle = KnobMachine.Action.armTimer(KnobMachine.settleDelay)
private let lockArm = KnobMachine.Action.armTimer(max(KnobMachine.defaultLockDelay - KnobMachine.holdDelay, 0.05))

@Test func turnPassesThroughWhenIdle() {
    var m = KnobMachine()
    #expect(m.handle(KnobEvent(.volumeUp, down: true)) == (false, []))
    #expect(m.state == .idle)
}

@Test func quickClickRepostsMuteAfterSettle() {
    var m = KnobMachine()
    #expect(m.handle(KnobEvent(.press, down: true)) == (true, [hold]))
    #expect(m.handle(KnobEvent(.press, down: true, repeat: true)) == (true, [])) // auto-repeat swallowed
    #expect(m.handle(KnobEvent(.press, down: false)) == (true, [settle]))
    let fired = m.timerFired(); #expect(fired == [.repostClick])
    #expect(m.state == .idle)
}

@Test func holdThenReleaseCommits() {
    var m = KnobMachine()
    _ = m.handle(KnobEvent(.press, down: true))
    let opened = m.timerFired(); #expect(opened == [.openMenu, lockArm])
    #expect(m.handle(KnobEvent(.press, down: false)) == (true, [settle]))
    let fired = m.timerFired(); #expect(fired == [.commit])
    #expect(m.state == .idle)
}

/// The sequence recorded from the real keyboard: holding and turning shows up as
/// press up immediately followed by volume events, and no further release.
@Test func holdTurnOnQMKLatchesThenClickCommits() {
    var m = KnobMachine()
    _ = m.handle(KnobEvent(.press, down: true))
    _ = m.handle(KnobEvent(.press, down: true, repeat: true))
    _ = m.timerFired() // menu opens
    #expect(m.handle(KnobEvent(.press, down: false)) == (true, [settle]))
    #expect(m.handle(KnobEvent(.volumeUp, down: true)) == (true, [.cancelTimer, .lock, .move(1)]))
    #expect(m.handle(KnobEvent(.volumeUp, down: false)) == (true, []))
    #expect(m.handle(KnobEvent(.volumeDown, down: true)) == (true, [.move(-1)]))
    #expect(m.state == .latched)
    #expect(m.handle(KnobEvent(.press, down: true)) == (true, [.commit]))
    #expect(m.handle(KnobEvent(.press, down: true, repeat: true)) == (true, [])) // tail of the click swallowed
    #expect(m.handle(KnobEvent(.press, down: false)) == (true, []))
    #expect(m.handle(KnobEvent(.volumeUp, down: true)) == (false, [])) // volume works again
}

@Test func fastPressAndTurnOnQMKOpensLatched() {
    var m = KnobMachine()
    _ = m.handle(KnobEvent(.press, down: true))
    #expect(m.handle(KnobEvent(.press, down: false)) == (true, [settle]))
    #expect(m.handle(KnobEvent(.volumeDown, down: true)) == (true, [.cancelTimer, .openMenu, .lock, .move(-1)]))
    #expect(m.state == .latched)
}

@Test func holdTurnReleaseWithF18() {
    var m = KnobMachine()
    _ = m.handle(KnobEvent(.press, down: true))
    #expect(m.handle(KnobEvent(.volumeUp, down: true)) == (true, [.openMenu, lockArm, .move(1)]))
    #expect(m.handle(KnobEvent(.volumeUp, down: true)) == (true, [.move(1)]))
    #expect(m.handle(KnobEvent(.press, down: false)) == (true, [settle]))
    let fired = m.timerFired(); #expect(fired == [.commit])
}

@Test func releaseAfterCancelIsSwallowed() {
    var m = KnobMachine()
    _ = m.handle(KnobEvent(.press, down: true))
    _ = m.timerFired()
    m.cancel()
    #expect(m.handle(KnobEvent(.press, down: false)) == (true, []))
    #expect(m.handle(KnobEvent(.volumeUp, down: true)) == (false, []))
    let late = m.timerFired(); #expect(late == [])
}

@Test func stepWraps() {
    #expect(step(nil, by: 1, count: 8) == 0)
    #expect(step(nil, by: -1, count: 8) == 7)
    #expect(step(7, by: 1, count: 8) == 0)
    #expect(step(0, by: -1, count: 8) == 7)
}

@Test func sliceFromPointer() {
    #expect(sliceIndex(dx: 0, dy: 10, count: 8, deadZone: 30) == nil)   // dead zone
    #expect(sliceIndex(dx: 0, dy: 100, count: 8, deadZone: 30) == 0)    // top
    #expect(sliceIndex(dx: 100, dy: 0, count: 8, deadZone: 30) == 2)    // right
    #expect(sliceIndex(dx: 0, dy: -100, count: 8, deadZone: 30) == 4)   // bottom
    #expect(sliceIndex(dx: -100, dy: 0, count: 8, deadZone: 30) == 6)   // left
    #expect(sliceIndex(dx: -10, dy: 100, count: 8, deadZone: 30) == 0)  // just left of top wraps to 0
}

@Test func menuOpenStates() {
    var m = KnobMachine()
    #expect(!m.isMenuOpen)
    _ = m.handle(KnobEvent(.press, down: true))
    #expect(!m.isMenuOpen) // pending: no menu yet
    _ = m.timerFired()
    #expect(m.isMenuOpen)
    _ = m.handle(KnobEvent(.press, down: false))
    #expect(m.isMenuOpen) // released(wasOpen): still up for 60 ms
    _ = m.handle(KnobEvent(.volumeUp, down: true))
    #expect(m.isMenuOpen) // latched
    _ = m.handle(KnobEvent(.press, down: true))
    #expect(!m.isMenuOpen)
}

@Test func appRingsAppearOnlyInTheirAppAndComeFirst() {
    let rings: [[String]] = [[], ["com.a"], ["com.b", "com.a"], []]
    #expect(visibleRings(for: "com.a", ringApps: rings) == [1, 2, 0, 3])
    #expect(visibleRings(for: "com.b", ringApps: rings) == [2, 0, 3])
    #expect(visibleRings(for: "com.z", ringApps: rings) == [0, 3])
    #expect(visibleRings(for: nil, ringApps: rings) == [0, 3])
    #expect(visibleRings(for: "com.z", ringApps: [["com.a"]]) == [0]) // nothing general: show everything, never empty
}

@Test func keystrokeParsing() {
    let k = Keystroke("cmd+shift+p")
    #expect(k?.keyCode == 35)
    #expect(k?.command == true && k?.shift == true && k?.option == false && k?.control == false)
    #expect(Keystroke(" Ctrl + ` ")?.keyCode == 50)
    #expect(Keystroke(" Ctrl + ` ")?.control == true)
    #expect(Keystroke("opt+shift+f")?.option == true)
    #expect(Keystroke("f12")?.keyCode == 111)
    #expect(Keystroke("cmd+left")?.keyCode == 123)
    #expect(Keystroke("cmd+[")?.keyCode == 33)
    #expect(Keystroke("space")?.keyCode == 49)
    #expect(Keystroke("cmd") == nil)       // modifiers only
    #expect(Keystroke("cmd+a+b") == nil)   // two keys
    #expect(Keystroke("cmd+nope") == nil)
    #expect(Keystroke("") == nil)
}

private let area = CGRect(x: 0, y: 25, width: 1000, height: 800) // below a 25pt menu bar
private let win = CGRect(x: 100, y: 100, width: 400, height: 300)

@Test func windowHalvesAndQuarters() {
    #expect(frame(for: .left, window: win, in: area) == CGRect(x: 0, y: 25, width: 500, height: 800))
    #expect(frame(for: .right, window: win, in: area) == CGRect(x: 500, y: 25, width: 500, height: 800))
    #expect(frame(for: .top, window: win, in: area) == CGRect(x: 0, y: 25, width: 1000, height: 400))
    #expect(frame(for: .bottomRight, window: win, in: area) == CGRect(x: 500, y: 425, width: 500, height: 400))
    #expect(frame(for: .maximize, window: win, in: area) == area)
}

@Test func centerKeepsSizeAndShrinksToFit() {
    #expect(frame(for: .center, window: win, in: area) == CGRect(x: 300, y: 275, width: 400, height: 300))
    let big = CGRect(x: 0, y: 0, width: 2000, height: 100)
    #expect(frame(for: .center, window: big, in: area) == CGRect(x: 0, y: 375, width: 1000, height: 100))
}

@Test func displayOpsDoNotResizeInPlace() {
    #expect(frame(for: .nextDisplay, window: win, in: area) == win)
}

@Test func carryKeepsRelativePositionAndClamps() {
    let src = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let dst = CGRect(x: 1000, y: 0, width: 2000, height: 1000)
    #expect(carry(CGRect(x: 500, y: 400, width: 200, height: 100), from: src, to: dst) == CGRect(x: 2000, y: 500, width: 200, height: 100))
    // a window hanging off the right edge is pulled back inside
    #expect(carry(CGRect(x: 900, y: 0, width: 400, height: 100), from: src, to: dst).maxX == dst.maxX)
}


@Test func holdingPastTheLockDelayLocksTheMenuOpen() {
    var m = KnobMachine()
    _ = m.handle(KnobEvent(.press, down: true))
    _ = m.timerFired() // opens and arms the lock timer
    let locked = m.timerFired(); #expect(locked == [.lock])
    #expect(m.state == .latched)
    #expect(m.isMenuOpen)
    // letting go no longer picks anything, and turning keeps moving the selection
    #expect(m.handle(KnobEvent(.press, down: true, repeat: true)) == (true, []))
    #expect(m.handle(KnobEvent(.press, down: false)) == (true, []))
    #expect(m.state == .latched)
    #expect(m.handle(KnobEvent(.volumeUp, down: true)) == (true, [.move(1)]))
    // the next click picks
    #expect(m.handle(KnobEvent(.press, down: true)) == (true, [.commit]))
    #expect(m.state == .idle)
}

@Test func releasingBeforeTheLockDelayStillPicks() {
    var m = KnobMachine()
    _ = m.handle(KnobEvent(.press, down: true))
    _ = m.timerFired()
    // the release arms the settle timer, which replaces the lock timer
    #expect(m.handle(KnobEvent(.press, down: false)) == (true, [settle]))
    let fired = m.timerFired(); #expect(fired == [.commit])
}

@Test func lockDelayIsConfigurableAndNeverBeforeTheMenuOpens() {
    var m = KnobMachine()
    m.lockDelay = 1.5
    _ = m.handle(KnobEvent(.press, down: true))
    let opened = m.timerFired(); #expect(opened == [.openMenu, .armTimer(1.25)])

    var quick = KnobMachine()
    quick.lockDelay = 0.1 // shorter than the hold delay
    _ = quick.handle(KnobEvent(.press, down: true))
    let openedQuick = quick.timerFired(); #expect(openedQuick == [.openMenu, .armTimer(0.05)])
}


@Test func keystrokeTextRoundTrips() {
    #expect(Keystroke("cmd+shift+p")?.spec == "cmd+shift+p")
    #expect(Keystroke("Shift + Opt + F")?.spec == "opt+shift+f")
    #expect(Keystroke("ctrl+cmd+up")?.spec == "cmd+ctrl+up")
    #expect(Keystroke("enter")?.spec == "return")
    #expect(Keystroke("esc")?.spec == "escape")
    #expect(Keystroke(keyCode: 35, command: true, shift: true)?.spec == "cmd+shift+p")
    #expect(Keystroke(keyCode: 200) == nil)
    #expect(Keystroke("cmd+shift+t")?.symbols == "⇧⌘T")
    #expect(Keystroke("ctrl+opt+left")?.symbols == "⌃⌥←")
    // every key we can print parses back to the same key
    for code in UInt16(0)...127 {
        if let k = Keystroke(keyCode: code, command: true) { #expect(Keystroke(k.spec)?.keyCode == code) }
    }
}

@Test func symbolPickerFiltersAndSearches() {
    #expect(SymbolNames.isLocaleVariant("0.circle.ar"))
    #expect(SymbolNames.isLocaleVariant("character.book.closed.fill.hi"))
    #expect(!SymbolNames.isLocaleVariant("0.circle"))
    #expect(!SymbolNames.isLocaleVariant("4k.tv")) // two letters after the dot, but a real symbol
    #expect(!SymbolNames.isLocaleVariant("ar"))    // no dot: not a variant

    #expect(SymbolNames.picturesFirst(["0.circle", "a.square", "star", "10.lane", "tv"]) == ["star", "tv", "0.circle", "a.square", "10.lane"])

    let names = ["star", "star.fill", "heart.fill", "arrow.up.circle"]
    #expect(SymbolNames.search(names, "") == names)
    #expect(SymbolNames.search(names, "  ") == names)
    #expect(SymbolNames.search(names, "fill") == ["star.fill", "heart.fill"])
    #expect(SymbolNames.search(names, "ARROW circle") == ["arrow.up.circle"])
    #expect(SymbolNames.search(names, "zzz").isEmpty)
}

/// Once crashed the app: turning on an empty ring (e.g. no clipboard text) selected slice 0 of nothing,
/// and drawing the ring trapped with "Index out of range".
@Test func turningOnAnEmptyRingSelectsNothing() {
    #expect(step(nil, by: 1, count: 0) == nil)
    #expect(step(nil, by: -1, count: 0) == nil)
    #expect(step(3, by: 1, count: 0) == nil)
}

@Test func fastDoubleClickMutesTwice() {
    var m = KnobMachine()
    _ = m.handle(KnobEvent(.press, down: true))
    _ = m.handle(KnobEvent(.press, down: false))
    #expect(m.handle(KnobEvent(.press, down: true)) == (true, [.repostClick, hold]))
    #expect(m.handle(KnobEvent(.press, down: false)) == (true, [settle]))
    let fired = m.timerFired(); #expect(fired == [.repostClick])
}

@Test func quickClickCanOpenTheMenuInstead() {
    var m = KnobMachine()
    m.openOnClick = true
    _ = m.handle(KnobEvent(.press, down: true))
    _ = m.handle(KnobEvent(.press, down: false))
    let fired = m.timerFired(); #expect(fired == [.openMenu, .lock])
    #expect(m.handle(KnobEvent(.volumeUp, down: true)) == (true, [.move(1)]))
    #expect(m.handle(KnobEvent(.press, down: true)) == (true, [.commit]))
}

@Test func websiteAddresses() {
    #expect(webURL("tel:5551234")?.absoluteString == "tel:5551234")
    #expect(webURL("example.com:8080/a")?.absoluteString == "https://example.com:8080/a")
    #expect(webURL("example.com")?.absoluteString == "https://example.com")
    #expect(webURL(" https://a.b/c ")?.absoluteString == "https://a.b/c")
    #expect(webURL("localhost:3000")?.absoluteString == "http://localhost:3000")
    #expect(webURL("mailto:a@b.c")?.absoluteString == "mailto:a@b.c")
    #expect(webURL("  ") == nil)
}

@Test func adjustingTakesTheKnobUntilAClick() {
    var m = KnobMachine()
    let idle = KnobMachine.Action.armTimer(10)
    let begun = m.beginAdjusting(timeout: 10); #expect(begun == [idle])
    #expect(!m.isMenuOpen)
    // the click that chose the slice is still going down and up: that must not end it
    #expect(m.handle(KnobEvent(.press, down: true, repeat: true)) == (true, []))
    #expect(m.handle(KnobEvent(.press, down: false)) == (true, []))
    #expect(m.handle(KnobEvent(.volumeUp, down: true)) == (true, [.adjust(1), idle]))
    #expect(m.handle(KnobEvent(.volumeUp, down: false)) == (true, []))
    #expect(m.handle(KnobEvent(.volumeDown, down: true)) == (true, [.adjust(-1), idle]))
    #expect(m.handle(KnobEvent(.press, down: true)) == (true, [.cancelTimer, .endAdjust]))
    #expect(m.handle(KnobEvent(.press, down: false)) == (true, [])) // doesn't mute
    #expect(m.handle(KnobEvent(.volumeUp, down: true)) == (false, [])) // the volume is back
}

@Test func adjustingEndsByItself() {
    var m = KnobMachine()
    _ = m.beginAdjusting(timeout: 4)
    let fired = m.timerFired(); #expect(fired == [.endAdjust])
    #expect(m.handle(KnobEvent(.volumeUp, down: true)) == (false, []))
}

@Test func adjustKeysAreRealKeystrokes() {
    for op in AdjustOp.allCases {
        for d in [1, -1] { if let k = op.keys(d) { #expect(Keystroke(k) != nil, "\(op) \(k)") } }
        #expect(op.keys(1) == nil || op.keys(1) != op.keys(-1))
    }
}

@Test func fasterTurnsScrollFurther() {
    #expect(AdjustOp.scrollLines(gap: 5) == 2)
    #expect(AdjustOp.scrollLines(gap: 0.12) == 3)
    #expect(AdjustOp.scrollLines(gap: 0.03) == 12)
    #expect(AdjustOp.scrollLines(gap: 0.001) == 16)
    #expect(AdjustOp.scrollLines(gap: 0) == 2) // no usable timing
    #expect(AdjustOp.scrollLines(gap: -1) == 2)
}

@Test func dialSitsBesideThePointerAndStaysOnScreen() {
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    #expect(besidePointer(CGPoint(x: 500, y: 400), size: 100, in: screen) == CGPoint(x: 528, y: 272))
    #expect(besidePointer(CGPoint(x: 990, y: 5), size: 100, in: screen) == CGPoint(x: 862, y: 33)) // bottom right: flips both ways
    for p in [CGPoint(x: 0, y: 0), CGPoint(x: 1000, y: 800), CGPoint(x: 0, y: 800), CGPoint(x: 1000, y: 0)] {
        #expect(screen.contains(CGRect(origin: besidePointer(p, size: 100, in: screen), size: CGSize(width: 100, height: 100))))
    }
}

/// Random presses, turns, pauses, cancels and adjustments: whatever the order, the menu opens and closes in step
/// with the machine, and leaving the knob alone always gives the volume back.
@Test func anyOrderOfEventsStaysConsistent() {
    var rng = SystemRandomNumberGenerator()
    for round in 0..<3000 {
        var m = KnobMachine()
        m.openOnClick = round % 3 == 0
        var menuOpen = false, adjusting = false, timer = false
        var trail: [String] = []
        func apply(_ actions: [KnobMachine.Action]) {
            for a in actions {
                switch a {
                case .armTimer: timer = true
                case .cancelTimer: timer = false
                case .openMenu: #expect(!menuOpen, "opened twice: \(trail)"); menuOpen = true
                case .commit: #expect(menuOpen, "ran without a menu: \(trail)"); menuOpen = false
                case .move, .lock: #expect(menuOpen, "\(a) without a menu: \(trail)")
                case .adjust: #expect(adjusting, "adjusted while not adjusting: \(trail)")
                case .endAdjust: #expect(adjusting, "ended twice: \(trail)"); adjusting = false
                case .repostClick: break
                }
            }
        }
        for _ in 0..<40 {
            let n = Int.random(in: 0..<9, using: &rng)
            trail.append("\(n)")
            switch n {
            case 0, 1: apply(m.handle(KnobEvent(.press, down: true)).actions)
            case 2, 3: apply(m.handle(KnobEvent(.press, down: false)).actions)
            case 4: apply(m.handle(KnobEvent(.press, down: true, repeat: true)).actions)
            case 5: apply(m.handle(KnobEvent(.volumeUp, down: true)).actions)
            case 6: apply(m.handle(KnobEvent(.volumeDown, down: true)).actions)
            case 7: if timer { timer = false; apply(m.timerFired()) }
            default:
                if menuOpen, Bool.random(using: &rng) { menuOpen = false; adjusting = true; apply(m.beginAdjusting(timeout: 4)) }
                else { m.cancel(); menuOpen = false; adjusting = false; timer = false }
            }
            #expect(m.isMenuOpen == menuOpen, "out of step: \(trail)")
        }
        // hands off: every pending timer runs out
        _ = m.handle(KnobEvent(.press, down: false)).actions.map { apply([$0]) }
        for _ in 0..<4 where timer { timer = false; apply(m.timerFired()) }
        if menuOpen { apply(m.handle(KnobEvent(.press, down: true)).actions) } // a locked menu waits for a click
        for _ in 0..<4 where timer { timer = false; apply(m.timerFired()) }
        #expect(m.state == .idle && m.handle(KnobEvent(.volumeUp, down: true)) == (false, []), "volume lost: \(trail)")
    }
}

@Test func slowNotchesRunOneAtATimeAndCancelOut() {
    var q = NotchQueue()
    let first = q.turned(1); #expect(first == 1)
    let more = [q.turned(1), q.turned(1)]; #expect(more == [nil, nil])
    let next = q.finished(); #expect(next == 1)
    _ = q.turned(-1) // turning back cancels the one still waiting
    let none = q.finished(); #expect(none == nil)
    let back = q.turned(-1); #expect(back == -1)
    for _ in 0..<50 { _ = q.turned(-1) }
    var left = 0
    while q.finished() != nil { left += 1 }
    #expect(left == NotchQueue.limit)
    _ = q.turned(1); _ = q.turned(1); q.clear()
    let cleared = q.finished(); #expect(cleared == nil)
}
