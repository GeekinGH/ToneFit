# ToneFit

> English | [简体中文](README_zh-CN.md)

Silence the iPhone/iPad call-recording disclosure tones with a silent file
generated **from the device's own originals** — same codec, sample rate,
channels and duration.

ToneFit is a rework of [AirBeep](https://github.com/LinkPass888/AirBeep). It keeps
AirBeep's on-device pairing / tunnel / container-access pipeline, but replaces
the core idea: instead of writing a fixed bundled silence file, it reads the
original tone on your device, detects its exact audio format, generates a
matching silent tone with iOS system audio APIs, and only writes after a SHA-256
safety gate confirms the originals still match the backup.

> **Status: v1.0** — verified on a real device: pairing, silencing and normal
> call recording all work together. The unsigned IPA is published on the
> [Releases page](https://github.com/GeekinGH/ToneFit/releases/tag/v1.0).

---

## Contents

- [Why ToneFit exists](#why-tonefit-exists)
- [ToneFit vs AirBeep](#tonefit-vs-airbeep)
  - [Side-by-side flow](#side-by-side-flow)
  - [Difference table](#difference-table)
  - [Why the format matters](#why-the-format-matters)
- [How it works](#how-it-works)
- [Requirements](#requirements)
- [Install](#install)
- [Usage — step by step](#usage--step-by-step)
  - [Step 0 — Wi-Fi](#step-0--wi-fi)
  - [Step 1 — Start a tone action, which opens Airlift Setup](#step-1--start-a-tone-action-which-opens-airlift-setup)
  - [Step 2 — Connect LocalDevVPN and verify from the app](#step-2--connect-localdevvpn-and-verify-from-the-app)
  - [Step 3 — Back up the originals](#step-3--back-up-the-originals)
  - [Step 4 — Silence the tones](#step-4--silence-the-tones)
  - [Step 5 — Check the result](#step-5--check-the-result)
  - [Step 6 — Restore at any time](#step-6--restore-at-any-time)
  - [Advanced settings](#advanced-settings)
- [Limits and things to know](#limits-and-things-to-know)
- [Troubleshooting](#troubleshooting)
- [Privacy](#privacy)
- [Build from source](#build-from-source)
- [License and attribution](#license-and-attribution)

---

## Why ToneFit exists

AirBeep silences the call-recording tones by writing **pre-built silence files**
shipped inside the app. Those files have a fixed codec, sample rate and length.
That works on the device they were made for, but iOS ships different tone assets
across languages and versions. When the bundled file does not match the tone
actually on the device — for example a PCM file written over an Opus tone, or a
file of the wrong duration — the tone may stop playing *and* call recording may
stop working.

ToneFit removes that mismatch by never shipping a "one size fits all" silence
file for the actual write. It builds the replacement from the original it just
read, so the format and length always fit that device.

## ToneFit vs AirBeep

### Side-by-side flow

```mermaid
flowchart TB
    subgraph A["AirBeep — bundled fixed silence"]
        A1["Read original tone"] --> A2["Ignore its format"]
        A2 --> A3["Take fixed silence file<br/>from app bundle"]
        A3 --> A4["Write fixed file to device"]
        A4 --> A5{"Format matches<br/>this device?"}
        A5 -- Yes --> A6["Tone silent"]
        A5 -- No --> A7["Tone silent, but<br/>recording may break"]
    end

    subgraph T["ToneFit — generated, spec-matched silence"]
        T1["Read original tone"] --> T2["Detect codec / rate /<br/>channels / duration"]
        T2 --> T3["Generate silence with<br/>iOS system audio APIs"]
        T3 --> T4["SHA-256 gate:<br/>original still matches backup?"]
        T4 -- Yes --> T5["Write matching silent tone"]
        T4 -- No --> T6["Refuse to write"]
        T5 --> T7["Tone silent,<br/>recording stays intact"]
    end
```

### Difference table

| | AirBeep | ToneFit |
|---|---|---|
| Silence source | Fixed files in app bundle (`*.caf` / `*.m4a`) | Generated on the device from the original tone |
| Format detection | None | Detects codec, sample rate, channels, duration at runtime |
| Multi-language support | Needs a silence file for each known asset | Automatic — adapts to whatever format the device uses |
| Duration | Fixed by the bundled file | Matched to the original's frame count |
| Write safety | Backup, then write; write proceeds even if backup is incomplete | **SHA-256 gate** — if the current original no longer matches the backup, or the format is unsupported, the write is refused |
| Recognizing "already silent" | Compares against fixed bundled files | Tracks the fingerprint of the silence it generated |
| Call recording | Can stop working when a fixed file does not match | Designed to keep recording intact by preserving the exact format |
| Pairing / tunnel / file access | AirTraffic + Airlift | Same pipeline, retained from AirBeep |
| Backup & restore | Automatic backup, one-tap restore | Same, with incomplete-backup protection |

### Why the format matters

The two tones are not the same kind of audio:

- **Start tone** (`StartDisclosureWithTone.m4a`) — AAC in an M4A container.
- **Stop tone** (`StopDisclosure.caf`) — an Opus-format CAF on current devices.

Writing a PCM CAF over an Opus tone changes the encoding the system expects.
That is the exact failure mode ToneFit is built to avoid: the generated silence
is re-encoded into the same format the original used (Opus CAF or AAC M4A),
with the same number of frames.

## How it works

```mermaid
flowchart LR
    A["Pair iPhone<br/>with the app"] --> B["Connect<br/>LocalDevVPN"]
    B --> C["Read original<br/>disclosure tones"]
    C --> D["Backup originals<br/>to app Documents"]
    D --> E["Detect format<br/>& duration"]
    E --> F["Generate<br/>matching silence"]
    F --> G{"SHA-256 gate"}
    G -- match --> H["Write silence"]
    G -- mismatch --> I["Abort with error"]
    H --> J["Check status"]
    J --> K["Restore from backup<br/>whenever needed"]
```

1. Back up the original tones from the device.
2. Read each original and detect codec / sample rate / channels / duration.
3. Generate a silent file with identical specifications (Opus CAF or AAC M4A).
4. Verify each required original still matches its backup (SHA-256), then write.
5. Restore the originals from backup at any time.

## Requirements

- **iPhone or iPad** on **iOS/iPadOS 18.0 – 27.2 B2**. Newer versions may close
  the underlying file-access path; do not update past the supported range.
- **Wi-Fi** must be on for every device operation, not just for setup.
  LocalDevVPN does not work over cellular, and backing up, silencing,
  restoring and checking the tone status all read or write the tone files
  through that tunnel. The home screen shows a **Wi-Fi Required** banner when
  no Wi-Fi interface is up, before anything is attempted.
- **Pairing** with the app: **always** generate a pairing file on a computer
  with [iloader](https://github.com/nab138/iloader) or
  [idevice_pair](https://github.com/jkcoxson/idevice_pair) and import it.
  iOS 27 offers on-device pairing, but with a sideloaded build the device lists
  ToneFit and then never connects, so no code appears; it stays as an
  experimental entry only.
- **LocalDevVPN** connected (the app links to it in setup).
- An unsigned IPA sideloaded with your own certificate (SideStore,
  LiveContainer, etc.).

## Install

1. Download `ToneFit-v1.1.5-unsigned.ipa` from the
   [v1.1.5 Release](https://github.com/GeekinGH/ToneFit/releases/tag/v1.1.5).
   Direct link:
   `https://github.com/GeekinGH/ToneFit/releases/download/v1.1.5/ToneFit-v1.1.5-unsigned.ipa`
   (`v1.1` and `v1.0` are still available if you need a previous build.)
2. Sideload it with your own certificate (e.g. SideStore / LiveContainer).
3. Open ToneFit. The bundle ID is `com.tonefit.app`, so reinstalling keeps your
   pairing file and backups.

The build is **unsigned** — it is not notarized and is not on the App Store.

## Usage — step by step

The home screen is a status line, two buttons and a link:

| Element | What it is |
|---|---|
| **Status line** | What ToneFit last recorded — *Silenced · confirmed*, *Silenced · not confirmed after a restart*, *Silence is gone*, and so on — with a small **Check** button on the right |
| **Primary button** | **Silence recording tone**, or **Reapply silence** once silence has been applied; becomes **Silence failed — tap to fix** when a check finds the originals back |
| **Second button** | **Back Up Original Tones**, or **Restore original tone** once a backup exists |
| **Change log** | Timestamped list of what happened: applied, restored, restarted, checked |

Use them in this order.

> **Important: there is no Airlift entry in Settings.** Airlift Setup appears on
> the home screen **only after an operation fails because pairing is missing**.
> Connecting to Wi-Fi alone does not show it. The normal way in is to tap
> **Back Up Original Tones** (or another tone action); if the app has no pairing
> record, an **Airlift Setup Required** card appears on the home screen. Tap
> **Open Airlift Setup** there. You can also open it deliberately at any time
> from **Settings (gear icon) › Pairing & Files › Airlift Setup**.

### Step 0 — Wi-Fi

Connect the iPhone to a Wi-Fi network. LocalDevVPN does not work over cellular,
and Airlift Setup itself refuses to continue without Wi-Fi. Wi-Fi alone,
however, does **not** trigger the Airlift card — you still need to start a tone
operation (Step 1).

### Step 1 — Start a tone action, which opens Airlift Setup

On the home screen, tap **Back Up Original Tones**. If the iPhone is not paired
with the app, the operation fails and an **Airlift Setup Required** card appears
on the home screen. Tap **Open Airlift Setup** to continue with pairing.

**Pairing path (recommended): import a pairing file**

On-device PIN pairing is unreliable — on a real device the PIN never appeared
at all (see the note below). Use a computer-generated pairing file instead:

1. On a computer, generate a **pure pairing file** with iloader or
   `idevice_pair` (1.2.0 works).
2. In Airlift Setup, tap **Import pairing file** and pick the file.
3. The app adopts the file into its sandbox and proceeds.

**On-device PIN pairing (experimental, does not currently work)**

It is the secondary button, **Try on-device pairing**, below the import button.
Tap it, the app broadcasts, then open **Settings › Privacy & Security ›
Developer Mode › Pair with ToneFit**; if a handshake starts, the PIN appears
**inside ToneFit**, not in Settings.

> **Real device, iOS 27.0.1, sideloaded: the PIN never appeared.** Ruled out one
> by one: Bonjour advertising is live (visible with `dns-sd`), the port accepts
> connections over IPv4 and IPv6 from the LAN, the dual-stack bind was verified,
> a fresh random host identity changed nothing, turning Developer Mode off and
> on with two reboots changed nothing, and Reset Location & Privacy changed
> nothing. The device lists ToneFit and shows the code prompt, but never opens a
> TCP connection — the host logs no `device connected` at all. That is system
> behaviour, not something the app can fix. **Import a pairing file instead.**

### Step 2 — Connect LocalDevVPN and verify from the app

LocalDevVPN showing "Connected" is **not** the same as ToneFit being able to
use the tunnel. ToneFit verifies the connection by actually reading the
PosterBoard container through the tunnel; only that check turns the app to
"Connected" state.

1. In Airlift Setup, tap **Open LocalDevVPN**, then tap **Connect** there.
2. Return to ToneFit and tap **Check and enter**. The screen shows the Wi-Fi
   and tunnel addresses so you can confirm the tunnel is up.
3. If ToneFit still reports it cannot connect **even though LocalDevVPN shows
   Connected**, **reboot the iPhone** and retry the check — a stale background
   tunnel state is the usual cause. This was observed and resolved on a real
   device after importing a pairing file.
4. When it reads "Airlift Ready", tap **Done**.

### Step 3 — Back up the originals

On the home screen, tap **Back Up Original Tones**. This copies the current
start and stop tones into the app's Documents directory (`AirBeepBackups` —
the name is kept for compatibility with existing backups).

Do this **before** silencing. ToneFit also backs up automatically when you
silence, but an explicit first backup is the safest path.

### Step 4 — Silence the tones

Tap **Silence recording tone**. ToneFit will:

- read the originals,
- detect their exact format and duration,
- generate matching silence,
- verify the originals still match the backup (SHA-256), and
- write the silence.

If the original changed after the backup, or its format cannot be matched
safely, ToneFit **refuses to write** and shows an error — it will not risk
breaking call recording. Keep the app open until the operation finishes.

### Step 5 — Check the result

Tap **Check** in the status card. It reports one of three states:

- the recording tones are silenced,
- the originals are still in place (silence did not take effect), or
- the silence was written but could not be verified automatically on this iOS
  release — in that case, confirm by making a test call.

### What the status line means

It is a record, not a live reading. ToneFit is not a background service: it only
observes while it is open, so the line describes the last thing it knows, always
with a timestamp.

| Line | Meaning |
|---|---|
| *Silenced · confirmed* | Silence was written and read back at that time |
| *Silenced · not confirmed* | Silence was written, but nothing has confirmed it since |
| *Silenced · not confirmed after a restart* | Same, and the device restarted afterwards — the most common way silence disappears |
| *Silence is gone* | A check found the original tones back. Either the device restarted or iOS regenerated them |
| *Original tones* | Nothing is applied, or the originals were restored on purpose |

Only **Check** turns a belief into a confirmation, and it stays manual on
purpose: the read channel is unreliable on some iOS releases, so an automatic
check would either fail on every launch or lock the buttons behind a broken
read. A missing entry in the change log means nothing was observed — not that
nothing happened.

### Step 6 — Restore at any time

Once a backup exists, the second button becomes **Restore original tone**. Tap
it to write the originals back.

If the backups were ever lost, changing the system language once
(Settings › General › Language & Region) makes iOS regenerate the original
tones; reopen ToneFit afterwards.

### Advanced settings

**Settings (gear icon) › Advanced Settings** lets you set a custom **Device IP** for the
loopback connection (default `10.7.0.1`) and inspect live network interfaces.
Use it only if your LocalDevVPN uses a different device IP. **Settings (gear icon) › Runtime
Log › Export Log** shares the pairing / tunnel / file-operation log for
troubleshooting.

## Limits and things to know

- **Start and stop tones only.** The periodic tone played during a very long
  recording lives on the read-only system volume and cannot be replaced.
- **Equal-length silence.** The generated silence matches the original's
  duration, so the app never writes a shorter or longer file.
- **Changing the system language restores the originals.** iOS regenerates the
  disclosure tones when the language changes.
- **Do not update iOS past the supported range.** Newer versions may close the
  file-access path.
- **Legal notice.** Removing the disclosure tone means the other party is no
  longer notified that the call is being recorded. Many jurisdictions require
  all parties to be informed. Use only where permitted by law and with the
  required consent.

## Troubleshooting

| Symptom | What to do |
|---|---|
| "Waiting for pairing…" with no PIN | Do not wait. On a sideloaded iOS 27 build the system lists ToneFit but never connects, so the PIN never appears; advertising, the port, dual-stack, a fresh identity, a Developer Mode reset and Reset Location & Privacy were all verified as not the cause. Import a computer-generated pairing file instead. |
| "Wi-Fi Required" banner, or operations failing with a note that no Wi-Fi was detected | Connect to Wi-Fi. The tone files are reached through the LocalDevVPN tunnel, which cannot run over cellular, so backup, silence, restore and check all fail without it. The banner clears by itself once Wi-Fi is up (return to the app, or reopen it). |
| Cannot find Airlift Setup in Settings | It is not in system Settings. It lives in the app: as a home-screen card after a tone operation fails for lack of pairing, or under **Settings (gear icon) › Pairing & Files › Airlift Setup**. |
| LocalDevVPN shows Connected but ToneFit reports it cannot connect | In Airlift Setup tap **Check and enter** — ToneFit verifies the tunnel by reading a container, not by LocalDevVPN's own status. If it still fails, **reboot the iPhone** and retry. If the tunnel address is on an unexpected subnet, set the correct Device IP in **Advanced Settings**. |
| "Refusing to write: … does not match its backup" | The original changed after backup. Restore the originals, then back up again. |
| Tone status says "unverifiable" | This iOS release does not reliably support read-back. Make a test call to confirm, and check that call recording still works. |
| Lost backups | Change the system language once to regenerate the originals, then back up again. |

## Privacy

This repository contains no personal data, device identifiers, device models,
real names or local file paths. Diagnostic output is device-agnostic. The
Airlift static library is built from upstream source in CI and is not committed.
The bundled legacy silence files are retained only as a fallback when an
original tone cannot be read; they are not used for the normal write path.

## Build from source

The GitHub Actions workflow builds an unsigned IPA from source:

- The Airlift static library is compiled from upstream source in CI (not
  committed, to avoid a ~128 MB binary in the repository).
- `xcodebuild archive` runs with code signing disabled.
- The IPA is packaged, uploaded as an artifact and published to Releases.

Run the **Release unsigned IPA** workflow in this repository to produce a new
build.

## License and attribution

Derived from [AirBeep](https://github.com/LinkPass888/AirBeep) (GPL-3.0). The
original `LICENSE` is preserved. Credit to the AirBeep, AirCard, AirliftSilence
and Placard contributors for the pairing, tunnel, sandbox file-access work and
the original disclosure-tone research.

ToneFit's change is dynamic, spec-matched silence generation plus a backup hash
safety gate. Licensed under GPL-3.0 — see [LICENSE](LICENSE).
