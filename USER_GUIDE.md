# ToneZero User Guide

> [README](README.md) | [简体中文](USER_GUIDE_zh-CN.md) | [Technical Design](TECHNICAL_DESIGN.md)

ToneZero does one thing: it replaces the **two beeps at the start and end of a call recording** with silence, while recording keeps working.

It is a sideloading tool that edits system sound files, so it needs two things first: **LocalDevVPN**, which provides the file channel, and one **pairing**, which gives ToneZero permission to use it. That sounds like a lot, but it is a one-time setup — after that it is one tap.

## Three things to know before you start

- **Only the start and end beeps are silenced.** The periodic tone during a long recording sits on a read-only system volume and cannot be changed. To stay quiet, keep each recording under four minutes.
- **The other party no longer hears "this call is being recorded".** In some places the law requires that notice; removing it may be illegal. Use this only where it is allowed, and judge that yourself.
- **Uninstalling or reinstalling ToneZero deletes the backup and the pairing.** Export a ZIP first if you want a copy.

---

## 1. What it does

| Feature | In one line |
|---|---|
| **Silence** | Replaces the two beeps with equal-length silence. About 21 s the first time, about 4 s after that. |
| **Check** | Reads the files back and measures them, and tells you silent or audible. About 21 s. |
| **Restore** | Writes the backed-up originals back, one tap. |
| **Locked-screen silence** | With a Shortcut it runs on a locked screen, on a schedule, or when charging — about 4 s. |
| **Preview** | Plays the backup copy, or the tones the device is using now, without making a call. |

## 2. What you need

- **An iPhone or iPad** running **iOS 18.0 – 27.2 beta 2**. From 27.2 beta 3 Apple closed the channel ToneZero uses; installed there, it says so and refuses to work.
- **Wi-Fi** — the LocalDevVPN channel does not work over cellular.
- **LocalDevVPN**: it provides the channel. ToneZero does not open it for you.
- **A pairing**: on iOS 27 and later you can pair on the device; on earlier versions you need a pairing file generated on a computer.
- **A sideloading tool**: SideStore, AltStore, Feather or LiveContainer, signing with your own certificate.

## 3. Installing

### Option A: add the source (recommended — you get updates)

Add this URL to the source list in SideStore, AltStore, Feather or LiveContainer:

```
https://raw.githubusercontent.com/GeekinGH/ToneZero/main/altstore-source.json
```

ToneZero then appears in your signing tool and shows new releases there. You can also copy it from **ToneZero › Settings › Repository & Updates › Copy source URL**.

### Option B: download the IPA

