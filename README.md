# ToneFit

> Silence iPhone call-recording disclosure tones by generating a silent file that
> matches the device's original tone exactly — same codec, sample rate, channels
> and duration.

ToneFit is a rework of AirBeep's on-device approach. AirBeep wrote fixed bundled
silence files to the device; on some iOS releases those fixed files used the
wrong codec (for example PCM instead of Opus) or the wrong duration, which could
break call recording. ToneFit instead reads each original tone, detects its
exact format, generates a matching silent tone with iOS system audio APIs, and
only writes after a SHA-256 gate confirms the original still matches the backup.

## How it works

1. Back up the original disclosure tones from the device.
2. Read each original, detect codec / sample rate / channels / duration.
3. Generate a silent file with identical specifications (Opus CAF or AAC M4A).
4. Verify each required original still matches its backup (SHA-256), then write.
5. Restore the originals from backup at any time.

## Status

**v1.0** — first release build. The core dynamic-silence pipeline and safety
gate are implemented. Whether silencing works and call recording stays intact
must still be confirmed on a real device after sideloading.

## Requirements

- iPhone paired with the app (Remote Pairing / pairing file), LocalDevVPN connected.
- iOS version within the supported range shown in the app. Do not update past
  the supported version — newer iOS may close the underlying file-access path.
- Sideload the unsigned IPA from the Actions artifact (e.g. with SideStore /
  LiveContainer). The build is unsigned.

## Privacy

This repository contains no personal data, device identifiers, device models,
real names, or local file paths. Diagnostic output is device-agnostic. The
Airlift static library is built from upstream source in CI and is not committed.

## License & attribution

Derived from [AirBeep](https://github.com/LinkPass888/AirBeep) (GPL-3.0). The
original `LICENSE` is preserved. Credit to the AirBeep, AirCard and Placard
contributors for the underlying pairing, tunnel and sandbox file-access work.
ToneFit's change is dynamic, spec-matched silence generation plus a backup
hash safety gate.
