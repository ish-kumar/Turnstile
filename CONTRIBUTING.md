# Contributing

Bug reports are most useful with your keyboard model, your macOS version, and the output of:

```bash
/usr/bin/log show --last 10m --info --style compact --predicate 'subsystem == "dev.turnstile.app"'
```

It lists knob events and what Turnstile did with them. It never includes typed text or clipboard contents.

## Working on it

```bash
./scripts/test.sh     # run the tests
./scripts/bundle.sh   # build Turnstile.app
```

To try changes without touching your own rings, point it at another config file:

```bash
open --env TURNSTILE_CONFIG=/tmp/turnstile.json Turnstile.app
```

[CLAUDE.md](CLAUDE.md) explains the design, the rules the code depends on, and quirks of the build. Knob behaviour belongs in `KnobMachine`, with a test that replays the event sequence.

## Keeping the Accessibility permission between builds

macOS ties the permission to the app's signature, and an unsigned build gets a new one every time. To fix that once:

1. Open Keychain Access and choose **Certificate Assistant → Create a Certificate**.
2. Name it `Turnstile Dev`, with type **Code Signing**.

`bundle.sh` then uses it automatically. If the permission is stuck, reset it with `tccutil reset Accessibility dev.turnstile.app`.

## Releasing

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`.
2. Run `./scripts/release.sh`. It tests, builds for Apple silicon and Intel, and writes `dist/Turnstile-<version>.dmg`.
3. Create a GitHub release tagged `v<version>` and attach the disk image.

Always sign releases with the same certificate, and keep a backup of it. With a different one, everyone who updates has to grant Accessibility again.
