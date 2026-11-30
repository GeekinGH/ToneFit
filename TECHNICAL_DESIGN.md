# ToneZero Technical Design

> [README](README.md) | [简体中文](TECHNICAL_DESIGN_zh-CN.md) | [User Guide](USER_GUIDE.md)

Audience: developers and maintainers. This document explains how ToneZero generates silence, reaches system files, protects backups and verifies results. For the user-facing steps, see the [User Guide](USER_GUIDE.md).

## 1. Background and goals

ToneZero began with a recording that never arrived. AirBeep reported success; on a test call the start tone was gone, but when the tone finished **the recording stopped too and no file was produced**. The silence had been written, but its codec or duration did not match the phone's original tone, so the disclosure-tone sequence the system expects was broken.

A second problem was quieter. AirBeep decided “is it silent?” by comparing a file with its own bundled silence. Silence written by another tool, or written before a cache was cleared, never matched — so an already-silent device reported “the originals are still in place”. The same comparison decided what to back up, so a silent file could be stored as the “original” and a restore would put silence back.

Design goals:

- Never write a “one size fits all” silence file on the normal path.
- Never treat an already-silent file as an original.
- Stop when the original's real audio spec no longer matches the backup; ask the user instead of guessing.
- Verify by decoding the waveform, not by byte-comparing against a file the app wrote itself.
- Keep the GPLv3 attribution and legal notice inside the app, not only in the repository.

## 2. Architecture overview

ToneZero keeps AirBeep's on-device pairing / tunnel / container-access pipeline (AirTraffic + Airlift) and replaces the tone core. The main pieces are:

- **Onboarding / home UI** — seven-step first-run wizard, status line, primary and secondary actions, change log.
- **Readiness layer** — Wi-Fi and loopback tunnel checks, real tunnel probe, stage/progress reporting.
- **Tone service** — backup, silence, restore, check, mismatch decisions.
- **Audio engine** — spec detection, silence generation, waveform decode and peak measurement.
- **Backup store** — `Documents/ToneZeroBackups`, migration from `AirBeepBackups`.
- **Runtime log** — memory ring buffer, optional disk persistence, PIN redaction.

```mermaid
flowchart TB
    A["① Pair · connect LocalDevVPN<br/>verify by reading a container"] --> B["② Read original tones<br/>back up to ToneZeroBackups"]
    B --> C["③ Detect format<br/>codec · rate · channels · frames"]
    C --> D["④ Generate silence<br/>same container · codec · frames"]
    D --> E{"⑤ Gate: bytes equal,<br/>or spec + waveform match?"}
    E -- compatible --> F["⑥ Write the silent tone"]
    E -- spec differs --> G["Ask user:<br/>use current / restore backup"]
    F --> H["⑦ Check: read back<br/>and decode waveform"]
    H --> I{"⑧ Peak ≤ −60 dBFS?"}
    I -- yes --> J["Silenced<br/>loudest point is named"]
    I -- no --> K["Still audible<br/>file and dB are named"]
    B -. restore anytime .-> L["Write originals back"]
```

## 3. Audio processing

### 3.1 Why the format matters

The two tones are not the same kind of audio:

- **Start tone** (`StartDisclosureWithTone.m4a`) — AAC in an M4A container.
- **Stop tone** (`StopDisclosure.caf`) — an Opus-format CAF on current devices.

Writing a PCM CAF over an Opus tone changes the encoding the system expects. That is the exact failure ToneZero is built to avoid. The generated silence is re-encoded into the same format the original used (Opus CAF or AAC M4A), with the same number of frames.

ToneZero does **not** assume “the stop tone is Opus”. The format is measured from the file on the device on every run, so if a system update changes the codec or sample rate, the generated silence follows.

### 3.2 Spec detection and silence generation

The audio engine uses iOS system audio APIs to read each original and detect:

- container type,
- codec,
- sample rate,
- channel count,
- frame count.

It then generates a silent buffer and encodes it with those same parameters. The normal write path never uses a bundled fixed file. Legacy silence assets remain in the repository only as a historical fallback and are not part of the normal write path.

