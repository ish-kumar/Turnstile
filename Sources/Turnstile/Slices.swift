import AppKit
import TurnstileCore

/// One ring slice. The first of `app`, `shortcut`, `url`, `window`, `shell`, `keys`, `paste`, `adjust` that is set wins.
struct Slice: Codable, Equatable {
    var title: String
    var symbol: String?   // SF Symbol; app slices default to the app icon
    var app: String?      // bundle id
    var shortcut: String? // Shortcuts.app shortcut name
    var url: String?
    var window: String?   // WindowOp name, applied to the frontmost app's focused window
    var shell: String?    // run with /bin/zsh -c
    var keys: String?     // keystroke sent to the frontmost app, e.g. "cmd+shift+p"
    var paste: String?    // text pasted into the frontmost app
    var adjust: String?   // AdjustOp name: turning the knob changes it until you click
    var turnAction: String? // for adjust "custom": TurnAction name, what a notch does…
    var turnLeft: String?   // …and the keys, Shortcut or command for each direction
    var turnRight: String?
}

struct Ring: Codable, Equatable {
    var name: String
    var slices: [Slice]?
    var recent: Bool?     // slices are the most recently used running apps, filled in when shown
    var clipboard: Bool?  // slices are your recent clipboard text, built when shown; picking one pastes it
    var apps: [String]?   // bundle ids: this ring is only shown while one of them is frontmost, and opens first there
}

struct Config: Codable, Equatable {
    var rings: [Ring]
    var lockSeconds: Double? // hold the knob this long and the menu locks open; default KnobMachine.defaultLockDelay
    var openOnClick: Bool?   // a quick click opens the menu instead of muting
    var version: Int?        // config format: 2 added the clipboard and per-app rings, 3 the Adjust ring

    static let currentVersion = 3

