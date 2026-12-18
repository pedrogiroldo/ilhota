<p align="center">
  <img src="docs/icon.png" width="160" alt="Ilhota icon">
</p>

<h1 align="center">Ilhota</h1>

<p align="center"><b>English</b> · <a href="README.pt-BR.md">Português</a></p>

<p align="center">
  An island in your Mac's notch: music, calendar, timers and system alerts,<br>
  with animations that feel like Apple made them.
</p>

<p align="center">
  <a href="../../releases/latest"><b>Download the latest version</b></a> ·
  macOS 15 or later · Apple Silicon and Intel · free and open source (GPL-3.0)
</p>

<p align="center">
  <img src="docs/hero.png" alt="Ilhota open, showing the song that is playing">
</p>

> The app's interface is in Portuguese for now.

## What it does

Hover over or click the notch and the island opens. Swipe down to switch pages.

<p align="center"><img src="docs/pages.png" alt="Island pages: Now Playing, Calendar and Timers"></p>

- **Now Playing**: cover art, title, a draggable progress bar and controls for any app
  (Spotify, Music, your browser…). With the notch closed, the cover and a waveform sit on either side.
- **Calendar**: your next events today and tomorrow, with the meeting link. Choose which calendars show up in Settings.
- **Timers**: one click for 1, 5, 10 or 25 minutes.

And when something happens, the island lets you know and then hides again:

<p align="center"><img src="docs/alerts.png" alt="Alerts: new track, volume, charger, event, Focus and headphones connected"></p>

- New track, volume and brightness, charger connected and low battery.
- Event coming up and event starting.
- Focus mode on or off.
- Bluetooth headphones connected, with their battery level.

Everything can be turned on or off in **Settings**, from Ilhota's icon in the menu bar.

## Install

1. Download `Ilhota.dmg` from [Releases](../../releases/latest).
2. Open the file and drag Ilhota into **Applications**.
3. Open Ilhota. It is signed and notarized by Apple, so it opens without warnings.

To have Ilhota open when your Mac starts: Settings → General → **Open at login**.

## Permissions

None are required. Without one of them, only the matching feature stops working.

| Permission | What for |
| --- | --- |
| Calendar | Show your events and alert you about them. |
| Bluetooth | Alert you when headphones connect and show their battery. |
| Accessibility | Hide the macOS volume HUD and show brightness on the island. Ilhota only reads the volume, brightness and media keys. |
| System audio recording | Only if you turn on the waveform with the real sound. The audio is analyzed on the fly and nothing is recorded. |

**Privacy:** Ilhota does not access the internet. Nothing it sees leaves your Mac.

## Build

Requires Xcode (or the Command Line Tools) with Swift 6.

```bash
./build.sh            # builds build/Ilhota.app
./build.sh --install  # copies it to ~/Applications and opens it
```

macOS stores permissions by the app's signature. So that you don't have to grant everything again on each build,
run `./make-cert.sh` once: it creates a local certificate in its own keychain, outside the project, and
`build.sh` starts using it.

To build the signed and notarized DMG (requires an Apple developer account), see the top of
`make-dmg.sh`.

## How it works

- **Music:** macOS only lets MediaRemote (a private framework) answer programs whose identifier starts with
  `com.apple.*`. So the music comes from a small helper, `IlhotaMediaHelper`, signed as
  `com.apple.ilhota.mediahelper`, which talks to the app in JSON.
- **Volume and brightness keys:** a `CGEventTap` that only listens to the special key events.
- **Focus:** there is no public API, so Ilhota follows the `donotdisturbd` messages in the system
  log. It needs an administrator account.
- **Real waveform:** a CoreAudio *process tap* and an FFT into 6 bands.
- **Headphones:** `IOBluetooth`, with undocumented battery properties. Not every headset reports its battery.
- **Brightness:** `DisplayServices` (private). **Battery:** `IOPowerSources`. **Calendar:** EventKit.

Because it uses private APIs, Ilhota will never be on the App Store, and a macOS update may break
some part of it.

## Development

`open -n build/Ilhota.app --args …` accepts:

| Option | Effect |
| --- | --- |
| `--demo` | Sample music and calendar (used for the images in this README) |
| `--pin-expanded [--calendar \| --timers]` | Keeps the island open on a page |
| `--peek track\|volume\|battery\|power\|device\|focus\|event\|timer` | Shows an alert |
| `--settings <section>` | Opens Settings at a section |
| `--log-spectrum` | Prints the waveform levels to the terminal |
| `--ignore-alcove` | Don't hide when Alcove is open |

The icon is drawn in code: `Tools/make-icon.sh` builds `Resources/AppIcon.icns` from `Tools/icon.swift`.

## Credits

Inspired by [Alcove](https://tryalcove.com), by Henrik Ruscon, and by the iPhone's Dynamic Island.
Ilhota is an independent project and is not affiliated with Alcove.

## License

[GPL-3.0](LICENSE). You can use, study, change and redistribute Ilhota; anyone who distributes a modified
version must publish its source code under the same license.
