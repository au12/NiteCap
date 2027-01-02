# Changelog

## v0.4.0 — 2027-01-02

Extra-dim levels hold steady by themselves, so there's nothing left to tune. On a real MacBook the light held for 48 minutes without a slip.

### Changed
- **One way to hold a dim level.** NiteCap always uses the one that was called Steady, and it keeps learning how fast your backlight moves. If you had picked another, you're moved over. Your level, shortcuts and what NiteCap has learned stay.
- **Settings open in the middle of the screen.** The window used to sit right under the menu bar, where it looked like part of the menu.

### Removed
- **Tune for this Mac, and the Timed and Hands off methods.** In a full Tune run they slipped 4.5 and 6 times a minute, and Steady not at all.
- **The extra tries at turning the light off after the screen slept.** macOS ignored them, and it turns the light off itself after a few seconds.

## v0.3.2 — 2027-01-02

The menu bar icon now lights up on macOS 27.

### Fixed
- **The menu bar icon didn't light up with the overlay on macOS 27.** That macOS draws the menu bar itself and ignores an app that asks for the highlight, so NiteCap now puts its own behind the icon, made to match the one macOS draws.

## v0.3.1 — 2027-01-01

Tune can finish, and extra-dim levels should slip even less. Both come from the second report from a real MacBook.

### Fixed
- **Tune for this Mac got cut off.** It takes over two minutes, and a screen set to sleep after two ended it. NiteCap now keeps the screen on while it tunes. Tune also no longer counts a slip it caused itself.
- **Extra-dim levels that kept slipping.** When the light slipped high and low in turn, NiteCap learned the wrong speed from it and could get stuck. Across 2,000 simulated keyboards, slips went from 4.1 a minute to 0.3.
- **The light could take a minute to go out after the screen slept.** Version 0.3.0 only fixed this some of the time. NiteCap now checks that the light went out and tries other ways when it didn't. This one still needs confirming on a real MacBook, and a report says which way worked.
- **Changing the hold method while the screen was asleep** could start holding the light again.

## v0.3.0 — 2027-01-01

Extra-dim levels should hold much steadier, holding the keys is reliable, and the overlay now looks like your macOS's own. This release comes from the first report from a real MacBook.

### Added
- **The menu bar icon lights up with the overlay.** As macOS does for brightness and volume.

### Changed
- **The overlay matches your macOS.** On macOS 27 it's a pill at the top right, on macOS 26 a panel with a title there, and on macOS 14 and 15 a square near the bottom. It still names the level: extra dim, macOS minimum or a percentage.
- **Steadier extra-dim levels.** macOS cuts long fades short, so the light drifted about 12 times faster than NiteCap expected and slipped up to once every two seconds. NiteCap now works with the real speed and turns around before the light slips.
- **"Freeze" is now "Hands off".** A true freeze turned out to be impossible. It lets the light drift the slow way and steps in when it slips.

### Fixed
- **Keys that stopped responding.** Pressing F5 before letting go of F6, or the other way around, stopped the key you were holding. Fast presses also no longer pile up, and macOS no longer slows NiteCap down in the background.
- **Changes that took up to 40 seconds.** Going from one extra-dim level to a darker one could crawl, and NiteCap then blamed a bright room.
- **Tune for this Mac stopped with "The light didn't settle".** Same cause.
- **The light stayed on after the screen went to sleep.** Same cause.
- **"macOS didn't accept the key change" when F5 and F6 worked.** NiteCap misread the answer from macOS. For the same reason, quitting didn't always put the two keys back.

## v0.2.1 — 2027-01-01

NiteCap can now update itself. Install this version the usual way, and the ones after it take one click.

### Added
- **One-click updates.** When there's a new version, the menu and Settings show an Update button. It downloads and installs the new version and opens NiteCap again, with your level and settings as they were.
- **A check once a day.** It asks GitHub for the newest version number and nothing else. You can turn it off under Settings, Updates.
- **Only the real thing gets installed.** An update has to be signed by the same developer as your copy and notarized by Apple. If anything goes wrong, you keep the version you have.

## v0.2.0 — 2027-01-01

NiteCap has a new face, as its app icon and in the menu bar.

### Changed
- **New app icon.** A key in a nightcap, with the Option symbol as its sleeping face.
- **New menu bar icon.** The same face and cap take the place of the moon. It turns black or white to match your menu bar.

### Added
- **A note after an update.** The menu shows it once when something you'd look for has changed, like this icon.

## v0.1.0 — 2027-01-01

The first version of NiteCap. Normal levels, keys and memory are ready to use. The extra-dim levels work on a simulated keyboard and now need trying on real MacBooks.

### Added
- **F5 and F6 control the keyboard light again.** One press for one level, hold to keep going, ⇧F5 for off and on. You can add your own shortcuts too.
- **Your level comes back.** After sleep, a restart, or quitting and opening NiteCap. If the keyboard isn't ready right after waking, NiteCap tries again until it is.
- **Up to ten extra-dim levels.** All darker than the lowest level macOS offers.
- **Tune for this Mac.** Measures three ways of holding a dim level and keeps the one that slips least.
- **Check everything, and a one-file report.** They say what's wrong in plain words and leave personal details out.
