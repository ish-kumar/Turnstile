# Turnstile: developer guide

Menu-bar macOS app: hold a keyboard's volume knob to open a radial menu at the pointer, turn to select, click to run. Idle volume turns and a quick mute click must keep working. User docs are in README.md; signing and releases in CONTRIBUTING.md.

## Commands

```bash
./scripts/test.sh      # tests (Swift Testing)
./scripts/bundle.sh    # release build → Turnstile.app, signed. UNIVERSAL=1 for arm64 + x86_64
./scripts/release.sh   # test, universal build, dist/Turnstile-<version>.dmg
swift scripts/icon.swift                         # redraw Resources/AppIcon.icns

open Turnstile.app --args --settings             # start with Settings open
B=Turnstile.app/Contents/MacOS/Turnstile
$B --probe                       # listen only: print decoded knob events, change nothing
$B --snapshot <ring> out.png     # render Settings and quit (-1 = General). Good smoke test: run it for every ring
$B --snapshot-ring out.png [n]   # render the ring after n Tab presses. Not for the clipboard ring: it shows real clips
```

`TURNSTILE_CONFIG=<file>` uses another config file. Set it for any development run so real rings aren't touched.

## Layout

```
Sources/TurnstileCore/      no AppKit, unit tested
  KnobMachine.swift         click/hold/turn/lock state machine; step(), sliceIndex(), visibleRings(), webURL()
  Keystroke.swift           "cmd+shift+p" ↔ key code + modifiers (US key positions)
  Placement.swift           window geometry, top-left-origin coordinates
  AdjustOp.swift            what an "adjust" slice can change, its timeout and scroll speed; NotchQueue runs slow custom actions one at a time
  SymbolNames.swift         filter and search for the icon picker
Sources/Turnstile/
  App.swift                 @main, menu bar item, wiring, permission and first-run handling
  KnobTap.swift             CGEventTap: decodes events, feeds KnobMachine, performs its actions, claims the menu's keys
  MenuPanel.swift           the panel, RingModel (which ring, which slice), RadialView
  Slices.swift              Slice/Ring/Config, defaults, upgrades and backups, Slice.run(), Recents
  Settings.swift            ConfigStore (every edit saves) and the Settings window
  Adjust.swift              performs one notch of an AdjustOp; AdjustDial, the dial beside the pointer
  Clipboard.swift  Keys.swift  WindowActions.swift  Toast.swift
```

## Config

`~/Library/Application Support/Turnstile/config.json`: `{"rings": [Ring], "lockSeconds": 0.7, "openOnClick": false, "version": 3}`

- **Ring:** `name`, and one of `slices`, `recent: true`, `clipboard: true`. Optional `apps` (bundle ids): the ring shows only while one of them is frontmost, and comes first there.
- **Slice:** `title`, optional `symbol` (SF Symbol), and one action. The first one set wins: `app` (bundle id), `shortcut`, `url`, `window` (a `WindowOp`), `shell`, `keys`, `paste`, `adjust` (an `AdjustOp`). For `adjust: "custom"`: `turnAction` (`keys`, `shortcut` or `shell`), `turnLeft`, `turnRight`.
- **Upgrades:** older files gain the rings added since, once: version 2 the clipboard and per-app rings, version 3 the Adjust ring. v1 files (`{"slices": [...]}`) become the first ring.
- **Backups:** anything about to be replaced is copied alongside first (`.bak`, `.before-v3`, `.broken`), never over an earlier copy.

## How knobs behave

macOS delivers knob events as `NSEvent.systemDefined`, subtype 8. In `data1`: key = bits 16–31 (0 volume up, 1 volume down, 7 mute), state = bits 8–15 (0x0A down, 0x0B up), bit 0 = repeat.

- **QMK sends Mute and Volume in one slot.** Turning while holding makes the host see mute released just before the first turn, and the real release never arrives. So a release is trusted only after `settleDelay` (60 ms). A turn inside that window latches the menu open, and the next click runs the slice.
- **Holding past `lockDelay` latches too,** so letting go no longer runs anything.
- **F18** as the knob's click gives a real release.
- **Some knobs can't report a hold:** `openOnClick` is for them.
- A keyboard's own mute key sends the same events as a knob, so it opens the menu too.
- 60 ms is a guess that has worked in use. The log shows the real gaps.

## Rules the code depends on

- `KnobMachine` stays pure: it returns actions and `KnobTap` performs them. It has one timer slot; `.armTimer` replaces what's running. New knob behaviour starts there, with a test that replays the event sequence.
- The machine and the panel must agree on whether the menu is open. If the panel can't open, it calls `onCancel`; otherwise the knob swallows the volume with nothing on screen.
- Adjusting always ends by itself (`AdjustOp.timeout`), so a forgotten knob goes back to being the volume.
- A posted key release carries no modifier flags. Otherwise macOS believes the modifier is still held and adds it to later events.
- Everything Turnstile posts carries `ownEventMarker`, so the tap lets it through.
- The tap callback must return fast. Slices run on the next turn of the main loop.
- Never re-enable the tap without Accessibility permission: it can stall all keyboard input.
- Read the selection only through `RingModel.selectedSlice`. Empty rings are normal, and indexing past one has crashed the app before.
- The Settings window clears its first responder when opened. Otherwise the first text field starts selected and a stray key overwrites it.
- In SwiftUI lists, rows carry their own copy of the item, so a redraw after a delete can't index past the end.
- A slice that can't run says why with a `Toast`.
- Undo steps in Settings find their ring by index, so anything that reorders rings has to be undoable too.
- A hosting view that isn't on screen measures at 1x, up to half a point short on Retina: enough to cut text off.
- Clipboard history stays in memory, skips types password managers mark as concealed, and is polled only while a clipboard ring exists. Reading it can block for as long as the other side takes (Universal Clipboard, a permission prompt), so never read it on the main thread: that froze the app at launch in 1.0.1.
- A panel whose SwiftUI content can be empty needs `sizingOptions = []` on its hosting view, or the window shrinks to nothing.
- The panel never takes focus, so the frontmost app is still the user's.
- `.ultraThinMaterial` doesn't draw inside `.drawingGroup()`, so it stays outside.

## Build quirks

- **`@State` doesn't compile with only the Command Line Tools:** its macro plugin ships with Xcode. Use `@StateObject` with `Box<T>` (Settings.swift).
- **Command Line Tools also need** `--build-system native`, and a search path for `Testing.framework`. The scripts add both.
- **`#expect` can't call a mutating method.** Assign the result first.
- **In zsh, `log` is a builtin.** Use `/usr/bin/log`.
- **Snapshots leave some controls blank** and can show grey icons. That's the offscreen render. For the real thing, a process may capture its own on-screen windows without Screen Recording permission (`CGWindowListCreateImage`, via `dlsym`); a throwaway test that opens `makeSettingsWindow` can also click and type with posted `NSEvent`s, if it activates the app first. To test the knob end to end, a scratch build signed with the same certificate shares the Accessibility permission and can post unmarked `systemDefined` events at its own tap.

## Debugging

- Crashes: `~/Library/Logs/DiagnosticReports/Turnstile-*.ips`.
- Knob events and decisions: `/usr/bin/log show --last 10m --info --style compact --predicate 'subsystem == "dev.turnstile.app"'`. "blocked" means the Accessibility permission is missing.
- In a password field (Secure Event Input) the tap gets knob events but no keys, so Esc and Tab can't work there.
- Not yet tested: several displays.
