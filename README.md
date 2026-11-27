# Mirage

A macOS menu bar app that creates **virtual displays** with any size, refresh rate, HiDPI setting, physical size,
color space and arrangement you want. A separate **Keep Awake** switch stops the displays from sleeping while a
virtual display is connected.

macOS treats a virtual display as a real monitor. You can arrange it, mirror it, record it, and share or stream it with
Screen Sharing, Parsec, OBS and similar tools. That's useful on a headless or closed-lid Mac, for streaming one screen
at a fixed resolution, for giving a monitor HiDPI scaling, or for testing apps at sizes you don't own.

**Website:** [saibarathr.github.io/mirage](https://saibarathr.github.io/mirage/): download, install steps and the
[guides](https://saibarathr.github.io/mirage/docs/), including
[closed-lid and remote Macs](https://saibarathr.github.io/mirage/docs/remote-mac/).

[![Mirage promo video: virtual displays for your Mac](docs/images/promo-poster.jpg)](https://saibarathr.github.io/mirage/#video-title)

▶ Watch the [33-second promo](https://saibarathr.github.io/mirage/media/promo.mp4) or the
[46-second walkthrough](https://saibarathr.github.io/mirage/media/demo.mp4) (install, create a display, the menu bar,
Keep Awake, start at login).

<sub>Promo music: "Cipher" by Kevin MacLeod (incompetech.com), licensed under
[Creative Commons: By Attribution 4.0](http://creativecommons.org/licenses/by/4.0/).</sub>

![Mirage's display editor](docs/images/studio-light.png)

## Features

**Virtual displays**

- Any number of displays, each with its own settings, created from presets (16:9, 16:10, ultrawide, 4:3/3:2/square,
  portrait) or custom sizes.
- Resolution as a "looks like" size, landscape or portrait.
- **HiDPI (Retina)** rendering at 2x, e.g. 1920 × 1080 HiDPI renders 3840 × 2160 pixels.
- Extra sizes of any shape, plus optional scaled sizes of the same shape (50%–150%), switchable from the menu bar or
  System Settings.
- Default refresh rate plus any extra rates to offer, from 24 to 240 Hz.
- Physical size (diagonal in inches), which sets the reported millimetres and pixels per inch.
- Color space: sRGB, Display P3, Rec. 2020, Adobe RGB, or custom primaries and white point.
- Arrangement: where it appears relative to the main display, mirroring in either direction (show another display
  here, or show this display on another, e.g. to give a monitor HiDPI), and "make this the main display".
- Identity (vendor, product, serial) that stays stable, so macOS remembers each display's arrangement and color
  profile. You can generate a new one.
- Connect at launch, live mode switching, "Make Default", and a live preview window (needs Screen Recording
  permission).
- Edits to a connected display show an Apply banner. Size and refresh changes apply live. Name, color, size and
  identity changes reconnect the display.
- If macOS removes a display (a WindowServer restart, for example), Mirage reconnects it: quickly at first, then
  once a minute. Displays set to connect when Mirage starts are retried for as long as Mirage runs, so a closed-lid
  or remote Mac doesn't stay without a screen. Other displays stop after about three minutes of failed attempts.
- If an applied change can't be used, the display comes back with its previous settings.
- Disconnecting or deleting a display asks first when it's the only screen the Mac is showing.
- Import the virtual screens defined in BetterDisplay.

**Keep Awake**

- *Prevent display sleep while a virtual display is connected*, on or off.
- Keep the displays and Mac awake, or the Mac only.
- Count any virtual display, or only the ones you choose.
- Optionally pause on battery power.
- Shows its status in the window and the menu bar. The assertion appears in `pmset -g assertions`.

![Keep Awake settings](docs/images/keep-awake-light.png)

**Updates**

- Once a day Mirage asks GitHub whether a newer release exists, and says so in General and the menu bar. It never
  downloads or installs anything. Turn it off in General › Updates.

## Install

1. Download `Mirage-<version>-macos-universal.zip` from the
   [latest release](https://github.com/SaiBarathR/mirage/releases/latest), unzip it, and move `Mirage.app` to
   Applications.
2. Open it. Mirage is ad-hoc signed, not notarized, so macOS blocks the first launch. Allow it in **System Settings ›
   Privacy & Security** with **Open Anyway**, then open it again.
3. Turn on **General › Start Mirage at login**. Virtual displays exist only while Mirage is running, so this is what
   brings them back after a restart.

Requires macOS 14 or newer. The app is universal (Apple silicon and Intel). It has been run on Apple silicon only.

The preview window needs Screen Recording permission. Because the signature changes with every release, macOS asks
for that permission again after you update.

To build it yourself instead:

```sh
./scripts/build-app.sh --install     # builds dist/Mirage.app and copies it to /Applications
```

## Moving over from BetterDisplay

1. Open Mirage. The welcome page and **General › Import** list BetterDisplay's virtual screens. Import them.
2. Imported displays get their own identity, so both apps can run side by side. Connect the Mirage display and
   check it.
3. Turn off BetterDisplay's virtual screen, or quit BetterDisplay, and turn on Start Mirage at login.

If the Mac runs with its lid closed and you reach it remotely, switch over while you're at the Mac. For a moment
there may be no display at all.

## Develop

```sh
swift build
swift test                                  # core logic (MirageCore)
.build/debug/Mirage --selftest              # end-to-end check on this Mac (see below)
.build/debug/Mirage --selftest-arrangement  # mirroring and main display (moves the main display briefly)
.build/debug/Mirage --render-ui /tmp/ui     # renders the window to PNGs, light and dark
dist/Mirage.app/Contents/MacOS/Mirage --render-docs /tmp/docs   # clean screens for the website and videos
./scripts/build-app.sh --native             # quick single-architecture bundle
```

`--selftest` creates a temporary 1280 × 720 display for about fifteen seconds. It checks connection, modes,
placement, live changes, reconnects, recovery, the reconnect cooldown and Keep Awake, then removes the display. It
uses a throwaway settings file. Don't run it while you depend on your current displays over a remote session.
`--selftest-arrangement` covers mirroring in both directions and "make this the main display" with two temporary
displays. It moves the main display for a few seconds, then checks that every display is back where it started.
Run it on a real Mac: mirroring hangs on GitHub's virtual machines, so CI runs only `--selftest`.

Releases are cut from a tag by GitHub Actions; see [docs/releasing.md](docs/releasing.md).

Layout:

- `Sources/CVirtualDisplay`: Objective-C shim over the private `CGVirtualDisplay*` classes. They are looked up at
  run time, so a macOS that drops them disables the feature instead of crashing.
- `Sources/MirageCore`: models, presets, mode planning, validation, Keep Awake policy, settings file, BetterDisplay
  import. No AppKit; unit-tested.
- `Sources/Mirage`: the app (display manager, IOKit keep-awake, menu bar item, SwiftUI window, ScreenCaptureKit
  preview).

Settings live in `~/Library/Application Support/Mirage/configuration.json` (override the folder with
`MIRAGE_CONFIG_DIR`).

## Limits

- Uses a private macOS API, as every virtual display app without a driver does. A future macOS could change it.
  Mirage checks for it at launch.
- The API's rotation setting has no effect on macOS 27, so portrait is done by swapping width and height.
- Keep Awake prevents *idle* sleep. Choosing Sleep, or closing the lid while on battery, still sleeps the Mac.
- Not sandboxed (the API isn't available to sandboxed apps), so it can't ship in the Mac App Store.
- If Mirage itself crashes, its displays disappear until it's opened again or the next login.

## License

[MIT](LICENSE)
