---
title: Troubleshooting and limits
description: What to do when macOS blocks Mirage, a display doesn't connect or comes back with old settings, the preview asks for permission, or the Mac still sleeps. Plus Mirage's known limits.
---

# Troubleshooting and limits

Most problems show up as a message under the display's name in Mirage's window, or as a tooltip on the display in the
menu bar menu. This page goes through the common ones, then the limits that come with how Mirage works.

## Installing and opening

### macOS says Mirage can't be opened

Mirage is ad-hoc signed, not notarized by Apple, so Gatekeeper blocks the first launch. Open it once and dismiss the
warning, then go to **System Settings › Privacy & Security**, scroll to **Security** and click **Open Anyway**. On
macOS 15 and later the Control-click › **Open** shortcut no longer works for apps that aren't notarized.

### "Not available on this macOS"

**General › About › Virtual displays** shows whether this macOS lets apps create virtual displays. Mirage uses a
private macOS API and checks for it at launch. If a macOS update removed or changed it, Mirage can't create displays
until it's updated to match. Check the [releases](https://github.com/SaiBarathR/mirage/releases) for a newer version,
and [open an issue](https://github.com/SaiBarathR/mirage/issues) if there isn't one.

### "Mirage couldn't read its settings"

The settings file was damaged. Mirage moves it aside, says where, and starts with no displays. If it can't move the
file either, it leaves it untouched and doesn't save changes for that session. The file is
`~/Library/Application Support/Mirage/configuration.json`.

## Displays

### The display connected, but not at the size or rate I set

A message like *Connected, but macOS didn't offer 3840 × 2160 at 120 Hz* means macOS accepted the display but not
that mode. Try a lower refresh rate, turn HiDPI off for very large sizes, or pick a size from the presets. Sizes
that render more than 8192 pixels on a side show a warning that they use a lot of graphics memory.

### My change came back with the old settings

When macOS can't use an applied change, Mirage puts the display back the way it was, so you're not left with a broken
screen. Change one thing at a time to find the setting it didn't accept.

### The Apply button is greyed out

Mirage won't apply a change while the display has an error. The most common ones:

- **Give the display a name.** The name can't be empty.
- **… is too small** or **… is too large.** Each side needs at least 320 points, and at most 16384 pixels, which is
  8192 points with HiDPI on.
- **The diagonal must be between 1 and 300 inches.**
- **The custom primaries don't form a valid gamut around the white point.**
- **A display that shows another display's picture can't be the main display.** Turn off one of the two.

Apply also waits until a display that's connecting has finished.

### The display disappeared

macOS can remove a virtual display, for example when WindowServer restarts. Mirage reconnects it, quickly at first and
then once a minute. Displays set to **Connect when Mirage starts** are retried for as long as Mirage runs; others stop
after about three minutes. While it's away, the display's message says *The display went offline* and when Mirage
tries again. If it gave up, turn the display's switch on to try again.

### My displays are gone after a restart

Virtual displays exist only while Mirage is running. Turn on **General › Start Mirage at login**, and **Connect when
Mirage starts** on each display you want back straight away. Keep Mirage in Applications so the login item can still
find it; if it runs from somewhere else, General asks you to move it.

### Portrait looks the same as landscape

On macOS 27 the API's rotation setting has no effect, so Mirage makes a portrait display by swapping its width and
height. The result is the same: choose **Portrait** in **Resolution › Orientation**, or a portrait preset.

### Mirroring isn't doing anything

A mirroring mode also needs the other display: pick it in **Other display**. Until you do, Mirage reminds you
to *choose which display to mirror with*. If the other display isn't connected, it's listed as *(not connected)*.

## Preview window

### "Screen Recording permission needed"

The preview window captures what's on the virtual display, which macOS treats as screen recording. Turn Mirage on in
**System Settings › Privacy & Security › Screen & System Audio Recording**, then reopen the preview. The preview's
**Open Privacy Settings** button goes straight there.

### It asks again after an update

macOS ties Screen Recording permission to the exact build, and an ad-hoc signature changes with every release. Grant
it again after updating. Nothing else is affected: displays, Keep Awake and settings work without it.

## Keep Awake

### The Mac still went to sleep

- Keep Awake prevents **idle** sleep only. Choosing **Sleep** from the Apple menu still sleeps the Mac, and so does
  closing the lid on battery power.
- It only holds while a virtual display that **counts** is connected. If **Which displays count** is set to chosen
  displays, check that the display is switched on there.
- **Pause on battery power** lets the Mac sleep while it's unplugged.
- **Mac only** keeps the Mac awake but lets the displays sleep.

The **Status** box on the Keep Awake page says what it's doing and why. To see the assertion macOS holds, run
`pmset -g assertions` in Terminal and look for *Mirage is keeping displays awake…*.

## Limits

- **Private API.** Mirage uses a private macOS API for virtual displays, as other virtual-display apps without a driver
  do. A future macOS could change it. Mirage looks the API up at run time, so if it's missing the feature is disabled
  instead of the app crashing.
- **Only while Mirage runs.** Virtual displays exist only while Mirage is running. Quitting asks first, then removes
  them, and their windows move to your other displays. If Mirage crashes, its displays disappear until it's opened
  again or the next login.
- **Idle sleep only.** Keep Awake can't stop the Mac sleeping when you choose Sleep, or when the lid closes on battery.
- **Not in the Mac App Store.** The API isn't available to sandboxed apps, so Mirage isn't sandboxed and can't be
  sold there. It's ad-hoc signed, not notarized.
- **Rotation.** On macOS 27 portrait is done by swapping width and height.
- **Tested on Apple silicon.** The app is universal, with native Apple silicon and Intel code, but it hasn't been
  tested on an Intel Mac yet.

## Reporting a problem

[Open an issue](https://github.com/SaiBarathR/mirage/issues) and include:

- your macOS version, your Mac (Apple silicon or Intel), and the Mirage version (**General › About**);
- the display's settings: size, HiDPI, refresh rates, arrangement and mirroring;
- what you expected and what happened, including any message under the display's name.
