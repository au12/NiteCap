# Features

## Keys

| Press | Does |
|---|---|
| F5 | One level dimmer |
| F6 | One level brighter |
| ⇧F5 | Off, and back to where it was |

Hold F5 or F6 to keep going. Only the MacBook's own keyboard changes. If you use **Use F1, F2, etc. keys as standard function keys**, press Fn as well.

You can add shortcuts of your own under **Settings, Keys**: any key with ⌘, ⌥ or ⌃, or a function key.

### On screen

![The level at the top right, under the menu bar](screenshots/desktop-overlay-dark.png)

A press shows the level and its name for a moment. It looks like your macOS's own brightness overlay and sits in the same place: a pill at the top right on macOS 27, a panel with a title there on macOS 26, and a square near the bottom on macOS 14 and 15. NiteCap's menu bar icon lights up with it. You can turn it off in Settings.

## Levels

From dark to bright: off, up to ten extra-dim levels, the macOS minimum, then sixteen even steps to full. The purple stretch of the slider is the extra-dim part. With the menu open, ← and → work too.

If you change the brightness in Control Center, NiteCap follows.

## Sleep, restart and inactivity

Your level is saved the moment you choose it. It comes back when the Mac wakes and when NiteCap opens, which it does at login unless you turn that off.

**Turn keyboard backlight off after inactivity** in System Settings works at every level.

## Tune for this Mac

Under **Settings, Extra-dim levels**. It tries three ways of holding a dim level, counts how often the light slips off it, and keeps the best. It takes about two and a half minutes. Do it in a dark room, because macOS turns the backlight off in a bright one. The screen stays on until it's done.

## Updates

![The Updates page](screenshots/desktop-updates-light.png)

NiteCap asks GitHub once a day whether there's a newer version. When there is, the menu and the top of Settings show it with an **Update** button. One click downloads it, installs it and opens NiteCap again, with your level and settings as they were.

You can also check yourself under **Settings, Updates**, or turn the daily check off there. An update is installed only if it's signed by the same developer as the copy you have and notarized by Apple. If anything goes wrong, you keep the version you have.
