import Foundation

/// A keyboard shortcut written like "cmd+shift+p": modifiers, then exactly one key.
// shortcut: key codes are US-layout key positions, so letter shortcuts hit the wrong key on Dvorak/AZERTY;
// upgrade by reverse-mapping characters through UCKeyTranslate.
public struct Keystroke: Equatable, Sendable {
    public var keyCode: UInt16
    public var command = false, shift = false, option = false, control = false

    public init?(_ spec: String) {
        var cmd = false, sh = false, opt = false, ctl = false
        var key: UInt16?
        for part in spec.split(separator: "+") {
            switch part.trimmingCharacters(in: .whitespaces).lowercased() {
            case "": continue
            case "cmd", "command": cmd = true
            case "shift": sh = true
            case "opt", "option", "alt": opt = true
            case "ctrl", "control": ctl = true
            case let name:
                guard key == nil, let code = Self.codes[name] else { return nil }
                key = code
            }
        }
        guard let key else { return nil }
        (keyCode, command, shift, option, control) = (key, cmd, sh, opt, ctl)
    }

    /// From a recorded key press. Nil for keys the parser has no name for.
    public init?(keyCode: UInt16, command: Bool = false, shift: Bool = false, option: Bool = false, control: Bool = false) {
        guard Self.names[keyCode] != nil else { return nil }
        (self.keyCode, self.command, self.shift, self.option, self.control) = (keyCode, command, shift, option, control)
    }

    /// Canonical text that parses back to this keystroke: modifiers in the order cmd, ctrl, opt, shift, then the key.
    public var spec: String {
        var parts: [String] = []
        if command { parts.append("cmd") }
        if control { parts.append("ctrl") }
        if option { parts.append("opt") }
        if shift { parts.append("shift") }
        parts.append(Self.names[keyCode] ?? "?")
        return parts.joined(separator: "+")
    }

    /// As Mac menus write it: "⇧⌘T".
    public var symbols: String {
        let special = ["left": "←", "right": "→", "up": "↑", "down": "↓", "return": "↩", "tab": "⇥", "delete": "⌫", "escape": "⎋", "space": "Space"]
        let key = Self.names[keyCode] ?? "?"
        return (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "") + (special[key] ?? key.uppercased())
    }

    private static let aliases: Set<String> = ["enter", "backspace", "esc"]
    private static let names: [UInt16: String] = Dictionary(
        uniqueKeysWithValues: codes.filter { !aliases.contains($0.key) }.map { ($0.value, $0.key) })

    private static let codes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
        "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
        "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34,
        "p": 35, "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43,
        "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50, "delete": 51, "backspace": 51,
        "escape": 53, "esc": 53, "forwarddelete": 117, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101,
        "f10": 109, "f11": 103, "f12": 111,
    ]
}