    /// `TURNSTILE_CONFIG` points development runs at another file, away from your real rings.
    static let fileURL = ProcessInfo.processInfo.environment["TURNSTILE_CONFIG"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Turnstile/config.json")

    private static func w(_ title: String, _ symbol: String, _ op: WindowOp) -> Slice {
        Slice(title: title, symbol: symbol, window: op.rawValue)
    }

    private static func k(_ title: String, _ symbol: String, _ keys: String) -> Slice {
        Slice(title: title, symbol: symbol, keys: keys)
    }

    private static func browser(_ name: String, _ bundleID: String, extra: [Slice] = []) -> Ring {
        Ring(name: name, slices: [
            k("New Tab", "plus.square", "cmd+t"),
            k("Reopen Tab", "arrow.uturn.backward.square", "cmd+shift+t"),
            k("Reload", "arrow.clockwise", "cmd+r"),
            k("Forward", "arrow.right.circle", "cmd+]"),
            k("Address Bar", "magnifyingglass", "cmd+l"),
            k("Back", "arrow.left.circle", "cmd+["),
            k("Close Tab", "xmark.square", "cmd+w"),
        ] + extra, apps: [bundleID])
    }

    static let defaults = Config(rings: [
        Ring(name: "Apps", slices: [
            Slice(title: "Safari", app: "com.apple.Safari"),
            Slice(title: "Finder", app: "com.apple.finder"),
            Slice(title: "Terminal", app: "com.apple.Terminal"),
            Slice(title: "Notes", app: "com.apple.Notes"),
            Slice(title: "Mail", app: "com.apple.mail"),
            Slice(title: "Messages", app: "com.apple.MobileSMS"),
            Slice(title: "Calendar", app: "com.apple.iCal"),
            Slice(title: "Settings", app: "com.apple.systempreferences"),
        ]),
        Ring(name: "Recent", recent: true),
        Ring(name: "Clipboard", clipboard: true),
        // Laid out like the screen: slice 0 is the top half, then clockwise.
        Ring(name: "Windows", slices: [
            w("Top Half", "rectangle.tophalf.filled", .top),
            w("Top Right", "rectangle.inset.topright.filled", .topRight),
            w("Right Half", "rectangle.righthalf.filled", .right),
            w("Bottom Right", "rectangle.inset.bottomright.filled", .bottomRight),
            w("Bottom Half", "rectangle.bottomhalf.filled", .bottom),
            w("Bottom Left", "rectangle.inset.bottomleft.filled", .bottomLeft),
            w("Left Half", "rectangle.lefthalf.filled", .left),
            w("Top Left", "rectangle.inset.topleft.filled", .topLeft),
        ]),
        Ring(name: "Layout", slices: [
            w("Maximize", "arrow.up.left.and.arrow.down.right", .maximize),
            w("Next Display", "arrow.right.circle", .nextDisplay),
            w("Center", "rectangle.center.inset.filled", .center),
            w("Previous Display", "arrow.left.circle", .previousDisplay),
        ]),
        adjustRing,
        Ring(name: "System", slices: [
            // First use asks macOS for permission to control System Events.
            Slice(title: "Dark Mode", symbol: "circle.lefthalf.filled",
                  shell: #"osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to not dark mode'"#),
            Slice(title: "Sleep Display", symbol: "moon.zzz", shell: "pmset displaysleepnow"),
            Slice(title: "Screen Saver", symbol: "sparkles", shell: "open -a ScreenSaverEngine"),
        ]),
    ] + appRings, version: currentVersion)

    fileprivate static let adjustRing = Ring(name: "Adjust", slices: [
        Slice(title: "Scroll", symbol: "arrow.up.and.down", adjust: AdjustOp.scroll.rawValue),
        Slice(title: "Zoom", symbol: "plus.magnifyingglass", adjust: AdjustOp.zoom.rawValue),
        Slice(title: "Undo / Redo", symbol: "arrow.uturn.backward", adjust: AdjustOp.undo.rawValue),
        Slice(title: "Brightness", symbol: "sun.max", adjust: AdjustOp.brightness.rawValue),
        Slice(title: "Tabs", symbol: "square.on.square", adjust: AdjustOp.tabs.rawValue),
        Slice(title: "Skip", symbol: "forward", adjust: AdjustOp.seek.rawValue),
    ])

    /// Rings that only appear inside their own app, using keystrokes: added to every config once (version 2).
    private static let appRings: [Ring] = [
        browser("Safari", "com.apple.Safari", extra: [k("Web Inspector", "wrench.and.screwdriver", "cmd+opt+i")]),
        browser("Chrome", "com.google.Chrome", extra: [k("DevTools", "wrench.and.screwdriver", "cmd+opt+i")]),
        Ring(name: "Finder", slices: [
            k("New Folder", "folder.badge.plus", "cmd+shift+n"),
            k("Go to Folder", "folder", "cmd+shift+g"),
            k("Show Hidden", "eye", "cmd+shift+."),
            k("Get Info", "info.circle", "cmd+i"),
            k("Duplicate", "plus.square.on.square", "cmd+d"),
            k("New Window", "macwindow", "cmd+n"),
            k("Move to Trash", "trash", "cmd+delete"),
        ], apps: ["com.apple.finder"]),
        Ring(name: "VS Code", slices: [
            k("Command Palette", "command.square", "cmd+shift+p"),
            k("Quick Open", "doc.text.magnifyingglass", "cmd+p"),
            k("Terminal", "terminal", "ctrl+`"),
            k("Sidebar", "sidebar.left", "cmd+b"),
            k("Split Editor", "rectangle.split.2x1", "cmd+\\"),
            k("Go to Definition", "arrow.turn.down.right", "f12"),
            k("Format", "text.alignleft", "opt+shift+f"),
            k("Find in Files", "magnifyingglass", "cmd+shift+f"),
        ], apps: ["com.microsoft.VSCode"]),
        Ring(name: "Spotify", slices: [
            k("Play / Pause", "playpause.fill", "space"),
            k("Next", "forward.fill", "cmd+right"),
            k("Volume Up", "speaker.plus", "cmd+up"),
            k("Like", "heart", "opt+shift+b"),
            k("Search", "magnifyingglass", "cmd+l"),
            k("Shuffle", "shuffle", "cmd+s"),
            k("Volume Down", "speaker.minus", "cmd+down"),
            k("Previous", "backward.fill", "cmd+left"),
        ], apps: ["com.spotify.client"]),
    ]

    /// v1 files were `{"slices": [...]}`.
    private struct V1: Codable { var slices: [Slice] }

    func save(to url: URL = Config.fileURL) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do { try enc.encode(self).write(to: url, options: .atomic) } catch { NSLog("Turnstile: could not save config: \(error)") }
    }

    /// Copies the file next to itself, never over an earlier backup: config.json.broken, .broken-2, .broken-3…
    /// One that already has a copy is left alone, or a broken file would be copied again at every launch.
    private static func backUp(_ url: URL, as suffix: String) {
        let names = (1...).lazy.map { url.appendingPathExtension($0 == 1 ? suffix : "\(suffix)-\($0)") }
        guard let free = names.first(where: {
            !FileManager.default.fileExists(atPath: $0.path) || FileManager.default.contentsEqual(atPath: $0.path, andPath: url.path)
        }) else { return }
        try? FileManager.default.copyItem(at: url, to: free)
    }

    /// Older files gain the rings added since they were written, once; everything else is left as the user has it.
    private static func upgraded(_ old: Config, at url: URL) -> Config {
        guard (old.version ?? 1) < currentVersion else { return old }
        var config = old
        if (old.version ?? 1) < 2 { config.rings += defaults.rings.filter { $0.clipboard == true || $0.apps != nil } }
        config.rings.append(adjustRing)
        config.version = currentVersion
        backUp(url, as: "before-v\(currentVersion)")
        config.save(to: url)
        return config
    }

    static func keepBroken(at url: URL = Config.fileURL) { backUp(url, as: "broken") }

    /// False when there is no file or it has a mistake in it, so `load` would fall back to the defaults.
    static func isReadable(at url: URL = Config.fileURL) -> Bool {
        guard let data = try? Data(contentsOf: url) else { return false }
        return (try? JSONDecoder().decode(Config.self, from: data)) != nil || (try? JSONDecoder().decode(V1.self, from: data)) != nil
    }

    /// Loads the config, writing the defaults on first run. A v1 file keeps its slices as the first ring, gains
    /// the new default rings, and is backed up to config.json.bak. A broken file is
    /// copied to config.json.broken and the defaults are used.
    static func load(from url: URL = Config.fileURL) -> Config {
        let dec = JSONDecoder()
        if FileManager.default.fileExists(atPath: url.path) {
            guard let data = try? Data(contentsOf: url) else {
                NSLog("Turnstile: config.json can't be read, using defaults")
                return defaults
            }
            if let config = try? dec.decode(Config.self, from: data) { return upgraded(config, at: url) }
            if let old = try? dec.decode(V1.self, from: data) {
                let config = Config(rings: [Ring(name: "Apps", slices: old.slices)] + defaults.rings.dropFirst(), version: currentVersion)
                backUp(url, as: "bak")
                config.save(to: url)
                return config
            }
            // Using defaults; the first edit in Settings overwrites the file, so keep the broken one.
            keepBroken(at: url)
            NSLog("Turnstile: bad config.json (copied next to it as .broken), using defaults")
            return defaults
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        defaults.save(to: url)
        return defaults
    }
}

enum SliceKind: String, CaseIterable, Identifiable {
    case app = "Open app", shortcut = "Run Shortcut", url = "Open website", window = "Move window"
    case adjust = "Turn to adjust", keys = "Press keys", paste = "Paste text", shell = "Run command"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .app: "arrow.up.forward.app"
        case .shortcut: "square.stack.3d.up"
        case .url: "globe"
        case .window: "macwindow"
        case .adjust: "dial.medium"
        case .keys: "keyboard"
        case .paste: "doc.on.clipboard"
        case .shell: "terminal"
        }
    }
}

