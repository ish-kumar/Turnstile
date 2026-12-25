<img src="docs/icon.png" width="96" alt="">

# Turnstile

Turn your keyboard's volume knob into a radial menu for macOS. Hold the knob, turn to pick, click to run. Volume and mute keep working as before.

<img src="docs/ring.png" width="340" alt="The Windows ring: eight window positions around a hub, with Top Right selected">

## What it does

- **Rings of actions:** open apps, run Shortcuts, open websites, move windows, press key combinations, paste text or run shell commands.
- **Turn to adjust:** choose Scroll, Zoom, Undo, Brightness, Tabs or Skip, then keep turning the knob to change it. Set up your own with any two shortcuts, such as brush size in a drawing app.
- **Built-in rings:** your apps, recent apps, clipboard history, window positions, adjustments and system toggles.
- **Rings for one app only:** Safari, Chrome, Finder, VS Code and Spotify are included. Add your own in Settings.
- **No knob?** Hold the mute key (F10) and use the volume keys to turn.

## Install

For macOS 14 or later, on Apple silicon or Intel.

1. **Download** `Turnstile-….dmg` from the [latest release](../../releases/latest), open it, and drag Turnstile onto the Applications folder.
2. **Open Turnstile** from Applications. macOS says it can't check the app, because it isn't registered with Apple. Click **Done**.
3. **Allow it once:** go to **System Settings → Privacy & Security**, scroll down to "Turnstile was blocked", and click **Open Anyway**.
4. **Switch on Accessibility:** the welcome page takes you to the right setting. Turnstile starts working within a couple of seconds.

To update, quit Turnstile and drag the new version over the old one. Your rings and permission are kept.

If you'd rather not trust a downloaded build, [build it yourself](#build-it-yourself).

## Use

| To | Do this |
|---|---|
| Open the menu | Hold the knob |
| Select | Turn the knob, point the mouse, or use the arrow keys |
| Run | Click the knob or press Return. If you let go within 0.7 seconds, that runs it too |
| Adjust something | Choose it, turn, then click. It also ends by itself after a pause |
| Switch ring | Tab, or Shift-Tab to go back |
| Cancel | Esc, or click the mouse |

While you adjust, a small dial sits beside the pointer. Its outline drains during a pause (10 seconds for Scroll, 4 for the rest), and then the knob is the volume again. Turn faster to scroll further.

To make your own, add a slice in Settings and choose **Turn to adjust**, then **Custom**. Record the keys for each direction, or pick a Shortcut or command.

<img src="docs/dial.png" width="148" alt="The dial while zooming: minus on the left, plus lit up on the right, and an outline showing the time left">

Click the dial icon in the menu bar and choose **Settings** to edit rings. If you can't see the icon, open Turnstile again and the window appears.

<img src="docs/settings.png" width="700" alt="Settings: rings on the left, a live preview and its slices in the middle, options for the selected slice on the right">

## If your knob behaves differently

- **Holding does nothing:** some knobs can't report being held. Turn on **Open with a quick click** in Settings. A click then no longer mutes.
- **You have QMK or VIA:** map the knob's click to **F18**. You can then hold, turn and let go to run. A quick click still mutes.
- **See what your knob sends:** quit Turnstile, then run `/Applications/Turnstile.app/Contents/MacOS/Turnstile --probe` in Terminal. Terminal may need Accessibility access for this.

## Privacy

Turnstile makes no network connections and collects nothing.

- **Accessibility** access lets it see key presses. It acts only on the volume and mute keys, F18, and the menu's own keys while the menu is open. It doesn't record what you type.
- **Clipboard history** holds your last 20 copied texts in memory only, and they're gone when you quit. It skips anything a password manager marks as private. Clear it in Settings, or delete the Clipboard ring to turn it off.
- Your rings are stored in `~/Library/Application Support/Turnstile/config.json`. Slices can run shell commands, so only use config files you trust.

## Known limits

- Key combinations assume a US-style layout, so letters can be wrong on AZERTY or Dvorak.
- Clipboard history is text only.
- Keyboard backlight works only on the Mac's own keyboard.
- Brightness works like the keyboard's brightness keys, so most external displays ignore it.
- It doesn't open at login by itself. Add it in **System Settings → General → Login Items**.
- It has mostly been used on macOS 27 with one QMK keyboard. Older versions and other keyboards should work but are untested.
- While you're typing in a password field, macOS hides key presses from other apps, so Esc and Tab don't reach the menu. Click the mouse to close it.
- Full-screen windows can't be moved.
- Use with several displays is untested. Reports are welcome.

## Build it yourself

You need Xcode or the Command Line Tools with Swift 6.

```bash
./scripts/bundle.sh && open Turnstile.app
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for tests, signing and releases.

## Licence

[MIT](LICENSE)
