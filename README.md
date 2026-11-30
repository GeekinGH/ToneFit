# ToneZero (formerly ToneFit)

> English | [简体中文](README_zh-CN.md)

> This project was renamed from ToneFit. If you are looking for the old name
> ToneFit or the bundle ID `com.tonefit.app`, this is the same project at
> version 2.0.0.

Silence the iPhone/iPad call-recording disclosure tones with a silent file
generated **from the device's own originals** — same codec, sample rate,
channels and duration.

ToneZero is a rework of [AirBeep](https://github.com/LinkPass888/AirBeep). It keeps
AirBeep's on-device pairing / tunnel / container-access pipeline and replaces the
core with three ideas:

- **Dynamic, spec-matched silence.** It reads the tone actually on your device,
  detects its real format, and generates a silent tone with the same codec, sample
  rate, channels and frame count through iOS system audio APIs. A bundled fixed
  file is never written.
- **A backup-and-spec safety gate.** Before writing, ToneZero compares each
  original with its backup. Identical bytes pass immediately; if the bytes differ
  it checks the decoded waveform and the audio spec instead, so a rewritten
  container timestamp does not block the write. Only a genuine spec mismatch
  stops it, and that asks you what to do. Backups still keep only files with an
  audible waveform, so a silent file is never filed as an "original".
- **Silence judged by waveform.** Check decodes the file on the device and
  measures its peak level: at or below −60 dBFS it is silent. Nothing is compared
  byte-for-byte with a file ToneZero wrote, so silence from another tool or an
  earlier install is recognized too.

> **Status: v2.0.0** — pairing, silencing and normal call recording verified
> together on a real device. The unsigned IPA is published on the
> [Releases page](https://github.com/GeekinGH/ToneZero/releases), or add the
> [source](#install) in your signing tool and update from there. The legal
> notice, attribution, repository/source addresses and log toggle are also
> shown inside the app, so a forwarded IPA still carries them.

---

## Contents

- [Why ToneZero exists](#why-tonezero-exists)
- [ToneZero vs AirBeep](#tonezero-vs-airbeep)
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
  - [Loopback settings](#loopback-settings)
- [Limits and things to know](#limits-and-things-to-know)
- [Troubleshooting](#troubleshooting)
- [Privacy](#privacy)
- [Build from source](#build-from-source)
- [License and attribution](#license-and-attribution)

---

## Why ToneZero exists

ToneZero began with a recording that never arrived. AirBeep reported success; on
a test call the tone at the start of the call really was gone, but when that
tone finished **the recording stopped too, and no recording file was produced**.
The silence had been written — it simply did not match the phone's original
tone. A difference in codec or duration broke the disclosure-tone sequence the
system expects, and recording ended with it.

AirBeep silences the call-recording tones by writing **pre-built silence files**
shipped inside the app. Those files have a fixed codec, sample rate and length.
That works on the device they were made for, but iOS ships different tone assets
across languages and versions. Writing a PCM file over an Opus tone, or a file
of the wrong duration, triggers exactly that failure: *the tone is gone and the
recording is gone with it*.

ToneZero removes the mismatch by never shipping a "one size fits all" silence
file for the actual write. It reads the original on the device, detects its
exact format, and generates a silent tone with the same codec, sample rate,
channels and frame count. The format and duration always fit that device, so
the recording does not stop when the tone disappears.

There was a quieter problem too. AirBeep decided "is it silent?" by comparing the
file with its own bundled silence. Silence written by another tool, or written
before the app's cache was cleared, never matched — so an already-silent device
reported "the originals are still in place". The same comparison decided what to
back up, so a silent file could be stored as the original, and a restore would
put silence back. ToneZero stops asking "is this the file I wrote" and asks "does
this file have sound": decode the waveform and measure the peak. That is the
main change in v1.1.7.

## ToneZero vs AirBeep

### Side-by-side flow

```mermaid
flowchart TB
    subgraph A["AirBeep — bundled fixed silence"]
        A1["Read original tone"] --> A2["Ignore its format<br/>take the bundled silence"]
        A2 --> A3["Write the fixed file"]
        A3 --> A4{"Format fits<br/>this device?"}
        A4 -- Yes --> A5["Tone silent<br/>recording fine"]
        A4 -- No --> A6["Tone silent<br/>recording may break"]
        A5 --> A7["Is it silent?<br/>byte-compare with the bundle"]
        A6 --> A7
    end

    subgraph T["ToneZero — generated, spec-matched silence"]
        T1["Read original tone"] --> T2["Detect codec · rate<br/>channels · frames"]
        T2 --> T3["Generate matching silence<br/>same container · codec · frames"]
        T3 --> T4{"Gate: bytes equal,<br/>or spec + waveform match?"}
        T4 -- Yes --> T5["Write the silent tone"]
        T4 -- No --> T6["Ask the user:<br/>use current / restore backup"]
        T5 --> T7["Is it silent?<br/>decode the waveform, read the peak"]
        T6 --> T7
    end
```

### Difference table

| | AirBeep | ToneZero |
|---|---|---|
| Silence source | Fixed files in app bundle (`*.caf` / `*.m4a`) | Generated on the device from the original tone |
| Format detection | None | Detects codec, sample rate, channels, frames at runtime |
| Duration | Fixed by the bundled file | Matched to the original's frame count |
| Languages / OS versions | Needs a silence file for each known asset | Automatic — adapts to whatever format the device uses |
| Write safety | Backup, then write; write proceeds even if backup is incomplete | **Backup-and-spec gate** — byte equality is a fast path; otherwise waveform and audio spec must match. A real spec mismatch asks the user instead of writing |
| What counts as an "original" (backup) | Whatever could be read is stored | Only a file with an audible waveform is stored as an original; a silent file is never filed as one |
| Recognizing "already silent" | Compares against the bundled files | **Decodes the waveform and measures the peak**; ≤ −60 dBFS is silent |
| Files that cannot be decoded | Not distinguished | Reported as unmeasured — never as silence |
| Read-back after writing | Not verified | Bytes equal, or waveform silent, both count as written |
| Result of one check | Yes / no | Silenced (with the loudest point) · still audible (names the file and dB) · partly confirmed · could not check |
| Call recording | Can stop working when a fixed file does not match | Designed to keep recording intact by preserving the exact format |
| Pairing / tunnel / file access | AirTraffic + Airlift | Same pipeline, retained from AirBeep |
| Backup & restore | Automatic backup, one-tap restore | Same, with incomplete-backup protection |

### Why the format matters

The two tones are not the same kind of audio:

- **Start tone** (`StartDisclosureWithTone.m4a`) — AAC in an M4A container.
- **Stop tone** (`StopDisclosure.caf`) — an Opus-format CAF on current devices.

Writing a PCM CAF over an Opus tone changes the encoding the system expects.
That is the exact failure mode ToneZero is built to avoid: the generated silence
is re-encoded into the same format the original used (Opus CAF or AAC M4A),
with the same number of frames.

It also never assumes "the stop tone is Opus": the format is measured from the
file on the device on every run, so if a system update changes the codec or the
sample rate, the generated silence follows.

## How it works

```mermaid
flowchart TB
    A["① Pair · connect LocalDevVPN<br/>verify by reading a container"]
    A --> B["② Read the original tones<br/>back up to ToneZeroBackups"]
    B --> C["③ Detect the format<br/>codec · rate · channels"]
    C --> D["④ Generate the silence<br/>same codec · same frames"]
    D --> E{"⑤ Gate: bytes equal,<br/>or spec + waveform match?"}
    E -- compatible --> F["⑥ Write the silent tone"]
    E -- spec differs --> G["Ask the user:<br/>use current / restore backup"]
    F --> H["⑦ Check: read back<br/>and decode the waveform"]
    H --> I{"⑧ Peak ≤ −60 dBFS?"}
    I -- yes --> J["Silenced<br/>loudest point is named"]
    I -- no --> K["Still audible<br/>file and dB are named"]
    B -. restore anytime .-> L["Write the originals back"]
```

1. Pair the device and connect LocalDevVPN. ToneZero confirms the tunnel by
   actually reading a system container, not by trusting LocalDevVPN's own status.
2. Read the start and stop tones and back them up to `Documents/ToneZeroBackups`.
   Existing `AirBeepBackups` folders are migrated on first launch. Only files
   with an audible waveform are kept as originals, so a tone that is already
   silent is never filed as the original.
3. Detect each original's codec, sample rate, channels and frame count.
4. Generate silence with the same parameters — same container, same codec, same
   frame count. This is what keeps call recording intact.
5. The gate compares each required original with its backup: byte equality is
   enough, and when bytes differ the decoded spec and waveform must still match.
   A genuine spec mismatch asks you to choose between using the current tone as
   the new original and restoring the old backup. The write is read back
   immediately: equal bytes, or a silent waveform, count as success.
6. Tapping **Check** reads the files back, decodes them and measures the peak.
   At or below −60 dBFS the tone is silent; otherwise the result names the file
   and how loud it is.
7. The originals can be written back from the backup at any time.

## Requirements

- **iPhone or iPad**; the verified range is **iOS/iPadOS 18.0 – 27.2 B2**.
  Newer versions may close the underlying file-access path, but the app does
  **not** hard-block them: the home screen shows a "System version not
  verified" card with **Continue Anyway**. One tap allows the current session
  only; whether the tone files can actually be read is decided by the real
  operation, not by this list. Settings shows the device's version and verdict
  dynamically.
- **Wi-Fi** and a connected **loopback tunnel (LocalDevVPN)** are both required
  for every device operation, not just for setup. LocalDevVPN does not work
  over cellular, and backing up, silencing, restoring and checking the tone
  status all read or write the tone files through that tunnel. The home screen
  checks both up front — a **Wi-Fi Required** card when Wi-Fi is down, a
  **Loopback Tunnel Required** card when Wi-Fi is up but the VPN is not — and
  runs a real tunnel probe (at most 3 s) before each operation, showing **The
  loopback tunnel is not responding** when the VPN looks connected but cannot
  reach the device. When a condition fails the operation stops immediately
  with an explanation instead of waiting tens of seconds to error out.
- **Pairing** with the app: on **iOS 27+** pair on the device (Settings ›
  Developer Mode) — the system asks for the **unlock passcode** first, and only
  then does the pairing code appear. Alternatively generate a pairing file on a
  computer with [iloader](https://github.com/nab138/iloader) or
  [idevice_pair](https://github.com/jkcoxson/idevice_pair) and import it.
- **LocalDevVPN** connected (the app links to it in setup).
- An unsigned IPA sideloaded with your own certificate (SideStore,
  LiveContainer, etc.).

## Install

The recommended route is a signing tool with the source added: new versions then
appear as updates inside the tool, with no IPA to hunt down by hand.

### Option 1 — Add the AltStore source (recommended)

Add this to the sources list in SideStore, AltStore, Feather or LiveContainer:

```
https://raw.githubusercontent.com/GeekinGH/ToneZero/main/altstore-source.json
```

ToneZero then appears in the tool, ready to install, and every release here shows
up as an update. The source file is rewritten by the build after each release and
only lists installers attached to releases in this repository.

### Option 2 — Download by hand

1. Take the latest `ToneZero-v*-unsigned.ipa` from
   [Releases](https://github.com/GeekinGH/ToneZero/releases).
2. Sideload it with your own certificate (e.g. SideStore / LiveContainer).
3. Open ToneZero. The bundle ID is `com.tonezero.app`, which makes it a different
   app from the old ToneFit (`com.tonefit.app`): backups and state are **not**
   inherited. Do the one-time hand-off below. First launch opens a step-by-step
   setup wizard that walks through pairing, backup and silencing.

The build is **unsigned** — not notarized, not on the App Store. A signing tool
re-signs it with your certificate, so the download carries no signature of its
own.

### Migrating from ToneFit (one time)

The new bundle ID makes ToneZero a separate app with an empty Documents
container, so old data is not carried over automatically. Hand it off once:

1. In the old ToneFit, export a ZIP under **Settings › Pairing & Files › Backup
   Files** to keep the originals and pairing file.
2. Install and open ToneZero; in the wizard's pairing step import that pairing
   plist (or pair again from scratch).
3. Switch the system language once so iOS regenerates the original tones, then
   tap **Back Up Original Tones** in ToneZero.
4. Silence → check → place a test call; once confirmed, uninstall the old
   ToneFit.

## Usage — step by step

The home screen is a status line, two buttons and a link:

| Element | What it is |
|---|---|
| **Status line** | What ToneZero last recorded — *Silenced · confirmed*, *Silenced · not confirmed after a restart*, *Silence is gone*, and so on — with a small **Check** button on the right |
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

**Path one: pair on the device (iOS 27+)**

1. Tap **Start pairing**. The app broadcasts and waits — the button shows
   "Waiting for pairing…".
2. Open **Settings › Privacy & Security › Developer Mode › Pair with ToneZero**.
3. **Enter the unlock passcode first.** The six-dot screen wants the device
   passcode, not a pairing code.
4. Only then does the device connect, and a pairing code appears **inside
   ToneZero** (not in Settings). Type it back into the Settings page.

> **Do not wait for a code on that page.** Those six dots are the unlock
> passcode. An earlier version of this README wrongly concluded that on-device
> pairing was broken, because the passcode prompt was mistaken for the pairing
> code and the flow never went past it.

**Path two: import a computer-generated pairing file**

Use this when on-device pairing is not available (for example below iOS 27):

1. On a computer, generate a **pure pairing file** with iloader or
   `idevice_pair` (1.2.0 works).
2. In Airlift Setup, tap **Import pairing file** and pick the file.
3. The app adopts the file into its sandbox and proceeds.

### Step 2 — Connect LocalDevVPN and verify from the app

LocalDevVPN showing "Connected" is **not** the same as ToneZero being able to
use the tunnel. ToneZero verifies the connection by actually reading the
PosterBoard container through the tunnel; only that check turns the app to
"Connected" state.

1. In Airlift Setup, tap **Open LocalDevVPN**, then tap **Connect** there.
2. Return to ToneZero and tap **Check and enter**. The screen shows the Wi-Fi
   and tunnel addresses so you can confirm the tunnel is up.
3. If ToneZero still reports it cannot connect **even though LocalDevVPN shows
   Connected**, **reboot the iPhone** and retry the check — a stale background
   tunnel state is the usual cause. This was observed and resolved on a real
   device after importing a pairing file.
4. When it reads "Airlift Ready", tap **Done**.

### Step 3 — Back up the originals

On the home screen, tap **Back Up Original Tones**. This copies the current
start and stop tones into the app's Documents directory (`ToneZeroBackups`).
Backups in the older `AirBeepBackups` folder are migrated automatically.

Only files with an **audible waveform** are backed up. If the device is already
silent — because another tool wrote it, or a restore did not finish — that file
is not filed as an "original", so a later restore cannot write silence back.

Do this **before** silencing. ToneZero also backs up automatically when you
silence, but an explicit first backup is the safest path.

### Step 4 — Silence the tones

Tap **Silence recording tone**. ToneZero will:

- read the originals,
- detect their exact format and duration,
- generate matching silence,
- check each original against its backup: identical bytes, or a matching spec
  and audible waveform, let the write continue, and
- write the silence.

If the byte content changed but the spec is the same, ToneZero records the
difference and continues. If the spec really changed, it asks you to choose:
use the tone currently on the device as the new original, or restore the older
backup. Nothing is written until you decide. If the tone cannot be decoded or
the backup holds silence, ToneZero refuses to write rather than risk breaking
call recording. Keep the app open until the operation finishes.

### Step 5 — Check the result

Tap **Check** in the status card. ToneZero reads the tone files back, decodes them
and measures their peak level — it no longer compares them byte-for-byte against
silence it generated itself, so silence written by another tool, or by an earlier
install, counts as silence too.

There are four outcomes:

- **Silenced** — every file it could read peaks at or below −60 dBFS, and it
  reports the loudest one;
- **Still audible** — it lists **every** file that is still audible with its own
  peak and how many of the files checked are affected, e.g. "2 of 3 files are
  audible — StopDisclosure.caf −4.8 dB, StartDisclosureWithTone.m4a −5.5 dB";
- **Partly confirmed** — everything readable is silent, but a required file could
  not be read or decoded. The last recorded state is left alone;
- **Could not check** — no file could be read at all, usually because the read
  channel is unavailable on that iOS release.

Reading a tone is not a true read: underneath, each file is moved to a staging
area, read out, then written back. That is why Check stays manual and never runs
on launch. A "could not check" result means this attempt read nothing — not that
the silence is broken.

### What the status line means

It is a record, not a live reading. ToneZero is not a background service: it only
observes while it is open, so the line describes the last thing it knows, always
with a timestamp.

| Line | Meaning |
|---|---|
| *Silenced · confirmed* | Silence was written and a later check measured it as silent (peak ≤ −60 dBFS) |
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
tones; reopen ToneZero afterwards.

### Loopback settings

**Settings (gear icon) › Loopback Settings** lets you set a custom **Device IP** for the
loopback connection (default `10.7.0.1`) and inspect live network interfaces
(Wi-Fi and tunnel addresses). Use it only if your LocalDevVPN uses a different
device IP. **Settings (gear icon) › Runtime Log › Export Log** shares the
pairing / tunnel / file-operation log for troubleshooting.

**Settings (gear icon) › Runtime Log** has a **Save log to disk** toggle: it is
off by default, so recent events stay in memory only (still exportable), and a
failed operation automatically saves the recent events for diagnosis.

**Settings (gear icon) › About & License** carries the AirBeep (GPL-3.0)
attribution, modification dates, no-warranty notice and licence link, plus the
GitHub repository and AltStore/SideStore source URLs with a copy button. A
forwarded IPA still carries all of this.

## Limits and things to know

- **Start/stop tones only — the periodic tone in a long recording cannot be removed.** Apple states that both parties hear the notice when recording starts and that **the notice replays periodically during the call**, with no way to silence it. In practice, one long call produced the same chime at roughly **4, 12, 19, 27, 34 and 41 minutes and 1h04m** (intervals vary and are not exact), audible to **both participants**.
  - That sound is `recurringDisclosureTwinkle.caf`, hardcoded at `/System/Library/PrivateFrameworks/TelephonyUtilities.framework/` on the **sealed, root-owned, boot-verified system volume**. The files ToneZero can silence live in `/var/mobile/Library/CallServices/Greetings/default/` (the user domain). The two are on different volumes — **sandbox escapes such as Airlift can only write the user domain, never the system volume**. This is outside the exploit's reach, not a permission or path problem; bypassing it would mean modifying an integrity-protected file, an entirely different attack surface.
  - **Result: the periodic reminder still sounds during long calls even after start/stop are silenced.** The only reliable workaround today is to **record in segments shorter than four minutes**.
- **Equal-length silence.** The generated silence matches the original's
  duration, so the app never writes a shorter or longer file.
- **Changing the system language restores the originals.** iOS regenerates the
  disclosure tones when the language changes.
- **Restarting the phone also restores the originals.** On iOS 27 the three
  greetings are re-installed from the system asset store on boot: after one
  reboot the files came back at their original sizes and peaks, one of them
  byte-identical to the backup. The silence does not survive a restart, so
  re-apply it (or check first) after rebooting. ToneZero now detects the restart
  on its own and says so on the home screen instead of reporting a silence that
  is no longer there.
- **Do not update iOS past the supported range.** Newer versions may close the
  file-access path.
- **Legal notice.** Removing the disclosure tone means the other party is no
  longer notified that the call is being recorded. Many jurisdictions require
  all parties to be informed. Use only where permitted by law and with the
  required consent. **The same notice is fixed on the app's home screen**, so
  it survives an IPA being shared without this README.

## Troubleshooting

| Symptom | What to do |
|---|---|
| Stuck on six dots, or "Waiting for pairing…" with no code | That page wants the **unlock passcode**, not the pairing code. Enter the passcode; the device then connects and the pairing code appears inside ToneZero. If it still fails, import a computer-generated pairing file. |
| "System version not verified" card | The app does not hard-block the system. Tap **Continue Anyway** to allow this session only (nothing is permanently unlocked), then check or silence as usual. The actual read decides whether the tone files are reachable. |
| "Wi-Fi Required" card | Connect to Wi-Fi. The tone files are reached through the LocalDevVPN tunnel, which cannot run over cellular, so backup, silence, restore and check all stop immediately without it. The card clears itself once Wi-Fi is up (return to the app, or reopen it). |
| "Loopback Tunnel Required" card | Wi-Fi is on but no tunnel was detected. Open LocalDevVPN, tap Connect, then return to ToneZero; the card clears itself. Wi-Fi alone is not enough to reach the tone files. |
| "The loopback tunnel is not responding", or an operation reports the tunnel cannot be reached | The tunnel interface exists but ToneZero's real probe (a device container read, at most 3 s) failed or timed out — this is the "LocalDevVPN shows Connected but it does not work" case. Disconnect and reconnect LocalDevVPN, or **reboot the iPhone**, then retry. This is not a pairing problem. If the tunnel address is on an unexpected subnet, set the correct Device IP in **Loopback Settings**. |
| Cannot find Airlift Setup in Settings | It is not in system Settings. It lives in the app: as a home-screen card after a tone operation fails for lack of pairing, or under **Settings (gear icon) › Pairing & Files › Airlift Setup**. |
| LocalDevVPN shows Connected but ToneZero reports it cannot connect | See "The loopback tunnel is not responding" above. You can also tap **Check and enter** in Airlift Setup to verify the tunnel on its own. If it still fails, **reboot the iPhone** and retry. |
| "Refusing to write: … does not match its backup" | The original changed after backup. Restore the originals, then back up again. |
| Tones are audible again after a reboot | iOS re-installs the default greetings on boot. The home screen shows "The phone restarted" once it notices; tap **Check** to confirm, then apply the silence again. Your backup is still valid, so nothing has to be re-backed up. |
| Check says no tone file could be read | The loopback check passed, so this is not a connection problem — the read channel is unavailable on that iOS release. Retry later; if it persists, make a test call to judge by ear and confirm recording still works. |
| Check says the result is only partial | A required file could not be read, or could not be decoded. ToneZero will not claim a verified silence on partial evidence; run the check again. |
| Lost backups | Change the system language once to regenerate the originals, then back up again. |

## Privacy

This repository contains no personal data, device identifiers, device models,
real names or local file paths. Diagnostic output is device-agnostic. The
Airlift static library is built from upstream source in CI and is not committed.
The bundled legacy silence files are retained only as a fallback when an
original tone cannot be read; they are not used for the normal write path.

The app's runtime log is **memory-only by default**; enable **Save log to disk**
under Settings › Runtime Log if you want persistence. A failed operation writes
the recent events to disk automatically. Exported logs redact pairing PINs.

## Build from source

The GitHub Actions workflow builds an unsigned IPA from source:

- The Airlift static library is compiled from upstream source in CI (not
  committed, to avoid a ~128 MB binary in the repository).
- `xcodebuild archive` runs with code signing disabled.
- The IPA is packaged, uploaded as an artifact and published to Releases.
- The version is read from the archived `Info.plist`, so the file name, the tag
  and the source cannot drift apart.
- After publishing, `altstore-source.json` is rewritten and committed back to
  main, so updates in signing tools need no manual upkeep.

Run the **Release unsigned IPA** workflow in this repository to produce a new
build.

## License and attribution

Derived from [AirBeep](https://github.com/LinkPass888/AirBeep) (GPL-3.0). The
original `LICENSE` is preserved. Credit to the AirBeep, AirCard, AirliftSilence
and Placard contributors for the pairing, tunnel, sandbox file-access work and
the original disclosure-tone research.

ToneZero's change is dynamic, spec-matched silence generation plus a backup-and-spec
safety gate. Licensed under GPL-3.0 — see [LICENSE](LICENSE).

Because the IPA gets forwarded, **Settings › About & License** inside the app
also carries the attribution above, the modification dates (first 2026-11-28,
latest 2026-11-30), the no-warranty notice, the licence link, and the GitHub
repository / AltStore-SideStore source URLs.