1. Open [Releases](https://github.com/GeekinGH/ToneZero/releases) and download the latest `ToneZero-v*-unsigned.ipa`.
2. Sign and install it with your own certificate.
3. Open ToneZero — a five-step wizard starts.

The IPA is unsigned and not on the App Store; your signing tool re-signs it with your certificate.

### Option C: inside LiveContainer

It installs like any other app, but be clear about the limits: **a guest inside a container is not registered with iOS**, so locked-screen automation does not work and Siri can only reach it through a link. See [chapter 8](#in-livecontainer).

## 4. First run: five minutes

1. **Connect to Wi-Fi** and open LocalDevVPN, then tap Connect.
2. **Open ToneZero** and follow the wizard: environment → pairing → silence.
3. **Pair** — the step people get stuck on; see below.
4. **Silence**: tap the main button and let it finish. About 21 seconds the first time; do not leave the app.
5. **Make a test call**: record ten seconds and listen for the beep. It is the only way to confirm what you hear.
6. Back in the app, the status line should read **Silenced**. Tap **Check** if you want to be sure.

### Pairing: those six dots want your unlock passcode

1. In ToneZero tap **Start pairing**; the button changes to "Waiting for pairing…".
2. Open **Settings › Privacy & Security › Developer Mode › Pair with ToneZero**.
3. That screen asks for your **unlock passcode** first — the six dots are the lock screen code, not a pairing code.
4. Only then does the device connect, and **the pairing code appears inside ToneZero** (not in Settings). Type it back into Settings.

> Do not wait for a pairing code on that screen; it never appears there. Below iOS 27 there is no such screen — generate a pairing file on a computer with [iloader](https://github.com/nab138/iloader) or [idevice_pair](https://github.com/jkcoxson/idevice_pair) and import it in ToneZero.

### Why a backup is worth having

The backup is optional, but **locked-screen silence requires one**: that path never reads back, so if a write goes wrong the backup is the only way home. Without one it refuses and asks you to silence once in the app.

Tap **Back Up Original Tones** once; the button then becomes **Restore original tone**.

## 5. Everyday use

The home screen runs top to bottom: title, a three-step indicator (backup → silence → check), any card that needs you, the status card, two buttons, and the change log.

| Where | What it tells you |
|---|---|
| **Status line** | The last recorded result, with a small **Check** on the right. |
| **Main button** | "Silence recording tone", then "Reapply silence" once it has been applied. |
| **Second button** | "Back Up Original Tones" with no backup, "Restore original tone" once there is one. |
| **Locked-screen line** | The bottom line of the status card: whether a locked-screen run can work right now. |
| **Change log** | Time and result of each run. |

### Reading the status line

| Shows | Means |
|---|---|
| Silenced | Written, and a check confirmed it |
| Silenced · unconfirmed | Written, never checked afterwards |
| Silenced · unconfirmed after restart | Same, and the phone restarted since — the usual reason the beeps come back |
| Silence lost | A check found sound again; tap the main button |
| Original tones | Never silenced, or restored |

The status line is a **record**, not a live reading. ToneZero is not a background service; it only looks when you open it or a Shortcut calls it.

### What the locked-screen line means

- **Green "Locked-screen silence ready · cached 09:14 · 3 files"**: a locked run will work, about 4 s.
- **Grey "Not ready · silence once with the screen unlocked"**: this device has never produced a cache.
- **Grey "Not ready · system updated" / "system language changed"**: the cache predates the rebuilt tones. Redo it once, unlocked.

### Check, restore, change log

- **Check** reads the files back and measures them. It does not compare bytes against what ToneZero itself wrote, so silence from another tool counts too. It reports how many files and the loudest peak.
- **Restore** writes the backed-up originals back. With no backup it says the originals are already in place — a system language change also makes iOS rebuild them.
- **Change log** is just a list. A missing entry means it was not observed, not that it did not happen.

## 6. Letting it silence by itself

A restart or a system update can bring the beeps back. Rather than tapping every time, let a Shortcut do it on a schedule.

### Step 1: run it once inside the app

The locked-screen path never reads; it writes the silence a previous run already produced. So something has to exist first:

1. Unlock, open ToneZero, tap **Silence recording tone** (about 21 s).
2. When the line on the home screen turns **green**, the cache is ready.

This is a one-time step, and a restart does not invalidate it (a restart changes file timestamps, not the audio format). **A language change or an iOS update does** — redo it once after either.

### Step 2: build the Shortcut

1. Open **Shortcuts** and tap **+**.
2. Add **Open App** and choose **LocalDevVPN**.
3. Add **Wait** and set it to **2 seconds** (LocalDevVPN needs a moment when it starts cold).
4. Add **Silence announcement** from ToneZero.
5. Name it, for example "Silence tones", and save.

The order matters: with no channel up, the silence step is refused before anything is written. You can add **Close App** (LocalDevVPN) at the end to shut the channel again; it is optional.

> The screen flashes: it jumps to LocalDevVPN and comes back. That is expected — opening an app necessarily brings its interface forward.

### Step 3: attach it to a time or a charger

1. Shortcuts → **Automation** → **+**.
2. Choose **Time of Day** (say 6:30 daily) or **Charger** (when power connects).
3. Choose **Run Immediately** rather than "Ask Before Running".
4. Pick the Shortcut you just made, or assemble the same two actions here.
5. Turning **Ask Before Running** off is the part that matters: with it on, a locked screen just posts a prompt and waits for a tap.

### Step 4: confirm it actually ran

A notification arrives: "recording tones silenced (fast path)". "Fast path" means it used the cache and took about four seconds.

You can also watch **Settings › Runtime Log › View Log**: every run starts with `intent: silence`, followed by its timing.

### When you still need to unlock

- **The first run on this device**, and the first after a **language change or iOS update**: there is no usable cache yet. One unlocked run fixes it.
- **The first automation after a restart runs late** — measured 1–5 minutes late, while normally it is on time. iOS defers a missed time trigger until the device is next active; nothing inside ToneZero can change that. Set the time a few minutes early, or add a second time as a backstop.
- **Check and restore** need to read the files, and a locked screen cannot bring an app forward. Keep them out of locked-screen automations.

## 7. Saying it to Siri<a id="siri-shortcuts-and-url-scheme"></a>

Once installed:

| Say | Result |
|---|---|
| **"ToneZero mute"** | Silences the tones |
| **"ToneZero check"** | Checks the current state |
| **"ToneZero restore"** | Restores the originals |

Longer forms work too, e.g. "ToneZero mute tones" — both are registered, so a mishear has a second option.

**Nothing happens the first time?** The phrases are registered with the system at install, and after an update the index is rebuilt — usually within minutes, occasionally only after opening the app or restarting the phone. Check that ToneZero is still installed (your signing tool may have dropped it), then wait a little.

## 8. Inside LiveContainer<a id="in-livecontainer"></a>

A guest inside a container is not registered with iOS, so Shortcuts and Siri **cannot see** the three actions. Use a link to call it instead:

```
livecontainer://livecontainer-launch?bundle-name=com.tonezero.app.app&open-url=dG9uZXplcm86Ly9zaWxlbmNl
livecontainer://livecontainer-launch?bundle-name=com.tonezero.app.app&open-url=dG9uZXplcm86Ly9jaGVjaw%3D%3D
livecontainer://livecontainer-launch?bundle-name=com.tonezero.app.app&open-url=dG9uZXplcm86Ly9yZXN0b3Jl
```

Those are **silence / check / restore**. Put one in a Shortcut's **Open URL** action to attach it to charging or a schedule; add that Shortcut to Siri and you can trigger it by voice.

Three limits, up front:

- **It always opens the app.** A link cannot run in the background, so it only works unlocked and the screen switches.
- **On a locked screen nothing happens at all.** Measured on a device: the app does not start and the log records nothing. That is the system, not a setting.
- **No result comes back.** There is no return value inside a container; the outcome stays in the app.

## 9. When something goes wrong

| Symptom | What to do |
|---|---|
| The pairing screen sits on six dots or "Waiting for pairing…" with no code | It wants your **unlock passcode**. The code appears in ToneZero afterwards. If it still fails, import a pairing file made on a computer. |
| The home screen asks for Wi-Fi | Connect to Wi-Fi. Every operation needs it; the card clears itself. |
| The home screen asks for the loopback tunnel | Open LocalDevVPN, tap Connect, come back. Wi-Fi alone is not enough. |
| The tunnel does not respond | Disconnect and reconnect LocalDevVPN, or restart the phone. On an unusual subnet, change the device IP in **Settings › Loopback Settings**. |
| The app says this iOS release cannot be used | From 27.2 beta 3 Apple closed the channel; ToneZero refuses every operation and leaves the files alone. To get the originals back, change the system language once and let iOS rebuild them. |
| Silence fails, saying a tone could not be read | Silence must match the original's exact spec, so it will not write blind. Change the system language once and retry. |
| Silence reports success without verifying | A locked run and a cached manual run only write; they can only report "written". Tap **Check** with the screen unlocked to confirm. |
| The locked run says the cache is unusable | Unlock, open the app, silence once to rebuild it. The home line says whether it was never built or was invalidated by an update. |
| An automation ran minutes late | The first one after a restart does that; iOS defers the trigger until the device is active. Set it a few minutes early, or add a second time. |
| A locked automation fails with `The request to open … failed` | That is **check** or **restore**, or a leftover "Open App" step. Use the silence action. |
| The beeps came back after a restart | Expected. Silence once; the cache still works, about 4 s. |
| Where is the backup? Files cannot find it | It lives inside ToneZero's own storage, and no install can open that folder in Files. Export a ZIP from **Pairing & Files › Backup Files** to keep a copy. |
| What to do before uninstalling | Export the ZIP from **Pairing & Files › Backup Files** — it holds the originals and the pairing file. Uninstalling deletes both. |
| No backup folder inside the container either | Same story; export a ZIP somewhere outside. |
| The periodic tone still plays during a long recording | It sits on a read-only volume. Keep recordings under four minutes. |

## 10. Common questions

**Does it affect recording?** No. The silent file is generated with the original's codec, sample rate, channels and duration, so it is the same length; recording does not depend on what those two files contain.

**Can the other party tell?** They no longer hear the beeps, so they are not told the call is being recorded. That is the feature and the legal risk at once — see the third point at the top.

**How do I get the originals back?** With a backup, tap **Restore original tone**. Without one, change the **system language** once (Settings › General › Language & Region) and iOS rebuilds them.

**Why do they come back after a restart?** iOS re-installs the default tones at boot. Silence once more — this time about four seconds.

**Does updating the app lose anything?** No: backup, pairing and cache stay. Updating iOS or changing the language does invalidate the cache, so one unlocked run is needed.

**Is anything private in the log?** It records device operations and timings, and pairing codes are redacted on export. It is memory-only by default and disappears when the app exits.

**New phone?** Pair again there; the tones are generated for that device. Export a ZIP from the old one first if you want a copy.

## 11. Want the reasoning?

Why the fast path never reads, why a system update forces a rebuild, why reading has to happen in the foreground — that is all in the [Technical Design](TECHNICAL_DESIGN.md). Everyday use does not need it.

<a id="migrating-from-tonefit"></a>

## Appendix: migrating from ToneFit

ToneZero uses a new bundle id (`com.tonezero.app`), so iOS treats it as a new app and nothing carries over.

1. In the old ToneFit, export a ZIP from **Settings › Pairing & Files › Backup Files** — originals and pairing file.
2. Install ToneZero and import that pairing file in the wizard (or pair again).
3. Change the system language once so iOS rebuilds the tones, then tap **Back Up Original Tones**.
4. Silence → check → make a test call, then delete the old ToneFit.
