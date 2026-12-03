## v2.1.2

Unsigned IPA. Sideload with your own certificate.

2.1.2 is a correctness release: a wrong claim in the docs, a button that never
had a chance to work, and three screens that were harder to read than they
needed to be.

- **The backup folder is visible in Files, and always was.** Earlier notes said
  no install could open it. That was wrong: the build has declared
  `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` since v1.0, so
  `On My iPhone › ToneZero › ToneZeroBackups` is there — and inside
  LiveContainer it is `LiveContainer › Data › Application › <UUID> ›
  ToneZeroBackups`. The page now prints the real container path with a copy
  button instead of describing a path it had guessed.
- **"Open backup folder" is not coming back.** It never failed because of the
  path or the container: it called `UIApplication.shared.open()` on a
  `file://` directory, which iOS has no handler for, so it returned false on
  every install. iOS exposes no public API to jump into a folder, so the path
  plus the ZIP export are the honest options.
- **Backup Files is now Backup & Cache.** The silence cache moved here from
  Loopback Settings: it is something you inspect and clear, not a network
  setting. Its path, file count and age now sit next to the backup.
- **Loopback Settings lists three interfaces, not fourteen.** Wi-Fi, the tunnel
  actually carrying traffic, and the cellular data interface. Loopback,
  AirDrop, AirPlay, IPsec side channels and spare SIM planes fold away behind
  "Show all". The old list also labelled every `utun*` as a tunnel, so utun0–4
  looked as important as the one in use.
- **No Siri phrases are registered any more.** A phrase can only fire one
  intent, with nowhere to raise LocalDevVPN first, so silence failed whenever
  the tunnel was down. Phrases sharing a suffix also left Siri unable to pick
  one, listing all three instead. Build the Shortcut (Enable LocalDevVPN →
  wait → silence) and add that to Siri: the silence action is still a
  background action, so a locked screen works. All three actions remain in the
  Shortcuts library.
- **The home screen is tighter**, so the note about long recordings fits on the
  first screen instead of being cut off.

Known behaviour, not a bug: the first time-of-day automation after a reboot
runs 1–5 minutes late — iOS defers the trigger until the device is next active.

The silence path itself is unchanged: one write from the per-device cache,
about 4 seconds, in the background.

<!-- build-info -->