### 3.3 Equal length and recording safety

The generated silence matches the original's frame count, so the app never writes a shorter or longer file. Keeping the container, codec and frame count identical is what allows the disclosure-tone sequence to complete without taking call recording down with it.

## 4. ToneZero vs AirBeep

The two flows are stacked vertically for side-by-side reading down the page:

**AirBeep — bundled fixed silence**

```mermaid
flowchart TB
    A1["Read original tone"] --> A2["Ignore its format<br/>take the bundled silence"]
    A2 --> A3["Write the fixed file"]
    A3 --> A4{"Format fits<br/>this device?"}
    A4 -- Yes --> A5["Tone silent<br/>recording fine"]
    A4 -- No --> A6["Tone silent<br/>recording may break"]
    A5 --> A7["Is it silent?<br/>byte-compare with the bundle"]
    A6 --> A7
```

**ToneZero — generated, spec-matched silence**

```mermaid
flowchart TB
    T1["Read original tone"] --> T2["Detect codec · rate<br/>channels · frames"]
    T2 --> T3["Generate matching silence<br/>same container · codec · frames"]
    T3 --> T4{"Gate: bytes equal,<br/>or spec + waveform match?"}
    T4 -- Yes --> T5["Write the silent tone"]
    T4 -- No --> T6["Ask user:<br/>use current / restore backup"]
    T5 --> T7["Is it silent?<br/>decode waveform, read peak"]
    T6 --> T7
```

| | AirBeep | ToneZero |
|---|---|---|
| Silence source | Fixed files in app bundle (`*.caf` / `*.m4a`) | Generated on the device from the original tone |
| Format detection | None | Detects codec, sample rate, channels, frames at runtime |
| Duration | Fixed by the bundled file | Matched to the original's frame count |
| Languages / OS versions | Needs a silence file for each known asset | Automatic — adapts to whatever format the device uses |
| Write safety | Backup, then write; write proceeds even if backup is incomplete | **Backup-and-spec gate** — byte equality is a fast path; otherwise waveform and audio spec must match. A real spec mismatch asks the user instead of writing |
| What counts as an “original” | Whatever could be read is stored | Only a file with an audible waveform is stored; a silent file is never filed as one |
| Recognizing “already silent” | Compares against the bundled files | Decodes the waveform and measures the peak; ≤ −60 dBFS is silent |
| Files that cannot be decoded | Not distinguished | Reported as unmeasured — never as silence |
| Read-back after writing | Not verified | Bytes equal, or waveform silent, both count as written |
| Result of one check | Yes / no | Silenced (with the loudest point) · still audible (names file and dB) · partly confirmed · could not check |
| Call recording | Can stop working when a fixed file does not match | Designed to keep recording intact by preserving the exact format |
| Pairing / tunnel / file access | AirTraffic + Airlift | Same pipeline, retained from AirBeep |
| Backup & restore | Automatic backup, one-tap restore | Same, with incomplete-backup protection |

## 5. File access and network readiness

### 5.1 Tone files

ToneZero requests scoped container access for:

- `/var/mobile/Library/CallServices/Greetings/default/StartDisclosureWithTone.m4a`
- `/var/mobile/Library/CallServices/Greetings/default/StartDisclosure.caf` (not shipped on every iOS release — skipped when absent)
- `/var/mobile/Library/CallServices/Greetings/default/StopDisclosure.caf`

<a id="system-volume-vs-user-domain"></a>

### 5.2 System volume vs user domain

The periodic reminder in a long call is `recurringDisclosureTwinkle.caf`, hardcoded at `/System/Library/PrivateFrameworks/TelephonyUtilities.framework/` on the sealed, root-owned, boot-verified system volume. The files ToneZero can silence live in `/var/mobile/Library/CallServices/Greetings/default/` (the user domain).

These are different volumes. Sandbox escapes such as Airlift can only write the user domain, never the system volume. This is outside the exploit's reach, not a permission or path problem; bypassing it would mean modifying an integrity-protected file, an entirely different attack surface.

