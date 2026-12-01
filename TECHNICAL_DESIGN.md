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
    C --> D["④ Generate silence<br/>same format first · same spec fallback"]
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

The tones are not all the same kind of audio:

- **Start tone** (`StartDisclosureWithTone.m4a`) — AAC in an M4A container.
- **Stop tone** (`StopDisclosure.caf`) — commonly an Opus CAF in Chinese assets; some English voice packs use an LPCM CAF instead.
- **Spoken-start variant** (`StartDisclosure.caf`) — an LPCM CAF has been seen in English assets.

AirBeep writes a fixed bundled file, which breaks when the device uses a different codec or length. The dynamic approach comes from [ios-calltone-silence](https://github.com/jiutinglifeng/ios-calltone-silence): its `静音件生成.sh` reads the original's codec, sample rate, channels and duration, generates matching silence and verifies it. Its README covers `StopDisclosure.caf` and `StartDisclosureWithTone.m4a`, with an actual call confirming the tones are gone. Its [issue 2](https://github.com/jiutinglifeng/ios-calltone-silence/issues/2) goes further: an Opus CAF original accepted a PCM s16le CAF silence file, even though the file grew from 43,139 to 157,569 bytes, and recording still worked.

ToneZero's rule is therefore: **same format first, same spec as the fallback. Bytes and codec may differ; the spec must match.** ToneZero extends that idea to the third `StartDisclosure.caf` and wraps it in backup and write gates.

### 3.2 Spec detection and silence generation

The audio engine uses iOS system audio APIs to read each original and detect:

- container type and extension,
- codec,
- sample rate,
- channel count,
- frames / duration.

Silence generation is a three-step chain:

1. **Same format.** Opus CAF in, Opus CAF out; AAC M4A in, AAC M4A out; LPCM CAF in, all-zero samples with the original ASBD. Encoding parameters are preserved where possible.
2. **Same-spec fallback.** If that codec cannot be encoded here, keep the container and extension and generate silence with the same sample rate, channels and duration. `.caf` uses LPCM s16 CAF; `.m4a` uses AAC M4A. This is the path issue 2 validated.
3. **Neither works.** No data is returned, so nothing can be written. The error names the original spec and both failure reasons, and asks the user to file an issue with the log.

Every generated file is re-probed and checked: sample rate, channels and duration (lossy codecs get one packet of tolerance), plus a decoded-waveform peak test. If any check fails, that path is treated as failed and the chain continues. The normal write path never uses a bundled fixed file; legacy silence assets remain in the repository only as history.

### 3.3 Equal length and recording safety

The generated silence matches the original's duration and frames, so the app never writes a noticeably shorter or longer file. What protects recording is **spec equality**, not byte equality: the codec is preserved when possible, but when it has to change, rate, channels and duration still have to match and the result must decode as silence.

## 4. ToneZero vs AirBeep

The two pipelines differ in where the silence comes from, and that difference
drives every other row below. The step-by-step flow itself is in the
architecture diagram above and is not repeated here.

| | AirBeep | ToneZero |
|---|---|---|
| Silence source | Fixed files in app bundle (`*.caf` / `*.m4a`) | Generated on the device from the original tone, following ios-calltone-silence |
| Format detection | None | Detects codec, sample rate, channels, frames at runtime |
| Duration | Fixed by the bundled file | Matched to the original's duration / frames |
| Languages / OS versions | Needs a silence file for each known asset | Same format first; same-spec fallback when that codec cannot be rebuilt |
| No silence can be generated | Still writes the bundled file | Writes nothing, reports both failure reasons and asks for an issue |
| Write safety | Backup, then write; write proceeds even if backup is incomplete | **Backup-and-spec gate** — byte equality is a fast path; otherwise waveform and audio spec must match. A real spec mismatch asks the user instead of writing |
| What counts as an “original” | Whatever could be read is stored | Only a file with an audible waveform is stored; a silent file is never filed as one |
| Recognizing “already silent” | Compares against the bundled files | Decodes the waveform and measures the peak; ≤ −60 dBFS is silent |
| Files that cannot be decoded | Not distinguished | Reported as unmeasured — never as silence |
| Read-back after writing | Not verified | Bytes equal, or waveform silent, both count as written |
| Result of one check | Yes / no | Silenced (with the loudest point) · still audible (names file and dB) · partly confirmed · could not check |
| Call recording | Can stop working when a fixed file does not match | Protected by spec equality and post-generation waveform checks; codec may change, spec may not |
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

Readiness is determined by three things:

- **Wi-Fi**: `en0` is up in the interface table and carries either an IPv4 address or a non-link-local IPv6 address. An IPv6-only network therefore still counts as online. `NWPath` is used only as a "something changed" trigger, never as the verdict — once the loopback VPN takes over the default route it reports Wi-Fi as unavailable.
- **Tunnel interface**: a `utun` / `ipsec` / `tap` / `ppp` interface that is up and carries an IPv4 address. The system's own `utun` helpers usually hold only link-local IPv6, so they are not mistaken for the loopback tunnel.
- **Real probe**: reading a PosterBoard container through the tunnel, with a 3-second timeout and a short cache.

The state machine has three blocking states: `.noWiFi`, `.noTunnel` and `.tunnelUnreachable`. When L1 is satisfied again the state must return to `.unknown`. Older builds kept the previous value here, which left the app showing "not connected" and refusing operations even after Wi-Fi or the VPN came back. Only a failed probe may set `.tunnelUnreachable`, and it is cleared when the interface set changes or the user re-runs the check.

The setup wizard's environment step reads those two interface signals directly instead of inferring them from the state enum, and both rows refresh through `NWPathMonitor` whenever Wi-Fi or the VPN is toggled. That step deliberately has no manual check button: pairing happens in the next step, so a probe started here could only ever answer "not paired yet".

### 5.4 Custom target

The `AIRLIFT_TARGET_HOST` build setting chooses the loopback target; the default is `10.7.0.1`. The native library is configured once at startup, so setup checks and tone operations use the same target.

To change it, first rebuild the patched native library with `scripts/build-airlift-xcframework.sh`, then build Release with `DEVELOPMENT_TEAM=<team> AIRLIFT_TARGET_HOST=<peer IP>`.

On iOS 26.4 and later, legacy Lockdown loopback connections also depend on the physical Wi-Fi subnet. Configure both LocalDevVPN addresses for the actual network, check for address conflicts, and use precise routes rather than changing an existing proxy configuration. Reconfigure after changing Wi-Fi subnets. Target selection alone does not guarantee system-file access or successful tone replacement.

<a id="patched-releases"></a>

### 5.5 iOS 27.2 and later: Apple closed the channel

Airlift can write outside Media because of three chained moves: a **relative symlink** goes into the archive, the first Book move lands it under Media (where the same relative path now points at the real directory), the second move sends the payload through that link to a place outside Media, and the third brings the file back for AFC to read. The destination check only compares the string prefix `/var/mobile/Media/`; it does not resolve what a link points at.

From iOS 27.2 (build 24B119) both halves are closed, independently:

- `com.apple.streaming_zip_conduit` requires a link to **resolve inside the extraction root**: `../../../var/mobile/...` is materialised as a plain directory, absolute targets are rejected outright, and a root-level entry gets no parent traversal at all. `MAKE_LINK` returns not-supported on both `afc` and `house_arrest`, so a link cannot be created directly either.
- The destination is standardised and then prefix-checked, and anything resolving outside Media **returns without moving and without an error**.

Both halves hurt us:

- **Writes**: silence, restore, and the write-back that follows a read all use that link channel. Worse, `ATHostConnectionSendAssetCompleted` carries no per-asset result, so a caller that only checks for errors is told the write succeeded. The failure is silent.
- **Reads**: a read is move-out, read, write-back. The move out uses a different gap (the source path accepts `..`). If that still works the file is left sitting in Media with the write-back impossible; if it no longer works, a failure partway through can still leave a moved file behind. Either way a tone is at risk.

So ToneZero **refuses every device operation on these releases, reads included**: `SystemCompatibility.support` returns `.patched`, `prepareForOperation()` and the preview read return before any network check, the home screen shows a red card with no "continue anyway", and the wizard disables its step buttons.

The version is the only signal available: 27.2 beta 3, 27.2 final and 27.2.1 all report `27.2.0` to `ProcessInfo`. The build (`kern.osversion`, e.g. 24B119) is recorded once at launch for diagnostics and bug reports only.

**The only recovery path left**: change the system language once (Settings › General › Language & Region). iOS rebuilds the tone files itself, and that path goes through no exploit, so it still works on a patched release.

Evidence: upstream [airlift #11](https://github.com/0xjohnnydev/airlift/issues/11) (27.2 / 24B119, reproduced independently and later narrowed to `streaming_zip_conduit`), plus the AirCard-iOS compatibility table and issues #90, #93 and #95.

## 6. Backup and write gate

### 6.1 Backup store

Backups live in `Documents/ToneZeroBackups`. Older `AirBeepBackups` folders are migrated on first launch. Backups are kept and are not overwritten by normal tone operations.

Only files with an **audible waveform** are stored as originals. A tone that is already silent is never filed as the original, so a later restore cannot write silence back. Backup, restore and the “no originals to back up” decision all measure the waveform directly instead of generating a comparison silence first, so an asset format the generator cannot yet reproduce does not block those paths.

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

### 6.4 Keeping the process alive during an operation

A read is two round trips — move out, read, write back. If iOS suspends the app between them, the write-back never happens and the tone stays in Media. So every device operation (back up, silence, restore, check, preview, repair) holds one silent-audio keep-alive inside `withBusyScreen`: `KeepAlive` loops an all-zero buffer with `.playback` and `.mixWithOthers`, which is enough to keep the process running, and releases it afterwards.

`KeepAlive` is a shared, reference-counted singleton (`begin()` / `end()`), because pairing and a device operation can overlap and two independent engines would fight over the one audio session — the first `setActive(false)` would end it for the other holder. Pairing finishes with `stopAll()`, which clears every holder.

### 6.5 When a backup is usable

"Present" is not "usable as an original". A backup counts only when every required slot holds a copy that exists, decodes, and is **not silence** (peak ≤ −60 dBFS, the same threshold `ToneLoudnessMeter` uses).

The waveform condition is there because an earlier build filed silence away as the "original" — it compared bytes against its own generated silence instead of measuring. Such a backup would be called complete, restored later, and reported as success while the call tones stayed silent. It is now rejected in `hasUsableBackup()`, and `readWithoutBackupRefusal()` no longer treats it as a safety net.

The cost is explicit: a file that cannot be decoded also counts as unusable. A valid backup in an unusual container is refused, the panel names the file, and the user can import it again.

### 6.6 Two kinds of "no originals", two kinds of advice

`ToneBackupGap` separates them because the way out differs:

| State | Meaning | Advice | May write anyway |
|---|---|---|---|
| `.deviceSilentWithoutOriginals` | the device already holds silence, nothing to copy | import an old copy, or change the system language once | no |
| `.unreadableRequiredTone` | a required tone could not be read; the original may still exist | reconnect and retry; import a copy too | yes, once |

The first used to report "already silent" as a success — true and useless, because Check, preview and Restore all need a backup. It is a refusal now, and it brings up the recovery panel.

The second refuses by default, because writing is a one-way door. The refusal sets `offersUnbackedWrite`, which shows a single "Silence anyway, without a backup" action. The flag is cleared by that attempt, by a successful backup, or by a new launch, and is never persisted: what it buys is an irreversible write, so it must not be remembered.

### 6.7 Importing a backup

The backup folder is `Documents/ToneZeroBackups/` with three fixed names. `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` make it visible in Files, so "drop the old files back in" works on a normal install.

It does not work inside a container-based loader (LiveContainer and similar): the app never appears in Files, and `UIApplication.open(folderURL)` has no reliable "open this folder in Files" meaning anyway. Import is therefore the primary route and the folder is the secondary one.

`importBackupFiles(from:)` is local only, never touching the device: it expands a picked folder, maps names to slots, decodes, measures, rejects silence and undecodable files with a reason each, and writes the rest atomically. A failure changes nothing that was already there.

Limit: a ZIP exported from this app cannot be imported directly — iOS has no built-in zip reader, so it has to be unzipped first.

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

Two things follow from that move.

**It is cached.** A complete read is kept for ten minutes and dropped by every write and whenever the app returns to the foreground, so Check followed by the preview does not move the files twice, and the first-run wizard reads the device once for backup, silence and check instead of three times. A partial read is never cached, because a later step would take a missing entry for an unreadable file instead of retrying it.

**A failed restore is repaired.** The Rust core reports two failures only after it has already told AirTraffic to move the file: `did not recover`, where the copy never appeared in Media, and `restoring it failed`, where the copy was read but the write-back did not land. Both leave the system folder short one disclosure tone. ToneZero classifies them apart from an ordinary read failure, writes the local backup straight back through the write channel — which drops a file through a symlink and never moves an existing one, so it cannot make things worse — retries three times with a short backoff, and raises a card on the home screen naming the tone. The restored bytes are the backup, so that file comes back as the original audio and the silence no longer covers it: a working device matters more than a silent one.

Because a repair needs a local copy, Check and the preview refuse up front when a required tone has no backup, with the reason. The first backup is the one read that has to happen without a safety net, so it is also the only case where a failed restore can be undone solely by changing the system language.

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

### 7.4 Tone preview

Backup Files can play a stored copy, and on request read and play the three files currently installed on the device. Both paths use the same ExtAudioFile decode as Check instead of relying on `AVAudioPlayer`'s own container handling, so anything the check can measure the preview can also play — LPCM CAF, Opus CAF and AAC M4A alike. The decoded float buffer is played through `AVAudioEngine` on a `.playback` session, which keeps the tone audible even with the ringer switch silenced.

The preview read uses the same move-and-restore channel as Check, so it stays manual: nothing is read when the screen appears, and a missing pairing or a blocked network is reported before the read starts rather than failing halfway through.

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

Because the IPA gets forwarded, **Settings › About & License** inside the app also carries the AirBeep GPL attribution, the modification dates (first 2026-11-28, latest 2026-11-30), the no-warranty notice, the licence link, the GitHub repository / AltStore-SideStore source URLs, and a tappable note that on-device silence generation follows ios-calltone-silence. The full credit list and the issue 2 evidence are documented here.