extension Slice {
    /// Same priority order as `run()`.
    var kind: SliceKind {
        if app != nil { .app } else if shortcut != nil { .shortcut } else if url != nil { .url }
        else if window != nil { .window } else if shell != nil { .shell }
        else if keys != nil { .keys } else if paste != nil { .paste }
        else if adjust != nil { .adjust } else { .shell }
    }

    /// Switching kind drops the old action and starts the new one empty.
    mutating func setKind(_ k: SliceKind) {
        (app, shortcut, url, window, shell, keys, paste, adjust) = (nil, nil, nil, nil, nil, nil, nil, nil)
        (turnAction, turnLeft, turnRight) = (nil, nil, nil)
        switch k {
        case .app: app = ""
        case .shortcut: shortcut = ""
        case .url: url = ""
        case .window: window = WindowOp.left.rawValue
        case .shell: shell = ""
        case .keys: keys = ""
        case .paste: paste = ""
        case .adjust: adjust = AdjustOp.scroll.rawValue
        }
    }

    /// The default slice for the same window move or adjustment: its name and icon suit any slice that does that.
    private var preset: Slice? {
        if window != nil { return Config.defaults.rings.lazy.compactMap(\.slices).joined().first { $0.window == window } }
        guard let op = adjust.flatMap(AdjustOp.init) else { return nil }
        return Config.adjustRing.slices?.first { $0.adjust == adjust } ?? Slice(title: op.label, symbol: op == .custom ? "dial.medium" : op.directions.right)
    }

