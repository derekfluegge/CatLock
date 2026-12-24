# 🐱 CatLock for macOS

The Mac version of CatLock. Press **Control+Esc** to lock your keyboard, mouse and trackpad, and **Control+Esc** again to unlock. While it's locked, the same orange tabby wanders around your screen: it licks, stretches, swats at flies, jumps, naps and now and then gets spooked.

CatLock lives in the **menu bar** (cat face, with a padlock while locked). It has no Dock icon.

## Build it

You need the free Xcode Command Line Tools. You don't need the full Xcode app.

```bash
xcode-select --install     # once, if you don't have them yet
cd mac
bash build.sh
open CatLock.app
```

`build.sh` produces:

- `CatLock.app`: a universal app for both Apple silicon and Intel Macs, macOS 11 or later. Drag it to Applications if you like.
- `CatLock-mac.zip`: the same app, zipped for sharing.

## First run: grant Accessibility permission

macOS doesn't let any app block the keyboard and mouse until you allow it:

1. Open CatLock. macOS asks for Accessibility access. Click **Open System Settings**. You can also use **Open Accessibility Settings…** in CatLock's menu bar menu.
2. Under **Privacy & Security → Accessibility**, switch **CatLock** on.
3. That's it. CatLock notices within a couple of seconds, with no restart needed. **Lock now** in the menu becomes clickable.

> **Rebuilt the app?** macOS ties the permission to that exact build. After running `build.sh` again, select CatLock in the Accessibility list, remove it with **−**, then open the new CatLock and allow it again.

## Using it

- **Control+Esc**: lock, and lock again to unlock. You can also use **Lock now** in the menu bar menu.
- While locked, keys, clicks, scrolling and trackpad gestures are blocked and the pointer is frozen in place.
- **Failsafe:** CatLock unlocks by itself after **30 minutes**, just in case. To change that, edit `failsafeMinutes` at the top of `CatLock.swift` (0 turns it off) and rebuild.
- **Cat color** (menu bar menu): **Orange** or **Black**. The black cat has yellow eyes and a soft outline, so it shows up on dark backgrounds.
- **Movie mode (no cat)** (menu bar menu): lock without the cat. The "Locked" banner shows for a few seconds and then nothing covers the screen. The failsafe still applies.
- Both choices are remembered between runs.
- **Quit CatLock** in the menu bar menu turns it off completely.

### If you ever get stuck

- The failsafe unlocks after 30 minutes.
- Pressing **Control+Esc** is checked before anything else, so it should always work.
- As a last resort, hold the power button to restart.

## Sharing it with other Macs

Send `CatLock-mac.zip`. Because the app isn't signed with an Apple Developer ID, macOS will refuse to open it the first time with a message like *"Apple could not verify CatLock…"*. To open it anyway:

1. Try to open it once, and click **Done** or **OK** on the warning.
2. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to the CatLock message.
3. Then grant Accessibility permission as above.

Getting rid of that warning entirely means signing and notarizing with an Apple Developer account, which costs $99 a year.

## Known limits

- **Password fields:** while a password field has focus, macOS's Secure Input keeps keystrokes away from all apps that watch the keyboard, including CatLock. So in that one case keys may still reach the password field.
- **Some system gestures** and special keys may still be handled by macOS itself, like Mission Control swipes or the Touch ID / power button.

## Tweaking the cat

Same as the Windows version. The timings are at the top of the `CatView` class in [`CatLock.swift`](CatLock.swift), with 30 frames = 1 second. The lock combo is `comboKeyCode` / `comboText` at the very top. Control is always part of the combo.

## Files

| File | Purpose |
|---|---|
| `CatLock.swift` | The whole app: menu bar item, input blocking, shield, banner and the cat |
| `Info.plist` | App bundle settings (menu-bar-only app, bundle ID, icon) |
| `build.sh` | Compiles, bundles, generates the icon, signs (ad-hoc) and zips |
