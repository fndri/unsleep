<div align="center">

<img src="Unsleep/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="88" alt="">

# Unsleep

Your screen goes dark in the middle of a talk, a recipe or a long build.<br>
**Unsleep keeps it on for an hour, or while the app you need is open. Then it lets go.**

<a href="https://fndri.github.io/unsleep/"><img src="docs/button-try.png" height="56" alt="Try it in your browser"></a>&nbsp;
<a href="https://github.com/fndri/unsleep/releases/latest/download/Unsleep.dmg"><img src="docs/button-download.png" height="56" alt="Download for Mac"></a>

<a href="https://fndri.github.io/unsleep/"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/demo-dark.gif"><img src="docs/demo.gif" width="860" alt="Keep your Mac awake. Only while you need it. Clicking the moon in the menu bar opens Unsleep. Picking 1 hr turns the card orange and shows 1h in the menu bar. Always shows an infinity sign, the power button turns it off, and checking QuickTime Player keeps the screen on while it is open."></picture></a>

<sub>macOS 14 or later · Apple silicon · 2 MB download</sub>

</div>

## What it does

<p align="center">
<img src="docs/card-time.png" width="32%" alt="One hour timer, on until 7:06 PM">
<img src="docs/card-app.png" width="32%" alt="App list with three checked apps">
<img src="docs/card-off.png" width="32%" alt="Dark mode, off because the battery is low">
</p>

- **Pick a time.** 30 minutes, 1 hour, 2 hours or always. Change the times to suit you.
- **Pick an app.** The screen stays on while a checked app is open, and can sleep again when you quit it.
- **Forget about it.** It turns off at 20% battery, or when you close the lid. Both are optional.

**Always know why your screen is on.** The menu bar tells you, without a click.

| <img src="docs/menu-off.png" width="64" alt="Moon"> | <img src="docs/menu-timer.png" width="64" alt="Sun, 1h"> | <img src="docs/menu-always.png" width="64" alt="Sun, infinity sign"> | <img src="docs/menu-app.png" width="64" alt="Window, On"> |
|:-:|:-:|:-:|:-:|
| Off | Time left | Always on | App open |

**Nothing to worry about.** No account, no tracking and no special permissions. It only goes online to check GitHub for updates, and asks before doing that by itself. It is [one Swift file](Unsleep/Unsleep.swift) you can read, plus [Sparkle](https://sparkle-project.org) for updates.

## When it helps

| You are | Do this |
|---|---|
| Giving a talk or sharing your screen | Check your slides or meeting app |
| Waiting for a build, a download or an AI agent | Pick 2 hours |
| Following a recipe or reading sheet music | Pick 1 hour |
| Watching a dashboard | Pick Always |

## Install

Requires macOS 14 or later, on a Mac with Apple silicon.

1. Download `Unsleep.dmg` from the [latest release](https://github.com/fndri/unsleep/releases/latest).
2. Open it and drag **Unsleep** to **Applications**.
3. Open Unsleep, then look for the moon in the menu bar.

> [!IMPORTANT]
> **The first launch needs one extra step.** Unsleep is not notarized by Apple, so macOS blocks it at first. Close the message, go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. The code is all here if you would rather [build it yourself](#build).

## Why not just use `caffeinate`?

You can, and it works well. Unsleep does the same job without the Terminal.

| | Unsleep | `caffeinate` |
|---|---|---|
| Keep the screen on for an hour | One click | `caffeinate -d -t 3600` |
| Keep it on while an app is open | Check the app once | `caffeinate -d -w <pid>`, every time |
| See whether it is on | In the menu bar | Look for the process |
| Turn off on low battery | Yes | No |

## FAQ

<details>
<summary><b>Can I trust an app that is not notarized?</b></summary>
<br>

You do not have to take our word for it. The app is one Swift file you can read, and GitHub Actions builds each release from this repository with [this workflow](.github/workflows/release.yml). You can also [build it yourself](#build). Updates are signed, and Unsleep refuses any that are not.
</details>

<details>
<summary><b>How do I update it?</b></summary>
<br>

Open Settings and click **Check for Updates…**. Unsleep downloads the new version, installs it and opens again. Turn on **Check automatically** to be told when there is one.
</details>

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

The code is one file, [`Unsleep.swift`](Unsleep/Unsleep.swift). Xcode downloads [Sparkle](https://github.com/sparkle-project/Sparkle), the only dependency. Unsleep's self-test runs at every Debug launch.

<details>
<summary>Making a release</summary>
<br>

1. Change **Version** in the Unsleep target, commit and push.
2. Push a matching tag, such as `v1.6`.
3. GitHub Actions builds, tests and packages the app, and makes a draft release. Check it and edit its notes, which the update window shows.
4. Run `./publish.sh v1.6`. It signs the update with the key in your Keychain, then publishes the draft. Do not publish it on GitHub, as checking for updates would then fail for everyone.
</details>

## Contributing

Found a bug or have an idea? [Open an issue](https://github.com/fndri/unsleep/issues). Pull requests are welcome. For anything large, please open an issue first.

If Unsleep kept your screen on when it mattered, a ⭐ helps other people find it.

## License

[MIT](LICENSE). The bundled Space Grotesk font uses the [SIL Open Font License](Unsleep/OFL.txt). Sparkle has [its own licenses](Unsleep/Sparkle-LICENSE.txt).