    /// Makes a change, then renames and re-icons the slice to match, unless you gave it your own name or icon.
    mutating func following(_ change: (inout Slice) -> Void) {
        let old = preset
        change(&self)
        guard let new = preset ?? old.map({ _ in Slice(title: "New Slice") }) else { return }
        if title.isEmpty || title.hasPrefix("New ") || title == old?.title { title = new.title }
        if symbol == nil || symbol == old?.symbol { symbol = new.symbol }
    }

    /// The text of the action, whichever kind it is.
    var value: String {
        get { app ?? shortcut ?? url ?? window ?? shell ?? keys ?? paste ?? adjust ?? "" }
        set {
            switch kind {
            case .app: app = newValue
            case .shortcut: shortcut = newValue
            case .url: url = newValue
            case .window: window = newValue
            case .shell: shell = newValue
            case .keys: keys = newValue
            case .paste: paste = newValue
            case .adjust: adjust = newValue
            }
        }
    }

    /// Pasted text with no icon is drawn as its own text on the ring (that's how clipboard clips are told apart).
    var showsText: Bool { paste != nil && symbol == nil }
}

/// Icons keyed by what they depend on, so opening the menu never goes back to LaunchServices.
private var iconCache: [String: NSImage] = [:]

extension Slice {
    var appURL: URL? { app.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } }

    var icon: NSImage {
        let fallback = url != nil ? "link" : "bolt.fill"
        let key = symbol ?? app ?? fallback
        if let hit = iconCache[key] { return hit }
        let img: NSImage
        // Large nominal sizes make SwiftUI draw from the high-resolution representation; app icons come with a
        // 32 pt size, so a 44 pt slot upscaled a 64 px bitmap.
        let big = NSImage.SymbolConfiguration(pointSize: 96, weight: .regular)
        if let symbol, let s = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?.withSymbolConfiguration(big) { img = s }
        else if let appURL { img = NSWorkspace.shared.icon(forFile: appURL.path); img.size = NSSize(width: 128, height: 128) }
        else { img = NSImage(systemSymbolName: fallback, accessibilityDescription: title)!.withSymbolConfiguration(big)! }
        iconCache[key] = img
        return img
    }

    /// Anything that can't run says so on screen; a slice that silently does nothing looks like a broken app.
    func run() {
        switch kind {
        case .app:
            guard let appURL else { return fail(value.isEmpty ? "no app chosen" : "the app isn't installed") }
            NSWorkspace.shared.openApplication(at: appURL, configuration: .init()) { _, error in
                if let error { DispatchQueue.main.async { fail(error.localizedDescription) } }
            }
        case .shortcut:
            value.isEmpty ? fail("no shortcut chosen") : spawn("/usr/bin/shortcuts", ["run", value])
        case .url:
            guard let url = webURL(value), NSWorkspace.shared.open(url) else { return fail("can't open that address") }
        case .window:
            guard let op = WindowOp(rawValue: value) else { return fail("unknown window action") }
            if !WindowActions.perform(op) { fail("no window here that can be moved") }
        case .shell:
            value.isEmpty ? fail("no command set") : spawn("/bin/zsh", ["-c", value])
        case .keys:
            if !Keys.press(value) { fail("not a valid key combination") }
        case .adjust:
            // Ones that can start get the knob instead of running (see App.swift).
            fail(adjust == AdjustOp.custom.rawValue ? "nothing set for turning yet" : "unknown adjustment")
        case .paste:
            value.isEmpty ? fail("no text set") : Keys.paste(value) // pasting nothing would just wipe the clipboard
        }
    }

    /// The adjustment to hand the knob to, if this slice is one and has something to do.
    var adjustment: AdjustOp? {
        guard let op = adjust.flatMap(AdjustOp.init) else { return nil }
        return op == .custom && (turnLeft ?? "").isEmpty && (turnRight ?? "").isEmpty ? nil : op
    }

    var turnKind: TurnAction { turnAction.flatMap(TurnAction.init) ?? .keys }

    /// One notch of a custom adjustment. `done` is called on the main thread when it has finished.
    func turn(_ delta: Int, done: @escaping () -> Void) {
        let value = (delta > 0 ? turnRight : turnLeft) ?? ""
        guard !value.isEmpty else { return done() }
        switch turnKind {
        case .keys:
            if !Keys.press(value) { fail("not a valid key combination") }
            done()
        case .shortcut: spawn("/usr/bin/shortcuts", ["run", value], done: done)
        case .shell: spawn("/bin/zsh", ["-c", value], done: done)
        }
    }

    private func fail(_ why: String) {
        log.error("slice failed: \(why, privacy: .public)")
        Toast.show("\(title.isEmpty ? "Slice" : title): \(why)")
    }

    private func spawn(_ path: String, _ args: [String], done: @escaping () -> Void = {}) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.terminationHandler = { p in
            let code = p.terminationStatus
            DispatchQueue.main.async {
                if code != 0 { fail("stopped with error \(code)") }
                done()
            }
        }
        do { try p.run() } catch { fail(error.localizedDescription); done() }
    }
}

/// Running apps, most recently activated first. Only updates when the user switches apps.
enum Recents {
    private static var ids: [String] = []

    static func start() {
        ids = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .sorted { ($0.launchDate ?? .distantPast) > ($1.launchDate ?? .distantPast) }
            .compactMap(\.bundleIdentifier)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular, let id = app.bundleIdentifier else { return }
            ids.removeAll { $0 == id }
            ids.insert(id, at: 0)
        }
    }

    /// Still-running apps in recency order, minus the one you're already in.
    static func slices(excluding front: String?, limit: Int = 8) -> [Slice] {
        let running = NSWorkspace.shared.runningApplications
        return ids.compactMap { id -> Slice? in
            guard id != front, let app = running.first(where: { $0.bundleIdentifier == id }) else { return nil }
            return Slice(title: app.localizedName ?? id, app: id)
        }.prefix(limit).map { $0 }
    }
}
