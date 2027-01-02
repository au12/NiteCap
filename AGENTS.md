# NiteCap: rules for this repo

**One goal:** the keyboard backlight does what you last told it, with one key press, down to levels macOS won't go to.

Out of scope: display brightness, external keyboards' lights, colors and effects, Intel Macs.

## Settled

- The level is saved as what it is (`Rung`), not as a slider position, and written at once. It comes back at launch, login, wake and after any error.
- F5 and F6 work by turning their media keys into F18 and F19 with `hidutil`, on the built-in keyboard only, then registering those as Carbon hot keys. That needs no Accessibility permission. Other key changes are kept; quitting puts everything back.
- Normal levels are left to macOS. NiteCap only holds the light itself below the macOS minimum.
- There's one way to hold a dim level: turn the fade around before the light leaves its step, and learn the speed from slips. A full Tune run on the Mac16,1 had it at 0 slips a minute against 4.5 and 6 for the two others, and it held for 48 minutes without one. The others and Tune are gone.
- The settings window opens in the middle of the screen. Under the menu bar it looked like part of the menu.
- No Liquid Glass: CI builds with the macOS 15 SDK on purpose.
- The logo is a keycap in a nightcap with the Option symbol as its face: closed eyes, nose, crooked mouth. Flat colors. The menu bar has the face and cap alone, as a template image. `MenuIcon.swift` and `Resources/menu-icon.svg` hold the same shapes; change both.
- One-click updates (`Updater.swift`): a new version has to be newer, signed by the running app's own team, and notarized, in that order of trust. Every release carries `NiteCap-X.Y.Z-mac.zip` for it. `scripts/test-update.sh` does a whole update in CI and checks that a fake is refused.
- The overlay follows the macOS version (`OverlayStyle`): a pill on 27 and later, a titled panel on 26, a square on 14 and 15, each where that macOS shows its own brightness. All are frosted, not Liquid Glass, and all show the level's name ("Extra dim 4 of 10", "macOS minimum", "50%"): Adam wants the wording kept.
- The menu bar icon lights up with the overlay. macOS 27 ignores `highlight`, so there `MenuCapsule` goes behind the icon; earlier versions use `highlight`. CI builds on macOS 15: after any change to the menu bar or the overlay, start `macos27.yml` by hand and look at its pictures. GitHub sometimes drops its job after 15 minutes; rerun it.
- Not for the App Store: it needs CoreBrightness, which is private.

## Layout

- `Sources/NiteCapCore`: Foundation only. Engine, holding, settings, report. `swift test` runs it on Linux against `SimulatedKeyboard`.
- `Sources/KeyboardBridge`: the only place that touches CoreBrightness and the I/O Registry. Every private call is checked before use.
- `Sources/NiteCapApp`: the Mac app. Only CI compiles it. `--demo` runs it on a made-up keyboard, `--check` says whether macOS still has the calls it needs.

## What real hardware does

From a report by a Mac16,1 on macOS 27.2.1. `SimulatedKeyboard` does all of it.

- The macOS minimum (0.022) is step 58 of 960; the light moves in a straight line between steps.
- A fade's length is kept in 16 bits of milliseconds (500,000 acts as 41,248). Never ask for more than 65,535.
- A fade to the value last sent is ignored. `BacklightEngine.send` turns around first.
- "Suppressed" is also true whenever the light was sent to 0, so it means a bright room only when the light is out.
- With the screen asleep, macOS ignores commands to turn up, so "off" is ignored too when the last command was already a fade to off. That's fine: macOS cuts the light itself after a few seconds, lid included (Adam, 27.2.1). The hardware step goes on fading slowly then and isn't what the light does. Don't try to fix it.
- The built-in keyboard is several HID services, and `hidutil` prints a list for each.

## Rules

- The engine has no clock and no threads; time is passed in. Keep it that way, or the tests mean nothing.
- Anything that can be refused (every `set`) is checked and retried. Never swallow an error.
- What a real keyboard does is known only from a report. When one disagrees with `SimulatedKeyboard`, teach the simulator first, then fix the engine.

## Releasing

Bump `VERSION` and add the `## vX.Y.Z — date` section to `CHANGELOG.md` in one commit on `main`. CI makes the tag and the release.
