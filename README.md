# ToneZero (formerly ToneFit)

> English | [简体中文](README_zh-CN.md)

ToneZero silences iPhone/iPad call-recording disclosure tones with silence generated **from the device's own originals** — same format first, and a same-spec fallback when that codec cannot be rebuilt. It is a GPL-3.0 rework of [AirBeep](https://github.com/LinkPass888/AirBeep), keeping the pairing / tunnel / container-access pipeline while replacing fixed bundled silence with the dynamic approach from [ios-calltone-silence](https://github.com/jiutinglifeng/ios-calltone-silence).

> **Status** — pairing, silencing and normal call recording verified together on a real device. Get the unsigned IPA from [Releases](https://github.com/GeekinGH/ToneZero/releases) or add the [source](#install) in your signing tool.

## Features

- **Dynamic, spec-matched silence.** The app reads the tone on your device, tries to rebuild the same format first, then falls back to a different format with the same container, rate, channels and duration. No one-size-fits-all silence file is written on the normal path.
- **Originals stay recoverable.** Silence is generated from the tone on the device, so its format and length stay compatible with call recording. A backup is optional: save one for one-tap restore, or change the system language once and iOS rebuilds the originals.
- **Waveform-based check.** Check decodes the files and measures the peak level, so silence from another tool or an earlier install is recognized too.
- **Optional backup and restore.** The originals can be copied into the app's Documents directory and written back with one tap. Nothing is blocked when that copy is missing.
- **Siri and Shortcuts.** Say "ToneZero mute", "ToneZero check" or "ToneZero restore". **Silence runs in the background**, so a Shortcut can apply it on a locked screen, when charging, or on a schedule — about four seconds. Check and restore read the tones, so they still need the foreground. See [how to build the Shortcut](docs/SHORTCUTS.md). Inside LiveContainer the app is never registered with iOS, so Siri and Shortcuts cannot see the actions — use the [container links](#inside-livecontainer).
- **Readiness in one line.** The home screen says whether a locked-screen run can work right now — cache ready and how old it is, or the reason it is not.
- **The log, on the phone.** View, copy, share and clear the runtime log inside the app. Saving it to disk stays off by default; exported files are named `tonezero-log-<date>-<time>.txt`.
- **First-run wizard.** A short setup guide walks through environment, pairing and silencing, with an optional check at the end.
- **In-app legal and license notice.** The disclaimer, GPLv3 attribution, repository and source URLs stay with the app even when the IPA is forwarded.

## Requirements

- **iPhone or iPad**; supported range is **iOS/iPadOS 18.0 – 27.2 beta 2**. iOS 27.2 beta 1 (`24B5084k`) and beta 2 (`24B5089g`) are allowed by exact build match. From beta 3 (`24B5099f`) on — including the final `24B119` and 27.2.1 `24B156` — Apple closed the AirTraffic file boundary this app depends on: writes outside Media are silently skipped and a symlink can no longer be staged, so ToneZero refuses every device operation there. Other releases below beta 3 that it has not tested still only show a soft warning you can dismiss for the session.
- **Wi-Fi** and a connected **loopback tunnel (LocalDevVPN)** for every tone operation, not just setup. LocalDevVPN does not work over cellular.
- **Pairing** with the app. On iOS 27+ you can pair on the device (Settings › Developer Mode); otherwise import a pairing file generated with [iloader](https://github.com/nab138/iloader) or [idevice_pair](https://github.com/jkcoxson/idevice_pair).
- An **unsigned IPA** sideloaded with your own certificate (SideStore, LiveContainer, etc.).

## Install

### Add the source (recommended)

Add this URL to the sources list in SideStore, AltStore, Feather or LiveContainer:

```
https://raw.githubusercontent.com/GeekinGH/ToneZero/main/altstore-source.json
```

ToneZero then appears in the signing tool and future releases show up as updates. The source file is rewritten by CI after each release.

### Manual download

1. Download the latest `ToneZero-v*-unsigned.ipa` from [Releases](https://github.com/GeekinGH/ToneZero/releases).
2. Sideload it with your own certificate.
3. Open ToneZero. The bundle ID is `com.tonezero.app`, so it is a separate app from ToneFit (`com.tonefit.app`) and does not inherit old backups or state. The first launch opens a step-by-step setup wizard.

The build is **unsigned** — not notarized and not on the App Store. Your signing tool re-signs it with your certificate.

### Migrating from ToneFit

ToneZero uses a new bundle ID, so iOS treats it as a new app. See [Migrating from ToneFit](USER_GUIDE.md#migrating-from-tonefit) in the User Guide for the one-time hand-off.

## Scheduled and locked-screen silence

Tones that come back after a reboot or a system update can be re-silenced by a Shortcut. Three actions:

```
1  Open App              →  LocalDevVPN
2  Wait                  →  2 seconds
3  Silence announcement  →  ToneZero
```

The one prerequisite is a single unlocked silence run inside the app first — when the line under the status card turns green, the cache exists. Then attach it to a **Time of Day** or **Charger** automation with **Run Immediately**; a locked screen works.

Steps, screenshots and the usual traps: [Shortcuts](docs/SHORTCUTS.md).

### Inside LiveContainer<a id="inside-livecontainer"></a>

A guest inside a container is not registered with iOS, so Siri and Shortcuts cannot see the three actions. Call it with a link instead:

```
livecontainer://livecontainer-launch?bundle-name=com.tonezero.app.app&open-url=dG9uZXplcm86Ly9zaWxlbmNl
livecontainer://livecontainer-launch?bundle-name=com.tonezero.app.app&open-url=dG9uZXplcm86Ly9jaGVjaw%3D%3D
livecontainer://livecontainer-launch?bundle-name=com.tonezero.app.app&open-url=dG9uZXplcm86Ly9yZXN0b3Jl
```

Those are **silence / check / restore**. A link always opens the app, so it only works while unlocked — a locked screen never starts it. A Shortcut holding that URL can still run on charging, and can be added to Siri.

## Limits

- **Only the start and stop tones are silenced.** The periodic reminder during long calls cannot be removed; the practical workaround is to record in segments shorter than four minutes. [Technical detail](TECHNICAL_DESIGN.md#system-volume-vs-user-domain).
- **Reboots and language changes restore the originals.** After a reboot, silence again — from the app or from a Shortcut, since a locked-screen run works. A reboot leaves the cached silence valid, so that reapply is a single write (about four seconds); a **language change or iOS update** invalidates it, and the next locked-screen run refuses until one unlocked run rebuilds it. The first automation after a reboot can also run a few minutes late: iOS defers the trigger until the device is next active. ToneZero detects the restart and says so on the home screen.
- **Newer iOS versions may close the file-access path.** From iOS 27.2 beta 3 onward the path is closed and ToneZero hard-blocks every device operation; on untested earlier releases it only warns and lets you continue for the session.
- **Legal notice.** Removing the disclosure tone means the other party is no longer notified that the call is being recorded. Use only where permitted by law and with the required consent. The same notice is fixed on the app's home screen.

## Learn more

- [Screenshot walkthrough](docs/SCREENSHOTS_GUIDE_zh-CN.md) — the wizard and daily use, screen by screen (Chinese captions).
- [Shortcuts](docs/SHORTCUTS.md) — how to build scheduled / locked-screen silence, and how to confirm it ran.
- [User Guide](USER_GUIDE.md) — install, pairing, daily operations, restore, settings and troubleshooting.
- [Technical Design](TECHNICAL_DESIGN.md) — audio processing, file access, backup strategy, verification, build and release.
- [Releases](https://github.com/GeekinGH/ToneZero/releases) · [AltStore/SideStore source](https://raw.githubusercontent.com/GeekinGH/ToneZero/main/altstore-source.json)

## License and attribution

Derived from [AirBeep](https://github.com/LinkPass888/AirBeep) (GPL-3.0). The original `LICENSE` is preserved. Dynamic on-device, spec-matched silence generation draws on the approach validated by [ios-calltone-silence](https://github.com/jiutinglifeng/ios-calltone-silence). Siri phrases, AppIntents, the `tonezero://` URL scheme and the pairing-code notification are adapted from [AirliftSilence-iOS](https://github.com/YiHoooong/AirliftSilence-iOS) (MIT; full notice in [Vendor/AirliftSilence-iOS/LICENSE](Vendor/AirliftSilence-iOS/LICENSE)). Full credit to AirBeep, AirCard, AirliftSilence and Placard contributors is in [Technical Design](TECHNICAL_DESIGN.md#license-and-attribution) and in **Settings › About & License** inside the app. ToneZero is licensed under GPL-3.0 — see [LICENSE](LICENSE).
