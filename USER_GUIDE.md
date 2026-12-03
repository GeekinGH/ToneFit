# ToneZero User Guide

> [README](README.md) | [简体中文](USER_GUIDE_zh-CN.md) | [Technical Design](TECHNICAL_DESIGN.md)

This guide is for everyday use: pairing, backup, silencing, checking, restoring and fixing problems. For the short pitch, start with the [README](README.md). For why things work this way, see the [Technical Design](TECHNICAL_DESIGN.md).

## Before you start

- [ ] The iPhone is on **Wi-Fi** (LocalDevVPN does not work over cellular).
- [ ] **LocalDevVPN** is installed and ready to connect.
- [ ] You can pair on the device (iOS 27+) or have a pairing file generated on a computer.
- [ ] You understand that the originals should be backed up **before** silencing.

## The home screen

| Element | What it does |
|---|---|
| **Status line** | The last state ToneZero recorded — *Silenced · confirmed*, *Silenced · not confirmed after a restart*, *Silence is gone*, and so on. A small **Check** button sits on the right. |
| **Primary button** | **Silence recording tone**. After silence is applied it becomes **Reapply silence**. If a check finds the originals back, it becomes **Silence failed — tap to fix**. |
| **Second button** | **Back Up Original Tones**. Once a backup exists it becomes **Restore original tone**. |
| **Locked-screen line** | One line under the status card: *Locked-screen silence ready · cached 09:14 · 3 files*, or *not ready* with the reason. It answers "will a Shortcut work while the phone is locked" before you try. Green means yes. |
| **Change log** | A timestamped list of what happened: applied, restored, restarted, checked. |

> **There is no Airlift entry in iOS Settings.** Airlift Setup appears as a card on ToneZero's home screen **after an operation fails because pairing is missing**. Connecting to Wi-Fi alone does not show it. The normal way in is to tap **Back Up Original Tones**; if the app has no pairing record, an **Airlift Setup Required** card appears. You can also open it deliberately from **Settings (gear icon) › Pairing & Files › Airlift Setup**.

## First-run wizard

On first launch ToneZero walks through five short steps:

1. **Welcome** — what the app does and the legal notice.
2. **Environment** — Wi-Fi and loopback tunnel status, updated as you toggle them.
3. **Pairing** — pair on the device or import a pairing file.
4. **Silence** — generate and write matching silence.
5. **Finish** — ready for daily use, with an optional **Check** button.

No step waits for a backup or for an unreliable read channel. A failed attempt explains what happened and lets you continue; **Skip** in the toolbar closes the guide at any time.

You can replay it later from **Settings › About & License › Replay setup guide**.

## 1. Pair the app

### 1.1 Connect Wi-Fi

Connect the iPhone to a Wi-Fi network. Airlift Setup itself refuses to continue without Wi-Fi. Wi-Fi alone does **not** trigger the Airlift card; you still need to start a tone operation first.

### 1.2 Open Airlift Setup

On the home screen, tap **Back Up Original Tones**. If the iPhone is not paired, an **Airlift Setup Required** card appears. Tap **Open Airlift Setup**.

### 1.3 Pair on the device (iOS 27+)

1. Tap **Start pairing**. The app broadcasts and waits; the button shows “Waiting for pairing…”.
2. Open **Settings › Privacy & Security › Developer Mode › Pair with ToneZero**.
3. **Enter the unlock passcode first.** The six-dot screen wants the device passcode, not a pairing code.
4. After the passcode, the device connects and the pairing code appears **inside ToneZero**, not in Settings. Type it back into the Settings page.

> Do not wait for a pairing code on the six-dot page. Those dots are the unlock passcode. Earlier versions mistakenly concluded that on-device pairing was broken because of this.

### 1.4 Import a pairing file

Use this when on-device pairing is unavailable (for example below iOS 27):

