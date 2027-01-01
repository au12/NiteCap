<p align="center"><img src="docs/icon.png" width="128" alt="NiteCap icon: a key in a nightcap, with the Option symbol as its sleeping face"></p>
<h1 align="center">NiteCap</h1>
<p align="center">Brings back the keyboard brightness keys on modern MacBooks,<br>and goes darker than macOS allows.</p>

<p align="center"><img src="docs/screenshots/desktop-menu-dark.png" width="330" alt="NiteCap's menu: a brightness slider with a stretch for the extra-dim levels"></p>

> **New, and early.** If yours flickers, run [Tune](docs/features.md#tune-for-this-mac) and [send a report](docs/troubleshooting.md).

## What it does

- **One-press keys.** F5 dims, F6 brightens, ⇧F5 turns the light off and on. Hold a key to keep going. [More](docs/features.md#keys)
- **Remembers.** Your level comes back after sleep, a restart or an update.
- **Extra-dim levels.** Up to ten levels darker than the macOS minimum. [How that works](docs/how-it-works.md)
- **Tunes itself to your Mac.** It measures three ways of holding a dim level and keeps the steadiest.
- **Updates in one click.** Settings tells you when there's a new version. [More](docs/features.md#updates)
- **Stays out of the way.** A menu bar icon. No account, nothing collected. The only thing it does online is ask GitHub for the newest version, and you can turn that off.

## Install

You need an Apple silicon MacBook with macOS 14 or later.

Download **NiteCap.pkg** from the [newest release](https://github.com/au12/NiteCap/releases/latest) and open it, or:

```
curl -fsSL https://raw.githubusercontent.com/au12/NiteCap/main/get.sh | bash
```

To remove it, run [`uninstall.sh`](uninstall.sh).

## Screenshots

| Settings | Keys | Extra-dim levels |
|---|---|---|
| ![Settings](docs/screenshots/desktop-main-light.png) | ![Keys](docs/screenshots/desktop-keys-light.png) | ![Extra-dim levels](docs/screenshots/desktop-dimming-light.png) |

## Good to know

- F5 and F6 stop being Dictation and Do Not Disturb while NiteCap runs. Quitting puts them back, or turn it off in Settings.
- The darkest levels may pulse slightly. They aren't levels the hardware offers, so NiteCap has to hold the light there.
- Apple has no public way to control this light, so a macOS update could break NiteCap until it's updated.
- NiteCap turns off automatic keyboard brightness while it runs, or macOS would override your level. Quitting turns it back on.

## More

[Features](docs/features.md) · [How it works](docs/how-it-works.md) · [Troubleshooting](docs/troubleshooting.md) · [Development](docs/development.md) · [Changelog](CHANGELOG.md) · [Roadmap](ROADMAP.md)

## Credits

[mac-brightnessctl](https://github.com/rakalex/mac-brightnessctl) and [KBPulse](https://github.com/EthanRDoesMC/KBPulse) showed which CoreBrightness calls control the keyboard. [MIT license](LICENSE).
