<div align="center">

<img src="Unsleep/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="112" alt="">

# Unsleep

**Keep your Mac's screen awake, from the menu bar.**<br>
For an hour, or for as long as the app you need is open.

![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-1E1E1E)
![Built with SwiftUI](https://img.shields.io/badge/SwiftUI-native-FF7A29)
[![MIT license](https://img.shields.io/badge/license-MIT-1E1E1E)](LICENSE)

[**Try it in your browser**](https://fndri.github.io/unsleep/) · [**Download**](https://github.com/fndri/unsleep/releases/latest) · [Features](#features) · [Install](#install) · [FAQ](#faq)

<a href="https://fndri.github.io/unsleep/"><img src="docs/demo.gif" width="720" alt="Clicking the moon in the menu bar opens Unsleep. Picking 1 hr turns the card orange and shows 1h in the menu bar. Always shows an infinity sign, the power button turns it off, and checking QuickTime Player keeps the screen on while it is open."></a>

**[▶ Click to try it yourself](https://fndri.github.io/unsleep/)**, no install needed

</div>

## Why

Your screen goes dark in the middle of a talk, a recipe or a long build. So you change the sleep setting, and then forget to change it back.

Unsleep keeps the screen on only while you need it, shows you that it is on, and turns itself off again.

## Features

- **Pick a time.** 30 minutes, 1 hour, 2 hours or always. Change the times to suit you.
- **Pick an app.** The screen stays on while a checked app is open, and can sleep again when you quit it.
- **See it at a glance.** The menu bar shows what is keeping the screen on.
- **Safe for your battery.** Turns off at 20% battery, or when you close the lid. Both are optional.
- **Private.** No account, no tracking, no network connections and no special permissions.
- **Small and native.** Swift and SwiftUI, no dependencies, under 1 MB to download.

### In the menu bar

| | Meaning |
|:-:|---|
| <img src="docs/menu-off.png" width="64" alt="Moon"> | Off. The screen can sleep. |
| <img src="docs/menu-timer.png" width="64" alt="Sun, 1h"> | On for the time shown. |
| <img src="docs/menu-always.png" width="64" alt="Sun, infinity sign"> | On until you turn it off. |
| <img src="docs/menu-app.png" width="64" alt="Window, On"> | On while a checked app is open. |

### Light and dark

<img src="docs/themes.png" width="720" alt="Unsleep in light mode with a two hour timer, and in dark mode while QuickTime Player is open">

## Install

Requires macOS 14 or later, on Apple silicon or Intel.

1. Download `Unsleep.dmg` from the [latest release](https://github.com/fndri/unsleep/releases/latest).
2. Open it and drag **Unsleep** to **Applications**.
3. Open Unsleep, then look for the moon in the menu bar.

> [!IMPORTANT]
> **The first launch needs one extra step.** Unsleep is not notarized by Apple, so macOS blocks it at first. Close the message, go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. The code is all here if you would rather [build it yourself](#build).

## Compared with `caffeinate`

macOS already has a command for this. Unsleep does the same job without the Terminal.

| | Unsleep | `caffeinate` |
|---|---|---|
| Keep the screen on for an hour | One click | `caffeinate -d -t 3600` |
| Keep it on while an app is open | Check the app once | `caffeinate -d -w <pid>`, every time |
| See whether it is on | In the menu bar | Look for the process |
| Turn off on low battery | Yes | No |

## FAQ

<details>
<summary><b>Does it keep the Mac awake with the lid closed?</b></summary>
<br>

No. Closing the lid turns Unsleep off, and the Mac sleeps as usual. If you use an external display with the lid closed, switch off **When the lid is closed** in Settings.
</details>

<details>
<summary><b>Does it change my system settings?</b></summary>
<br>

No. It asks macOS to stay awake while it is on, and macOS drops the request when Unsleep turns off or quits. The only system setting it can change is **Open at login**, if you turn it on.
</details>

<details>
<summary><b>How do I remove an app from the list?</b></summary>
<br>

Right-click it and choose **Remove**, or use the Apps tab in Settings.
</details>

<details>
<summary><b>How do I uninstall it?</b></summary>
<br>

Turn off **Open at login** if you use it, quit Unsleep and move it to the Trash.
</details>

## Build

Open `Unsleep.xcodeproj` in Xcode 16 or later and press Run. You do not need an Apple developer account.

The whole app is one file, [`Unsleep.swift`](Unsleep/Unsleep.swift). Its self-test runs at every Debug launch.

<details>
<summary>Making a release</summary>
<br>

1. Change **Version** in the Unsleep target, commit and push.
2. Push a matching tag, such as `v1.6`.
3. GitHub Actions builds, tests and packages the app, and makes a draft release. Check it, then publish it.
</details>

## Contributing

Found a bug or have an idea? [Open an issue](https://github.com/fndri/unsleep/issues). Pull requests are welcome. For anything large, please open an issue first.

If Unsleep saved your screen, a ⭐ helps other people find it.

## License

[MIT](LICENSE). The bundled Space Grotesk font uses the [SIL Open Font License](Unsleep/OFL.txt).
