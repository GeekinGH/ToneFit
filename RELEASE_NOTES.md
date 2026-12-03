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

<!-- build-info -->