1. On a computer, generate a **pure pairing file** with [iloader](https://github.com/nab138/iloader) or `idevice_pair` (1.2.0 works).
2. In Airlift Setup, tap **Import pairing file** and pick the file.
3. ToneZero adopts the file into its sandbox and continues.

### 1.5 Connect LocalDevVPN and verify

LocalDevVPN showing “Connected” is **not** the same as ToneZero being able to use the tunnel. ToneZero verifies it by actually reading a system container through the tunnel.

1. In Airlift Setup, tap **Open LocalDevVPN**, then tap **Connect** there.
2. Return to ToneZero and tap **Check and enter**. The screen shows the Wi-Fi and tunnel addresses.
3. If LocalDevVPN says Connected but ToneZero still cannot connect, **reboot the iPhone** and retry. A stale background tunnel state is the usual cause.
4. When it reads “Airlift Ready”, tap **Done**.

## 2. Back up the originals

On the home screen, tap **Back Up Original Tones**. This copies the current start and stop tones into the app's Documents directory (`ToneZeroBackups`). Older `AirBeepBackups` folders are migrated automatically.

Only files with an **audible waveform** are backed up. If the device is already silent, that file is not stored as an “original”, so a later restore cannot write silence back.

This is optional. If you skip it, silencing still works — change the system language once whenever you want the originals back. A saved copy just makes that a one-tap restore.

## 3. Silence the tones

Tap **Silence recording tone**. ToneZero will read the originals, detect their exact format and duration, try to rebuild the same format first, fall back to same-spec silence when needed, verify the generated file is actually silent, and then write. A backup is saved along the way when possible, but it never decides whether the write happens.

- Every required tone must be readable: silence is generated with that tone's codec, rate, channels and duration. A file in the wrong format can disable call recording.
- If a required tone cannot be read, nothing is written. Change the system language once (**Settings › General › Language & Region**) so iOS regenerates the originals, then retry.
- If ToneZero cannot generate matching silence at all, nothing is written and the error names the spec it failed on.

**Every run also keeps the bytes it wrote.** That copy is what makes a locked-screen run possible: the next time, ToneZero writes those three files in a single round trip instead of reading the originals back, so a silence that used to take about 21 seconds takes about 4. The first run on a device has no copy yet and does the full job; a run after a **language change or iOS update** does it again, because those events make iOS rebuild the tones and the old copy may no longer match.

Keep the app open until the operation finishes. A run that reuses the copy says so — “silenced from the cache, without reading them back” — and that is not a downgrade: the bytes are the ones this device already accepted.

## 4. Check the result

Tap **Check** in the status card. ToneZero reads the tone files back and measures how loud they are. It does not compare them byte-for-byte against silence it wrote itself, so silence from another tool or an earlier install counts too.

There are four outcomes:

- **Silenced** — every readable file is effectively silent; the loudest one is reported.
- **Still audible** — every file that still has sound is listed with its own level, e.g. “2 of 3 files are audible — StopDisclosure.caf −4.8 dB, StartDisclosureWithTone.m4a −5.5 dB”.
- **Partly confirmed** — everything readable is silent, but a required file could not be read or decoded. The last recorded state is left alone.
- **Could not check** — no file could be read at all, usually because the read channel is unavailable on that iOS release.

Checking stays manual on purpose. A missing change-log entry means nothing was observed, not that nothing happened. The exact threshold and why an automatic check is unsafe are in [Technical Design](TECHNICAL_DESIGN.md#verification-and-state).

### What the status line means

It is a record, not a live reading. ToneZero is not a background service; it only observes while it is open.

| Line | Meaning |
|---|---|
| *Silenced · confirmed* | Silence was written and a later check confirmed it |
| *Silenced · not confirmed* | Silence was written, but nothing has confirmed it since |
| *Silenced · not confirmed after a restart* | Same, and the device restarted afterwards — the most common way silence disappears |
| *Silence is gone* | A check found the original tones back |
| *Original tones* | Nothing is applied, or the originals were restored on purpose |

## 5. Restore the originals

Once a backup exists, the second button becomes **Restore original tone**. Tap it to write the originals back.

The same language change works even when no backup was ever saved — ToneZero only needs the originals to be back on the device.

### Listen to a backup or to the system tones

In **Settings › Pairing & Files › Backup Files**, tapping any row plays that copy, and the row shows its length and peak: `1.25 s · −12.3 dB` means the copy has sound, `2.00 s · silent` means the copy itself is a silence file.

The **System Tones Now** section on the same screen reads the three files currently installed on the device through the tunnel, and each of them can then be played. That answers "which clip does the system actually use in this language" without placing a call. Reading needs Wi-Fi, LocalDevVPN and a pairing file, takes a few seconds, and only runs when you tap the button.

## 6. Reboots and language changes

- **Reboot:** iOS re-installs the default greetings on boot. ToneZero detects the restart and says so on the home screen. Run silence again — from the app, or from a Shortcut, which now works on a locked screen. The cached copy survives a reboot (iOS swaps the file's container metadata, not its spec), so the reapply is a single write of about four seconds. The backup is still valid; you do not need to back up again.
- **The first automation after a reboot can be late.** iOS defers a time-of-day trigger until the device is next active — in practice the first run after a reboot arrives one to five minutes after the time you set, while on an ordinary day it is punctual. Nothing in the app can change that. If punctuality matters, set the automation a few minutes early or add a second one as a backstop.
- **Language change or iOS update:** iOS regenerates the tones, and the cached copy is no longer trusted. The next **locked-screen** run refuses with *the system was updated* / *the system language changed*; one unlocked run rebuilds it. This is deliberate — writing an old-format silence into a rebuilt slot can break call recording, and checking would need a read, which is the one thing a background run must not do.
- **Long calls:** the periodic reminder during a call cannot be silenced. The practical workaround is to record in segments shorter than four minutes. [Why](TECHNICAL_DESIGN.md#system-volume-vs-user-domain).

## 7. Settings you may need

- **Settings › Loopback Settings** — set a custom **Device IP** (default `10.7.0.1`) and inspect live network interfaces. Only change it if your LocalDevVPN uses a different address. The same screen has a **Silence Cache** section: its state, the file count, when it was cached, the folder it lives in, and **Forget Cached Silence**. Forgetting it costs one full run: the next silence reads the tones again and rebuilds it.
- **Settings › Runtime Log** — **View Log** shows the log on the phone, selectable, with **Copy** and **Share** in the toolbar; **Export Log** shares the same text as `tonezero-log-<date>-<time>.txt`, named in your own time zone. **Save log to disk** is off by default: events stay in memory (up to 1000 lines) and are still viewable and exportable, but nothing is written to disk. Turning it on appends across launches, which is what you want when diagnosing a reboot. **Clear Log** empties both copies and leaves a single `log: cleared from the About screen` line, so an export that starts mid-run is not mistaken for a missing one. A failed operation saves the recent events to disk automatically even when the switch is off. Exported logs redact pairing PINs, and the header says which source it came from: `mode: memory (saving off, this process only)` or `mode: disk file (saving on, spans launches)`.
- **Settings › About & License** — GPLv3 attribution, modification dates, no-warranty notice, licence link, repository and source URLs with a copy button, and **Replay setup guide**.

<a id="migrating-from-tonefit"></a>

## 8. Migrating from ToneFit

ToneZero uses a new bundle ID (`com.tonezero.app`), so iOS treats it as a new app and does not carry over old backups or state. Hand it off once:

1. In the old ToneFit, export a ZIP from **Settings › Pairing & Files › Backup Files** to keep the originals and pairing file.
2. Install and open ToneZero. In the wizard's pairing step, import that pairing plist (or pair again from scratch).
3. Switch the system language once so iOS regenerates the original tones, then tap **Back Up Original Tones** in ToneZero.
4. Silence → check → place a test call. Once confirmed, uninstall the old ToneFit.

## 9. Troubleshooting

| Symptom | What to do |
|---|---|
| Stuck on six dots, or “Waiting for pairing…” with no code | That page wants the **unlock passcode**, not the pairing code. Enter the passcode, then the pairing code appears inside ToneZero. If it still fails, import a computer-generated pairing file. |
| “System version not verified” card | Tap **Continue Anyway** to allow this session only. Real operations decide whether the tones are reachable. |
| “Wi-Fi Required” card | Connect to Wi-Fi. Backup, silence, restore and check all stop without it. The card clears once Wi-Fi is up. |
| “Loopback Tunnel Required” card | Open LocalDevVPN, tap Connect, then return to ToneZero. Wi-Fi alone is not enough. |
| “The loopback tunnel is not responding” | The tunnel exists but ToneZero cannot reach the device through it. Reconnect LocalDevVPN, or **reboot the iPhone**, then retry. If the tunnel address is on an unexpected subnet, set the correct Device IP in **Loopback Settings**. |
| How do I refresh Wi-Fi and the tunnel in setup step 2 | Both rows follow the interfaces while the screen is open, so there is no button to press. Pairing happens in step 3, and probing the tunnel before a pairing exists could only answer "not paired yet". If a row stays disconnected, confirm Wi-Fi is on and LocalDevVPN is connected. |
| The system language is Chinese but the start tone is still English | ToneZero did not cause this. Use **Settings › Pairing & Files › Backup Files › System Tones Now** to read and play the files: on some iOS releases the Chinese voice pack only translated the stop tone, and both start-tone files are English recordings. The backup faithfully stores what is on the device, and silencing still works. A Chinese start tone can only arrive with a system voice-pack update. |
| Cannot find Airlift Setup | It is not in iOS Settings. Use the home-screen card after a failed operation, or **Settings › Pairing & Files › Airlift Setup**. |
| LocalDevVPN says Connected but ToneZero cannot connect | See the previous row. You can also tap **Check and enter** in Airlift Setup to verify the tunnel on its own. Reboot and retry if it persists. |
| An automation fails while locked with `The request to open "com.tonezero.app …" failed` | That is the **check** or **restore** action, or a Shortcut that opens the app: both read the tones, so iOS must bring ToneZero forward and will not do it on a locked screen. Use **Silence** instead — it runs in the background. See [chapter 10](#siri-shortcuts-and-url-scheme). |
| A locked-screen silence says the cache is not usable | Either no unlocked run has happened yet, or the system was updated / the language changed since the last one. Unlock, open ToneZero, tap **Silence** once — about 21 seconds the first time — and the locked path works again. The home-screen line says which of the two it is. |
| The automation ran a few minutes after the time I set (usually after a reboot) | iOS defers time-of-day triggers until the device is next active, so the first run after a reboot arrives late while ordinary days are punctual. Nothing in the app can pull it forward; set the automation a few minutes early, or add a second one as a backstop. |
| Silence reports success but nothing was verified | A locked-screen run (and a manual run that reuses the cache) writes without reading back, so it can only report that the write succeeded. Run **Check** with the screen unlocked when you want confirmation — it is the only action that measures the result. |
| A failed background run left nothing in the log | The log lives in memory unless **Save log to disk** is on, and a process the system ended takes its memory with it. Turn the switch on before testing a reboot or an automation, then export afterwards; the entry is written as it happens, not at the end. |
| Backup fails with an English voice pack and the log says `Unsupported tone format: lpcm` | Older builds only knew how to re-encode Opus/AAC. Update to this build: backup, restore and check use the decoded waveform, so an LPCM CAF no longer blocks them. If silencing then reports that it cannot generate silence with the same spec, export the run log and report the issue — the message includes the original spec and why both attempts failed. No tone was written and your backup is untouched. |
| Tones are audible again after a reboot | iOS re-installed the defaults. Tap **Check**, then reapply silence. The backup is still valid. |
| Check says no tone file could be read | The tunnel was fine, but this iOS release did not expose the read channel. Retry later; if it persists, judge by a test call and confirm recording still works. |
| Check says the result is only partial | A required file could not be read or decoded. ToneZero will not claim a verified silence on partial evidence; run the check again. |
| A card says a tone file is missing | Reading moves each tone out of its system folder and writes it back. When that write-back fails, ToneZero puts the local backup copy back and says so: that file is the original audio again, so run **Check** and apply silence again. If there was no backup to put back, change the system language once so iOS regenerates the tones, then back up again. |
| Silencing says the tones are already silent | The tones on this device were silenced by something else or an earlier install, so there is no original to copy. Silencing reports that state instead of claiming a fresh change. To get the originals back, change the system language once (Settings › General › Language & Region); back them up afterwards if you want a one-tap restore. |
| I have an old backup — how do I put it back | There is no import button any more. On a normal install, place the three files in `ToneZero/ToneZeroBackups` and tap **Back Up Original Tones** to refresh the state. Inside a container-based loader the folder route is unavailable, so use the system language change instead. |
| Why does it refuse to silence sometimes | Not because of a backup — because a required tone could not be read. Silence is generated with each original’s exact spec, so an unreadable original cannot be safely replaced. Change the system language once, let iOS regenerate the tones, then retry. |
| I installed through LiveContainer and cannot find the backup folder | A container-based loader does not expose the app in Files, so the folder route does not apply and the system file picker cannot complete an import there. Restoring needs a system language change. Also note LiveContainer’s data goes away with LiveContainer itself, so export the ZIP somewhere else from time to time. |
| The home screen says "This iOS release cannot be used" | Apple closed the AirTraffic file channel in iOS 27.2 beta 3 (beta 1 and beta 2 still work). Nothing can be written outside Media any more, and the write that used to put a tone back is the same channel, so ToneZero refuses every operation — reads included, because a read moves a tone out of its folder and could not return it. The tone files are left exactly as they are. |
| I already applied silence, then updated to iOS 27.2 | Change the system language once (Settings › General › Language & Region). iOS rebuilds the tone files itself, and that path needs no exploit, so it still works. ToneZero cannot do it for you on beta 3 or later: it can neither read nor write there. Beta 1 and beta 2 are unaffected. |
| Two phones on the same version behave differently | 27.2 beta 1 (24B5084k) and beta 2 (24B5089g) still work, beta 3 (24B5099f) and later do not, and all report 27.2.0 — the version number cannot tell them apart. ToneZero allows beta 1/2 by exact build match; Settings and the log show the build, which is what a bug report needs. |
| Tapping Check twice does not read twice | A complete read is reused for ten minutes, and dropped by any write or when the app is reopened, so repeated checks and the preview do not move the files again for the same answer. |
| Lost backups | Change the system language once (Settings › General › Language & Region). iOS regenerates the originals; back them up afterwards if you want one-tap restore. |
| The periodic chime still sounds in a long call | That is expected. See [Technical Design](TECHNICAL_DESIGN.md#system-volume-vs-user-domain); record in segments under four minutes. |

<a id="siri-shortcuts-and-url-scheme"></a>

## 10. Siri, Shortcuts and the URL Scheme

ToneZero exposes three device actions to Siri, Shortcuts and URLs. They run through the same queue and the same preflight as the on-screen buttons (Wi-Fi, loopback tunnel, pairing, system version), so a Shortcut can never collide with a screen tap.

**The three actions**

| Action | What it does | Foreground? |
|---|---|---|
| **Check call-recording announcement** | Reads the tones back and measures the waveform; reports silent, audible or unreadable | Yes — it reads |
| **Silence call-recording announcement** | Writes the silence a previous run already generated for this device, in one write | **No** — runs on a locked screen |
| **Restore call-recording announcement** | Puts the originals back from the app's backup | Yes — it reads first |

**Siri phrases** (both languages are registered; say either)

- "Check the call-recording announcement in ToneZero" / "ToneZero 检查录音提示音"
- "Silence the call-recording announcement in ToneZero" / "ToneZero 去掉录音提示音"
- "Restore the call-recording announcement in ToneZero" / "ToneZero 恢复录音提示音"

**Adding them in Shortcuts**

1. Open **Shortcuts** → **+** → search for **ToneZero** or **recording announcement**.
2. Every action is its own entry and the title is the whole name: **Check call-recording announcement**, **Silence call-recording announcement**, **Restore call-recording announcement**. **Silence** is the one to use in automations.

**A run that actually works still needs LocalDevVPN first**

The tunnel belongs to LocalDevVPN; ToneZero does not start it. A Shortcut holding only the silence action fails because the tunnel is not up. The order is:

1. **Open App** → **LocalDevVPN**.
2. **Wait** 1–2 seconds. When LocalDevVPN is already connected this only costs the two seconds.
3. **ToneZero** → **Silence call-recording announcement**.

The screen now flashes once — to LocalDevVPN and straight back — because tone silence no longer opens ToneZero. Check and restore still bring the app forward: they read the tones, and a read that gets suspended halfway leaves a file outside its folder.

> If LocalDevVPN cold-starts on its **Connect** button instead of connecting by itself, the first run still needs one manual tap. Once connected the tunnel stays up until a reboot, and the first run after a reboot needs the tap again.

**What silence needs before it can run in the background**

Silence writes the same three files a previous run already produced for this device, so it must have something to write. The home-screen line tells you:

- **ready** — a cache exists and matches this OS build and system language, so a locked run can go ahead;
- **not ready · tap Silence once with the screen unlocked** — no cache has been written on this device yet;
- **not ready · the system was updated** / **the system language changed** — the cache is from before a rebuild of the tones, and using it could break call recording.

A locked run never falls back to reading. If the cache is unusable it refuses and says why, because reading is exactly what a background run cannot afford to be interrupted in the middle of.

**What an action returns**

Every action returns **two lines of text**:

```
Success
The recording tones were silenced.
```

Line 1 is **Success** or **Failed** and nothing else; line 2 is the same sentence the app shows — a background silence reports *The recording tones were silenced (quick mode).*, check reports its measurement (how many files, the loudest peak), and a failure reports the reason. Siri reads line 2 only, so it never says "Success" out loud. A Shortcut gets both lines, so:

- drop the variable straight into **Show Notification** and the status and the reason arrive together;
- to branch, **Split Text** on newlines, compare item 1 with `Success`, and use item 2 as the notification body;
- a failure is a *return value*, not a thrown error, so the Shortcut is never interrupted and the notification after it always goes out.

**Charging / scheduled auto-silence**

1. Open ToneZero once and tap **Silence** with the screen unlocked, so a cache exists. The home-screen line should turn green.
2. Shortcuts → **Automation** → **+** → choose **Charger** or **Time of Day** (e.g. 4 AM).
3. Build the sequence above: Open LocalDevVPN → Wait → ToneZero Silence. **Run Immediately** is fine now — the silence action does not need the screen.
4. Done — tones restored by the system get re-silenced on the next trigger, and the notification reports *quick mode*.

**What still needs an unlocked screen**

- **Check and restore.** Both read the tones, and iOS will not bring an app forward while locked: `The request to open "com.tonezero.app …" failed`. Turn on **Notify When Run** and tap the notification after unlocking, or keep **Ask Before Running** and confirm then.
- **The very first silence on a device**, and the first one after a language change or iOS update, because there is no usable cache yet. After that the locked path works.
- **The first automation after a reboot arrives late** — one to five minutes after the set time in testing, while ordinary days are punctual. iOS defers the trigger until the device is next active. Set the time a few minutes early, or add a second automation as a backstop.

**URL scheme** (for "Open URL" launchers, bookmarks and similar)

```
tonezero://check
tonezero://silence
tonezero://restore
```

**Calling it inside LiveContainer**

A guest cannot register intents, but it does receive forwarded URLs. Use LiveContainer's launch link with the `tonezero://…` URL Base64-encoded into `open-url`:

```
livecontainer://livecontainer-launch?bundle-name=com.tonezero.app.app&open-url=dG9uZXplcm86Ly9jaGVjaw%3D%3D
livecontainer://livecontainer-launch?bundle-name=com.tonezero.app.app&open-url=dG9uZXplcm86Ly9zaWxlbmNl
livecontainer://livecontainer-launch?bundle-name=com.tonezero.app.app&open-url=dG9uZXplcm86Ly9yZXN0b3Jl
```

`bundle-name` must keep the `.app` suffix (`com.tonezero.app.app`). This path can only start the action: the result appears inside ToneZero and is not handed back to the Shortcut, because a guest has no intent return value — so no success/failure notification is possible there.

A URL always opens the app, so **this route cannot work on a locked screen** — tested on a real device: the launcher link does nothing while locked and no `url:` line reaches the log. Inside a container, silence has no background path at all; the app-level background run belongs to the AppIntent, which a guest never registers.

**Five things to know up front**

- **A system-level install is required** for anything automatic. Intents, Siri phrases and the `tonezero://` scheme are registered with iOS when the app is installed. Inside LiveContainer the app runs as a guest of the host and is never registered, so Shortcuts and Siri cannot see the three actions and the URL scheme will not open it — use the in-app buttons there, or the launch links above, and expect to be unlocked.
- **Silence runs in the background; check and restore do not.** A locked-screen silence writes the cached copy in about four seconds. Check and restore read the tones, so they still need the app on screen.
- Wi-Fi, the **LocalDevVPN** loopback tunnel and an imported pairing file must be ready before the trigger — that is why the sequence needs two apps. A run with no Wi-Fi or no tunnel is refused before anything is written.
- **The first run on a device, and the first after a system update or language change, needs an unlocked screen** to rebuild the cache. Everything after that works locked.
- During pairing the PIN is also posted as a **local notification**: you are inside Settings typing it, so the app screen is not visible. The first time asks for notification permission; denying it does not break pairing — the PIN still shows in the app.

The AppIntents, Siri phrases, URL scheme and pairing-code notification are adapted from [AirliftSilence-iOS](https://github.com/YiHoooong/AirliftSilence-iOS) (MIT; full notice in [Vendor/AirliftSilence-iOS/LICENSE](Vendor/AirliftSilence-iOS/LICENSE)).