**Result:** even after start/stop are silenced, the periodic reminder still sounds during long calls. The only reliable workaround today is to record in segments shorter than four minutes.

### 5.3 Wi-Fi and loopback tunnel

Every device operation — backup, silence, restore and check — reads or writes through the LocalDevVPN tunnel. LocalDevVPN does not work over cellular.

Readiness is determined by:

- `NWPath` and the interface table to decide whether Wi-Fi is active,
- the presence of a `utun`-style tunnel interface,
- a real probe that reads a PosterBoard container through the tunnel, with a 3-second timeout and a short cache.

The home screen shows **Wi-Fi Required** when Wi-Fi is down and **Loopback Tunnel Required** when Wi-Fi is up but no tunnel is detected. Before each operation the app runs the probe again and shows **The loopback tunnel is not responding** when the VPN looks connected but cannot reach the device. Failed conditions stop the operation immediately instead of waiting tens of seconds to error out.

### 5.4 Custom target

The `AIRLIFT_TARGET_HOST` build setting chooses the loopback target; the default is `10.7.0.1`. The native library is configured once at startup, so setup checks and tone operations use the same target.

To change it, first rebuild the patched native library with `scripts/build-airlift-xcframework.sh`, then build Release with `DEVELOPMENT_TEAM=<team> AIRLIFT_TARGET_HOST=<peer IP>`.

On iOS 26.4 and later, legacy Lockdown loopback connections also depend on the physical Wi-Fi subnet. Configure both LocalDevVPN addresses for the actual network, check for address conflicts, and use precise routes rather than changing an existing proxy configuration. Reconfigure after changing Wi-Fi subnets. Target selection alone does not guarantee system-file access or successful tone replacement.

## 6. Backup and write gate

### 6.1 Backup store

Backups live in `Documents/ToneZeroBackups`. Older `AirBeepBackups` folders are migrated on first launch. Backups are kept and are not overwritten by normal tone operations.

Only files with an **audible waveform** are stored as originals. A tone that is already silent is never filed as the original, so a later restore cannot write silence back.

### 6.2 Gate decision

Before a write, each required original is compared with its backup:

```mermaid
flowchart TB
    A["Current tone vs backup"] --> B{"Bytes equal?"}
    B -- yes --> C["Fast path: allowed"]
    B -- no --> D["Decode both waveforms<br/>compare audio spec"]
    D --> E{"Spec and waveform match?"}
    E -- yes --> F["Record the byte difference<br/>then allow"]
    E -- no --> G["Genuine mismatch:<br/>ask the user"]
    G --> H["Use current tone<br/>as new original"]
    G --> I["Restore old backup"]
    C --> J["Write silence"]
    F --> J
    J --> K["Read back:<br/>bytes equal or waveform silent"]
```

- Byte equality is enough.
- If bytes differ but decoded spec and waveform match, the difference is recorded and the write continues. This avoids false blocks from a rewritten container timestamp.
- A genuine spec mismatch stops the write. The user chooses between using the current tone as the new original and restoring the older backup.
- If a tone cannot be decoded, or the backup holds silence, ToneZero refuses to write rather than risk breaking call recording.

After the write, the file is read back. Equal bytes or a silent waveform both count as success.

### 6.3 Restore and recovery

Restore writes the backed-up originals back. If backups were lost, changing the system language once makes iOS regenerate the originals; reopen ToneZero and back up again.

<a id="verification-and-state"></a>

## 7. Verification and state

### 7.1 Check

**Check** reads the tone files back, decodes them and measures peak level. At or below **−60 dBFS** a file is silent. Nothing is compared byte-for-byte with a file ToneZero wrote, so silence from another tool or an earlier install is recognized too.

There are four outcomes:

- **Silenced** — every readable file peaks at or below the threshold; the loudest point is reported.
- **Still audible** — every audible file is listed with its own peak and dB.
- **Partly confirmed** — everything readable is silent, but a required file could not be read or decoded. The last recorded state is left alone.
- **Could not check** — no file could be read at all, usually because the read channel is unavailable on that iOS release.

