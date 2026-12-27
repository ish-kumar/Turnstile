import AppKit
import Testing
@testable import Turnstile

/// Feeds real CGEvents through the tap's handler (no tap is installed, nothing is posted).
private final class Rig {
    let tap = KnobTap()
    var calls: [String] = []

    init() {
        tap.onOpen = { self.calls.append("open") }
        tap.onMove = { self.calls.append("move \($0)") }
        tap.onRing = { self.calls.append("ring \($0)") }
        tap.onCommit = { self.calls.append("commit") }
        tap.onAdjust = { self.calls.append("adjust \($0)") }
        tap.onAdjustEnd = { self.calls.append("end") }
        tap.onEscape = { self.calls.append("escape"); self.tap.cancel() }
    }

    /// True if the app underneath would never see the key.
    func key(_ code: CGKeyCode, down: Bool = true, repeats: Bool = false, flags: CGEventFlags = []) -> Bool {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        e.flags = flags
        e.setIntegerValueField(.keyboardEventAutorepeat, value: repeats ? 1 : 0)
        return tap.handle(down ? .keyDown : .keyUp, e) == nil
    }

    func volumeUp() -> Bool {
        let e = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                   context: nil, subtype: 8, data1: 0x0A00, data2: -1)!.cgEvent!
        return tap.handle(e.type, e) == nil
    }

    /// Hold the click (F18) and turn: opens straight away, no timer needed.
    func open() { _ = key(0x4F); _ = volumeUp(); calls = [] }
}

private let tab: CGKeyCode = 0x30, esc: CGKeyCode = 0x35, ret: CGKeyCode = 0x24, right: CGKeyCode = 0x7C, letterA: CGKeyCode = 0

@Test func keysAreLeftAloneWhileTheMenuIsClosed() {
    let rig = Rig()
    for k in [tab, esc, ret, right, letterA] { #expect(!rig.key(k)); #expect(!rig.key(k, down: false)) }
    #expect(!rig.volumeUp())
    #expect(rig.calls.isEmpty)
}

@Test func holdAndTurnOpensAndMoves() {
    let rig = Rig()
    #expect(rig.key(0x4F))
    #expect(rig.volumeUp())
    #expect(rig.calls == ["open", "move 1"])
}

@Test func menuKeysDriveTheMenuAndNothingElse() {
    let rig = Rig()
    rig.open()
    #expect(rig.key(tab)); #expect(rig.key(tab, down: false))
    #expect(rig.key(tab, flags: .maskShift))
    #expect(rig.key(right)); #expect(rig.key(right, repeats: true))
    #expect(!rig.key(letterA))
    #expect(!rig.key(tab, flags: .maskCommand)) // Cmd-Tab stays the app switcher
    #expect(rig.calls == ["ring 1", "ring -1", "move 1", "move 1"])
}

@Test func escapeNeverReachesTheAppUnderneath() {
    let rig = Rig()
    rig.open()
    #expect(rig.key(esc))
    #expect(rig.key(esc, repeats: true)) // still held after the menu closed
    #expect(rig.key(esc, down: false))
    #expect(rig.calls == ["escape"])
    #expect(!rig.key(esc)) // the next press is the app's again
}

@Test func returnChoosesAndTheKnobReleaseIsSwallowed() {
    let rig = Rig()
    rig.open()
    #expect(rig.key(ret))
    #expect(rig.calls == ["commit"])
    #expect(rig.key(0x4F, down: false))
    #expect(!rig.volumeUp()) // the volume works again
}

@Test func escapeEndsAdjustingAndOtherKeysPassThrough() {
    let rig = Rig()
    rig.tap.beginAdjusting(timeout: 4)
    #expect(rig.volumeUp())
    #expect(!rig.key(letterA)); #expect(!rig.key(tab)); #expect(!rig.key(ret))
    #expect(rig.key(esc)); #expect(rig.key(esc, repeats: true)); #expect(rig.key(esc, down: false))
    #expect(rig.calls == ["adjust 1", "end"])
    #expect(!rig.volumeUp())
}

/// macOS can drop events (a slow moment, a password field), so the release of a key the menu took may never arrive.
@Test func aLostReleaseDoesNotSwallowALaterOne() {
    let rig = Rig()
    rig.open()
    #expect(rig.key(ret)) // its release is lost
    #expect(!rig.key(ret)) // later, in the app
    #expect(!rig.key(ret, down: false)) // or the app believes Return is still held
}
