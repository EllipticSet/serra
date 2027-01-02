<div align="center">

<img src="docs/images/icon.png" alt="Serra icon" width="120">

<h1>Serra</h1>

<p><strong>A native iPhone remote for rooted LG webOS TVs running Glasshouse.</strong></p>

<p>
  <a href="https://github.com/EllipticSet/serra/actions/workflows/build-ipa.yml"><img src="https://github.com/EllipticSet/serra/actions/workflows/build-ipa.yml/badge.svg?branch=main" alt="Build IPA"></a>
  <a href="https://github.com/EllipticSet/serra/releases/latest"><img src="https://img.shields.io/github/v/release/EllipticSet/serra?label=release&amp;color=blue" alt="Latest GitHub release"></a>
  <img src="https://img.shields.io/badge/iOS-26%2B-black?logo=apple" alt="iOS requirement: 26+">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/EllipticSet/serra?color=green" alt="License: Apache 2.0"></a>
</p>

</div>

Control your LG TV from your iPhone over your home network: use the remote, open apps, adjust picture and sound, check the TV's status and look after its privacy and OLED panel. No account and no cloud.

Serra is a native alternative to the web dashboard of [Glasshouse](https://github.com/rorygallagher2024/glasshouse), which must already be installed on the TV.

The name is a nod to it: *serra* is Italian for "greenhouse", which is what a glasshouse is.

> [!NOTE]
> **Serra wouldn't exist without [Glasshouse](https://github.com/rorygallagher2024/glasshouse)**, the open source project by Rory Gallagher and its contributors that does the real work on the TV. If you like Serra, give Glasshouse a star first.

> This is an independent project, not affiliated with LG Electronics or the Glasshouse project.

<p align="center">
  <img src="docs/screenshots/framed/iphone-18-pro/01-remote.png" alt="Remote on iPhone 18 Pro" width="250">
  <img src="docs/screenshots/framed/iphone-18-pro/02-apps.png" alt="Apps on iPhone 18 Pro" width="250">
  <img src="docs/screenshots/framed/iphone-18-pro/04-status.png" alt="Status on iPhone 18 Pro" width="250">
</p>

## Features

- **Remote**: arrows or a touchpad, volume, channels, playback, numbers and color keys, inputs, power, and a keyboard to type on the TV
- **Apps**: open apps and inputs, search them, arrange them as on Glasshouse Home, and close the apps kept in memory
- **Adjust**: OLED light, picture mode, energy saving, volume, sound output, sleep timer and LG's detailed settings
- **Status**: temperature, processor, memory, Wi-Fi, signal and OLED panel hours
- **Charts and History**: the TV's performance over time, how long each app and input was watched, and its latest activity
- **Channels**: search the channels and radio stations Glasshouse lists and open one on the TV, with its PIN if it's locked
- **Inputs**: rename, hide and reorder them, give them an icon or a picture, and see each HDMI port's signal
- **System**: what the TV does in standby, switching it off when nobody uses it, and screen time limits
- **Ambient Light**: Hue Sync and PicCap, on a TV that has one of them
- **Privacy**: see what is still on, turn it off, and block LG's ad and tracking servers
- **OLED Care**: screen shift, logo dimming and the Pixel Refresher
- **Screen saver and updates**: choose the TV's screen saver, see when a new version of Glasshouse is out and install it from the app
- **Several TVs**: find them on your network and switch between them
- **Widget**: a small remote on the Home Screen, with power, volume and mute, and arrows in the medium size
- **App lock**: optional, with Face ID, Touch ID or your iPhone's passcode
- **iPhone Duo**: opened, the remote sits beside the TV’s inputs and apps, lists sit beside their pages, the tabs move to a column on the left, and everything stays clear of the fold
- **App updates**: optionally, a notification and a badge on the icon when a new version of Serra is released
- **Demo TV**: try the app without a TV

<p align="center">
  <img src="docs/screenshots/framed/iphone-duo-open/01-remote.png" alt="Remote on an open iPhone Duo, beside the inputs and apps" width="520">
  <img src="docs/screenshots/framed/iphone-duo-closed/01-remote.png" alt="Remote on a closed iPhone Duo" width="271">
</p>

IPTV's sources, guide and recordings, Home Assistant, button remapping and the other specialist features open in Glasshouse's own web dashboard, inside the app.

<details>
<summary>More screenshots</summary>

**iPhone 18 Pro**

<p align="center">
  <img src="docs/screenshots/framed/iphone-18-pro/03-adjust.png" alt="Adjust on iPhone 18 Pro" width="250">
  <img src="docs/screenshots/framed/iphone-18-pro/05-more.png" alt="More on iPhone 18 Pro" width="250">
</p>

**iPhone Duo, open**

<p align="center">
  <img src="docs/screenshots/framed/iphone-duo-open/02-apps.png" alt="Apps on an open iPhone Duo" width="390">
  <img src="docs/screenshots/framed/iphone-duo-open/03-adjust.png" alt="Adjust on an open iPhone Duo" width="390">
  <img src="docs/screenshots/framed/iphone-duo-open/04-status.png" alt="Status, beside the charts on an open iPhone Duo" width="390">
  <img src="docs/screenshots/framed/iphone-duo-open/05-more.png" alt="More on an open iPhone Duo" width="390">
</p>

**iPhone Duo, closed**

<p align="center">
  <img src="docs/screenshots/framed/iphone-duo-closed/02-apps.png" alt="Apps on a closed iPhone Duo" width="190">
  <img src="docs/screenshots/framed/iphone-duo-closed/03-adjust.png" alt="Adjust on a closed iPhone Duo" width="190">
  <img src="docs/screenshots/framed/iphone-duo-closed/04-status.png" alt="Status on a closed iPhone Duo" width="190">
  <img src="docs/screenshots/framed/iphone-duo-closed/05-more.png" alt="More on a closed iPhone Duo" width="190">
</p>

</details>

## Requirements

| Requirement | Supported configuration |
| --- | --- |
| iPhone | iOS 26 or later |
| TV | Rooted LG webOS TV with [Glasshouse](https://rorygallagher2024.github.io/glasshouse/install/) installed and running |
| Network | iPhone and TV on the same local network |

Tested on an LG OLED B4. What you see depends on your TV: Serra shows only the settings Glasshouse reports for it.

## Installation

There are two ways to get the app on your iPhone. Both are free and need only an Apple ID.

| | Sideload the IPA | Build with Xcode |
| --- | --- | --- |
| You need | A Mac or Windows PC and a sideloading tool | A Mac with Xcode 27.1 or later |
| Best for | Using the app | Changing the code |
| Updates | Download the new IPA from Releases | `git pull` and run again |

### Option 1: Sideload the IPA

Every update pushed to `main` is built automatically and published in [Releases](https://github.com/EllipticSet/serra/releases).

1. Download **[Serra.ipa](https://github.com/EllipticSet/serra/releases/latest/download/Serra.ipa)** from the latest release.
2. Install it with one of the tools below. The IPA is unsigned: the tool signs it with your Apple ID during installation.
3. On the iPhone, enable **Settings → Privacy & Security → Developer Mode** if asked, and restart.
4. If iOS reports an untrusted developer, open **Settings → General → VPN & Device Management**, select your Apple ID and choose **Trust**.

<details>
<summary><strong>Sideloadly</strong> (macOS and Windows, via USB)</summary>

1. Install [Sideloadly](https://sideloadly.io) and connect the iPhone with a cable.
2. Drag `Serra.ipa` onto the Sideloadly window.
3. Enter your Apple ID and select **Start**.

</details>

<details>
<summary><strong>AltStore</strong> (macOS and Windows)</summary>

1. Install AltServer on your computer and AltStore on the iPhone by following the [AltStore guide](https://faq.altstore.io).
2. Open `Serra.ipa` on the iPhone (for example from the Files app) and share it to AltStore, or select **+** in **My Apps** and choose the file.
3. Keep AltServer running on the same network so AltStore can refresh the app.

</details>

<details>
<summary><strong>SideStore</strong> (on-device, after a one-time setup)</summary>

1. Set up SideStore with the [SideStore guide](https://docs.sidestore.io).
2. In SideStore, select **+** in **My Apps** and choose `Serra.ipa`.

</details>

> [!NOTE]
> With a free Apple ID, sideloaded apps must be refreshed every 7 days and up to 3 apps can be installed at the same time. AltStore and SideStore can refresh them automatically. A paid Apple Developer account extends this to one year.

To verify a download, compare its checksum with the `Serra.ipa.sha256` file in the same release:

```bash
shasum -a 256 Serra.ipa
```

### Option 2: Build with Xcode

1. Clone the repository:

   ```bash
   git clone https://github.com/EllipticSet/serra.git
   ```

2. Open `Serra.xcodeproj` in Xcode 27.1 or later.
3. Select the **Serra** target, open **Signing & Capabilities** and choose your own team. Do the same for the **Serra Widget Extension** target. If the bundle identifier is already taken, change it to something unique in both, keeping `.widget-extension` at the end of the widget’s.
4. Select your iPhone or a simulator and run the **Serra** scheme.

The app has no third-party dependencies.

## Connecting to your TV

1. Open Serra and choose **Add Your TV**. Allow access to the local network when iOS asks.
2. Pick your TV from the list. If it doesn't appear, type its IP address or paste the link of its web dashboard.
3. If the TV is locked, enter the dashboard's password or the `token` from its `config.json`.

To look around first, choose **Try Without a TV**.

### Good to know

- Serra can switch on a TV in standby that is still on the network, but not one that is fully off.
- The widget controls the TV you last used in Serra. If the TV asks for a password, its keys open the app instead. App lock protects only the app: the widget works without unlocking it.
- Some sideloading tools ask whether to keep app extensions: keep them, or the widget won’t be there.
- With an older version of Glasshouse that doesn't offer one of these pages, its web dashboard's page opens instead.
- The order of the inputs and apps, and which ones are hidden, are Glasshouse's own, shared with Glasshouse Home.
- The touchpad appears only when the pointer is available in Glasshouse.
- The automatic search looks for Glasshouse on port 8080, among the 254 addresses closest to your iPhone's. For any other setup, type the address.

## Versioning

The app version comes from `MARKETING_VERSION` in the Xcode project. Each automatic build adds a build number, so releases are tagged `v<version>-build.<number>`, for example `v1.0-build.4`. The build number is also the app's `CFBundleVersion`, so a newer IPA always installs over an older one. A build from the source has build number 0: it hears only of releases with a higher version, not of new builds of its own.

What changed in each version is in the [changelog](CHANGELOG.md). Changes that touch only documentation don't produce a new build.

## Development

### Project layout

| Path | Contents |
| --- | --- |
| `App/Models` | Saved TVs, the live state of the TV in use and JSON handling |
| `App/Services` | Glasshouse's HTTP API, network search, touchpad, keychain, app lock, app updates and demo TV |
| `App/Views` | One view for each tab and for the pages they open, plus adding a TV, connection, lock and web dashboard |
| `Shared` | What the app and the widget share: its keys and what it shows |
| `Widget Extension` | The Home Screen widget |
| `Localization` | Draft Italian translation, not in the app yet |

### Testing without a TV

The demo TV in `App/Services/DemoTV.swift` answers the same requests as Glasshouse and remembers changes until the app closes. Its locked channel opens with the PIN 1234. The web dashboard needs a real TV.

### Automatic builds

[`.github/workflows/build-ipa.yml`](.github/workflows/build-ipa.yml) builds the app without code signing on the author's own Mac, a self-hosted runner labeled `serra` that is connected only for that build (the iPhone Duo layouts use iOS 27.1 APIs, so it needs Xcode 27.1 or later), packages `Payload/Serra.app` into `Serra.ipa` and publishes it with its SHA-256 checksum as a new release. The release notes come from the version's section in `CHANGELOG.md`. The `DEFAULT_RUNNER` repository variable, set to `self-hosted`, makes that Mac the default; without it, builds use GitHub's `xcode-27` runner. The workflow can also be started manually from the **Actions** tab, where you can choose either one. Only runs on `main` publish a release: on any other branch, a manual run just checks that the app builds.

## How it was made

Serra was developed with AI, through [Bitrig](https://bitrig.com), under the strict instructions and constant supervision of its author, [EllipticSet](https://github.com/EllipticSet). The rules the work follows are in the [development guidelines](docs/GUIDELINES.md).

## Privacy

Serra doesn't collect any data and talks only to your TV. The one exception is optional: with **More → Settings → Check for Updates** on, or when you choose **Check Now**, it asks GitHub for its own latest release. Tokens and sign-in keys stay in the iPhone's keychain, and neither the dashboard's password nor the PIN of locked channels is saved.

The connection to Glasshouse is plain HTTP, as with its web dashboard, so use Serra on a network you trust. Glasshouse updates are checked by the TV, which contacts GitHub: when you ask, and every hour while Serra is open if its automatic check is on.

## Support

Report problems or suggest changes in [Issues](https://github.com/EllipticSet/serra/issues). Include the app version, your iOS version, your TV model and its webOS and Glasshouse versions. Remove private information, such as IP addresses, tokens or passwords, before posting.

For problems with Glasshouse itself, see its [documentation](https://rorygallagher2024.github.io/glasshouse/).

## Acknowledgements

Serra wouldn't exist without [Glasshouse](https://github.com/rorygallagher2024/glasshouse) by Rory Gallagher, released under the MIT License. Many thanks to its contributors and to the webOS Homebrew community.

<details>
<summary>Disclaimer</summary>

Serra is an independent app. It isn't affiliated with, sponsored by, or approved by LG Electronics or the Glasshouse project. webOS is a trademark of its respective owners. Use at your own risk.

</details>

## License

Released under the [Apache License 2.0](LICENSE).