Files that cannot be decoded are reported as unmeasured, never as silence.

Reading a tone is not a true read: underneath, each file is moved to a staging area, read out, then written back. That is why Check stays manual and never runs on launch. An automatic check would either fail on every launch or lock the buttons behind a broken read. A “could not check” result means this attempt read nothing, not that the silence is broken.

### 7.2 Status state machine

The status line is a record, not a live reading. ToneZero is not a background service; it only observes while it is open.

| State | Meaning |
|---|---|
| *Silenced · confirmed* | Silence was written and a later check measured it as silent |
| *Silenced · not confirmed* | Silence was written, but nothing has confirmed it since |
| *Silenced · not confirmed after a restart* | Same, and the device restarted afterwards — the most common way silence disappears |
| *Silence is gone* | A check found the original tones back, after a reboot or iOS regeneration |
| *Original tones* | Nothing applied, or originals restored on purpose |

On iOS 27 the three greetings are re-installed from the system asset store on boot. After one reboot the files came back at their original sizes and peaks, one of them byte-identical to the backup. ToneZero detects the restart on its own and says so on the home screen instead of reporting a silence that is no longer there.

Newer iOS versions are not hard-blocked. The home screen shows a soft “System version not verified” warning with **Continue Anyway** for the current session only; real operations decide whether the tone files are reachable.

### 7.3 Logs and privacy

The runtime log is a memory ring buffer by default. **Save log to disk** under Settings › Runtime Log is off by default; a failed operation automatically saves recent events for diagnosis. Exported logs redact pairing PINs.

The repository contains no personal data, device identifiers, device models, real names or local file paths. Diagnostic output is device-agnostic. The Airlift static library is built from upstream source in CI and is not committed.

## 8. Build and release

The GitHub Actions workflow builds an unsigned IPA from source:

- The Airlift static library is compiled from upstream source in CI (not committed, to avoid a ~128 MB binary in the repository).
- `xcodebuild archive` runs with code signing disabled.
- The IPA is packaged, uploaded as an artifact and published to Releases.
- The version is read from the archived `Info.plist`, so the file name, the tag and the source cannot drift apart.
- After publishing, `altstore-source.json` is rewritten and committed back to main, so signing tools need no manual upkeep.

The bundle ID is `com.tonezero.app`, separate from the old `com.tonefit.app`. The build is unsigned, not notarized and not on the App Store; the signing tool re-signs it with the user's certificate.

## 9. Limits and legal

- Only start and stop tones are silenced; the periodic long-call reminder remains.
- Reboots and language changes restore the originals. Reapply silence after either.
- Newer iOS versions may close the underlying file-access path; the app warns but does not hard-block them.
- Removing the disclosure tone means the other party is no longer notified that the call is being recorded. Many jurisdictions require all parties to be informed. Use only where permitted by law and with the required consent. The same notice is fixed on the app's home screen, so a forwarded IPA still carries it.

<a id="license-and-attribution"></a>

## 10. License and attribution

Derived from [AirBeep](https://github.com/LinkPass888/AirBeep) (GPL-3.0). The original `LICENSE` is preserved. Credit to AirBeep, AirCard, AirliftSilence and Placard contributors for the pairing, tunnel, sandbox file-access work and the original disclosure-tone research. Dynamic on-device, spec-matched silence generation is based on [ios-calltone-silence](https://github.com/jiutinglifeng/ios-calltone-silence).

ToneZero's change is dynamic, spec-matched silence generation plus a backup-and-spec safety gate. Licensed under GPL-3.0 — see [LICENSE](LICENSE).

Because the IPA gets forwarded, **Settings › About & License** inside the app also carries the AirBeep GPL attribution, the modification dates (first 2026-11-28, latest 2026-11-30), the no-warranty notice, the licence link, and the GitHub repository / AltStore-SideStore source URLs; the added ios-calltone-silence reference and the full credit list are documented here.
