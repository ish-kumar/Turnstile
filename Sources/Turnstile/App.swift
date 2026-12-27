import AppKit
import SwiftUI
import TurnstileCore
import os

let log = Logger(subsystem: "dev.turnstile.app", category: "knob")

@main
struct TurnstileApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("Turnstile", systemImage: "dial.medium") {
            if !delegate.status.trusted {
                Button("Grant Accessibility Access…") {
                    openAccessibilitySettings()
                }
                Divider()
            }
            Button("Settings…") { delegate.showSettings() }.keyboardShortcut(",")
            Divider()
            Button("Quit Turnstile") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }
}

func openAccessibilitySettings() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
}

@Observable
final class Status { var trusted = false }

final class AppDelegate: NSObject, NSApplicationDelegate {
    let status = Status()
    let panel = MenuPanel()
    let dial = AdjustDial()
    let store = ConfigStore()
    private var settingsWindow: NSWindow?
    // `--probe`: listen-only, print decoded knob events, change nothing (Phase 0 hardware check).
    let tap = KnobTap(probe: CommandLine.arguments.contains("--probe"))
    private var retry: Timer?

    func applicationDidFinishLaunching(_ note: Notification) {
        // Dev check: render the Settings window to a PNG and quit, without touching the knob or the config.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 2 < args.count {
            snapshotSettings(store, status, ring: Int(args[i + 1]) ?? 0, to: args[i + 2])
            return
        }
        if let i = args.firstIndex(of: "--snapshot-ring"), i + 1 < args.count {
            panel.model.load(store.config)
            snapshotRing(panel.model, tabs: i + 2 < args.count ? Int(args[i + 2]) ?? 0 : 0, to: args[i + 1])
            return
        }
        installEditMenu()
        let probing = args.contains("--probe")
        if args.contains("--settings") { DispatchQueue.main.async { self.showSettings() } } // open it straight away
        Recents.start()
        panel.model.load(store.config)
        let applyKnobSettings = { [tap] (config: Config) in
            tap.lockDelay = config.lockSeconds ?? KnobMachine.defaultLockDelay
            tap.openOnClick = config.openOnClick == true
        }
        applyKnobSettings(store.config)
        store.onChange = { [panel] config in
            panel.model.load(config)
            applyKnobSettings(config)
        }
        tap.onLock = { [panel] in panel.lock() }
        tap.onOpen = { [panel] in panel.open() }
        tap.onRing = { [panel] d in panel.model.cycle(d) }
        tap.onMove = { [panel] d in panel.move(d) }
        // Run after the tap callback returns: a slow action inside it would make macOS switch the tap off.
        tap.onCommit = { [panel, tap, dial] in
            let pick = panel.close()
            if let pick, let op = pick.adjustment {
                dial.show(op, for: pick)
                tap.beginAdjusting(timeout: op.timeout)
            } else {
                DispatchQueue.main.async { pick?.run() }
            }
        }
        tap.onAdjust = { [dial] in dial.turn($0) }
        tap.onAdjustEnd = { [dial] in dial.hide() }
        tap.onEscape = { [panel] in panel.cancel() }
        tap.onAccessLost = { [weak self] in
            self?.status.trusted = false
            self?.waitForAccess()
        }
        panel.onCancel = { [tap] in tap.cancel() }

        // Prompts once; the tap can only be created after the user grants access.
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        status.trusted = AXIsProcessTrustedWithOptions(opts)
        let started = startTap()
        if !started { waitForAccess() }
        // The menu bar icon can be hidden, so an app opened by hand that shows nothing looks like it didn't start.
        if !probing, !started || !openedAtLogin { showSettings() }
        if !Config.isReadable() { Toast.show("config.json has a mistake in it, so these are the original rings. A copy of your file is next to it.") }
    }

    /// Opening the app again while it runs: the menu bar icon may be hidden behind the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    /// Only valid while launching, when the current Apple event is the one that opened the app.
    private var openedAtLogin: Bool {
        NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    private func waitForAccess() {
        retry?.invalidate()
        retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            if self?.startTap() != false { t.invalidate() }
        }
    }

    func showSettings() {
        let w = settingsWindow ?? makeSettingsWindow(store, status)
        let isNew = settingsWindow == nil
        settingsWindow = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        // Without this the first text field starts out selected, and a stray key press overwrites it.
        if isNew { DispatchQueue.main.async { w.makeFirstResponder(nil) } }
    }

    /// A menu-bar-only app has no Edit menu, so copy, paste and undo would do nothing in the settings text fields.
    private func installEditMenu() {
        let main = NSApp.mainMenu ?? NSMenu()
        guard !main.items.contains(where: { $0.title == "Edit" }) else { return }
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        item.submenu = edit
        main.addItem(item)
        NSApp.mainMenu = main
    }

    private func startTap() -> Bool {
        let ok = tap.start()
        if ok != status.trusted || retry == nil {
            log.info("knob listener \(ok ? "started" : "blocked: Accessibility not granted for this build", privacy: .public)")
        }
        status.trusted = ok
        return ok
    }
}
