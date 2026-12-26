<img src="Unsleep/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="96" alt="">

# Unsleep

A small menu bar app that keeps your Mac's screen awake, for a set time or while the apps you choose are open.

<img src="docs/screenshot.png" width="312" alt="Unsleep keeping the screen on for one hour, with FaceTime and Safari checked in the app list">

- Keep the screen on for 30 minutes, 1 hour, 2 hours or until you turn it off. The times can be changed in Settings.
- Keep the screen on while a checked app is open.
- Turns itself off when the battery is at 20% or less, or when the lid is closed. Both can be switched off.
- Makes no network connections.

## Install

Requires macOS 14 or later, on Apple silicon or Intel.

1. Download `Unsleep.dmg` from [Releases](https://github.com/fndri/unsleep/releases/latest).
2. Open it and drag Unsleep to Applications.
3. Open Unsleep. macOS says it cannot check the app, because it is not notarized by Apple. Close the message.
4. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. This is needed only for the first launch.

Unsleep has no window or Dock icon. Look for the moon in the menu bar.

## Build

Open `Unsleep.xcodeproj` in Xcode 16 or later and press Run. No Apple developer account is needed.

## Release

1. Change **Version** in the Unsleep target, commit and push.
2. Push a matching tag, such as `v1.6`.
3. GitHub Actions builds, tests and packages the app, and makes a draft release. Check it, then publish it.

## License

[MIT](LICENSE). The bundled Space Grotesk font is under the [SIL Open Font License](Unsleep/OFL.txt).
