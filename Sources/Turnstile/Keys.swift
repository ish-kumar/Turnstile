import AppKit
import TurnstileCore

/// Sends keystrokes to whatever app is frontmost; the ring never takes focus, so that is the app you were in.
enum Keys {
    /// Returns false if `spec` isn't a keystroke.
    @discardableResult
    static func press(_ spec: String) -> Bool {
        guard let k = Keystroke(spec) else {
            log.error("not a keystroke: \(spec, privacy: .public)")
            return false
        }
        var flags: CGEventFlags = []
        if k.command { flags.insert(.maskCommand) }
        if k.shift { flags.insert(.maskShift) }
        if k.option { flags.insert(.maskAlternate) }
        if k.control { flags.insert(.maskControl) }
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: k.keyCode, keyDown: down) else { return false }
            // The release carries no modifiers, or macOS goes on believing they are held and adds them to later events.
            e.flags = down ? flags : []
            e.setIntegerValueField(.eventSourceUserData, value: ownEventMarker) // our own tap lets it through
            e.post(tap: .cghidEventTap)
        }
        return true
    }

    /// Puts `text` on the pasteboard (replacing what was there) and pastes it.
    static func paste(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        Clipboard.wrote(text)
        press("cmd+v")
    }
}
