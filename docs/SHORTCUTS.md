# Shortcuts: let ToneZero silence by itself

> [User Guide](../USER_GUIDE.md) | [简体中文](SHORTCUTS_zh-CN.md) | [README](../README.md)

This page covers one thing: building the "scheduled / locked-screen silence" Shortcut, and confirming that it ran. It takes about thirty seconds once, and never again.

## Why there is no one-tap import link

Apple removed "Allow Untrusted Shortcuts" in iOS 15. As a result:

- a `.shortcut` file hosted in a repository opens with "Unable to open the shortcut";
- the old `shortcuts://import-workflow?url=` endpoint fails the same way;
- the only one-tap route left is an **iCloud share link**, and that has to be created by a person signed into their own Apple ID.

So what follows is the **action order** instead. Three steps: following them is faster than hunting for a link, and no one's Apple ID is involved.

## The order

```
1  Open App      →  LocalDevVPN
2  Wait          →  2 seconds
3  Silence announcement  →  ToneZero
4  (optional) Close App  →  LocalDevVPN
```

The order is not cosmetic: step 3 writes through the LocalDevVPN channel. With no channel up it is refused before anything is written, and nothing about the beeps changes.

## Step by step

1. Open **Shortcuts** and tap **+**.
2. Tap **Add Action**, search **Open App**, and choose **LocalDevVPN**.
3. Tap **+** again, search **Wait**, set it to **2 seconds**.
4. Tap **+** again, search **ToneZero**, and pick **Silence announcement**.
5. Name it in the top right — say "Silence tones" — and save.

Then attach it to an automation:

1. Shortcuts → **Automation** → **+**.
2. Choose **Time of Day** (6:30 daily, for example) or **Charger**.
3. Choose **Run Immediately** and make sure **Ask Before Running** is off.
4. Point it at the Shortcut you just saved.
5. Done.

## Screenshot list

Four device screenshots belong in `docs/shortcuts/`:

| File | What to capture |
|---|---|
| `01-actions.png` | The Shortcut editor with the three actions in order |
| `02-automation.png` | Automation → new → choosing "Time of Day" |
| `03-run-immediately.png` | The "Run Immediately" / "Ask Before Running" screen |
| `04-notification.png` | The "recording tones silenced (fast path)" notification |

Once they are in place each step gains its image; until then the written steps stand on their own.

## Confirming that it ran

- **Watch for the notification**: "recording tones silenced (fast path)" means the cache path ran, about four seconds. If it says the app needs one silence first, the cache has not been built yet.
- **Watch the log**: ToneZero › Settings › Runtime Log › View Log. Every run starts with `intent: silence`, followed by `silence-fast › cache … + write …`.

## Things that trip people up

- **Two seconds is not enough**: LocalDevVPN starts cold. Raise the wait to five seconds.
- **A locked run fails with `The request to open … failed`**: the automation holds **check** or **restore**, or a foreground step other than "Open App". Keep only **Silence announcement**.
- **The first run after a restart is 1–5 minutes late**: iOS defers a missed trigger until the device is next active. Set the time earlier, or add a second time.
- **A locked run fails after a language change or iOS update**: the cache was invalidated. Unlock, open the app, silence once; then it works again.
- **A container (LiveContainer) has none of these actions**: a guest is not registered with iOS. Use **Open URL** with a [container link](../README.md#inside-livecontainer), and only while unlocked.
