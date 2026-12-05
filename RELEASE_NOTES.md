## v2.1.4

Unsigned IPA. Sideload with your own certificate.

2.1.4 reads all three call-recording tones in **one** AirTraffic session instead
of three. The point is safety, not just speed: a tone spends less time outside
its system folder.

- **Batch read with one transaction.** The native core adds `al_exploit_read_files`,
  which moves out, reads and writes back all three tones inside a single tunnel
  session. A file that is absent or fails to come back is reported in its own
  slot, so a missing optional `StartDisclosure.caf` does not sink the other two.
  If any recovered file cannot be written back, the core writes **every** byte
  it recovered back in one batch before failing; ToneZero then repairs all
  tones from the local backup instead of starting another read that could move
  a file on top of a missing one. A full run drops from seven device round trips
  to four, and measured read time fell from about 21 s to 9–10 s on a test
  device. Older native libraries are detected and keep the original per-file
  reads.
- **The "beep" wording was wrong.** What ToneZero silences is the spoken
  disclosure — "This call will be recorded" — heard by both sides. The timer-like
  "du du du" and the short "dang" at the start, and the recurring tone in a long
  call, are outside the files this app can change and remain audible. The README
  and Technical Design now say so.
- **Screenshots load faster.** Fifteen images were resized and converted to
  WebP; the set is about 77% smaller. The three LiveContainer links are now
  separate, tappable-to-copy blocks labelled silence / check / restore.
- **Attribution expanded.** The README and Technical Design now state that the
  AirliftFFI native core comes from AirCard-iOS (MIT), that ToneZero keeps its
  changes as an additive patch rather than a fork, and that CI rebuilds it from
  a pinned commit.

Nothing else changed. The background silence path is still one write from the
per-device cache, about four seconds. No Siri phrases are registered; use your
own Shortcut.

Known behaviour, not a bug: the first time-of-day automation after a reboot
runs 1–5 minutes late — iOS defers the trigger until the device is next active.

<!-- build-info -->

## v2.1.3

Unsigned IPA. Sideload with your own certificate.

2.1.3 fixes one wrong status indicator on the home screen.

- **The "locked-screen silence ready" line no longer shows green when it would
  refuse.** It used to look only at the silence cache. The background write
  also needs a usable original backup, so deleting the backup in Files left a
  valid cache, a green indicator and a Shortcut that failed with "no usable
  original backup". The indicator now requires both conditions, and says
  "no usable original backup" when the cache is fine but the backup is not.
  Network state is deliberately not part of this line: the locked-screen
  Shortcut raises LocalDevVPN before the action runs.

Nothing else changed. The silence path is still one write from the per-device
cache, about four seconds, in the background. No Siri phrases are registered;
use your own Shortcut.

Known behaviour, not a bug: the first time-of-day automation after a reboot
runs 1–5 minutes late — iOS defers the trigger until the device is next active.
