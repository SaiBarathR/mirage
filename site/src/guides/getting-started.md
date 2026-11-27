---
title: Getting started
description: Install Mirage, create and connect your first virtual display, switch its modes, and find your way around the editor, Keep Awake and General.
---

# Getting started

Mirage creates virtual displays: screens that exist only in software, which macOS treats like real monitors. This
page covers installing it, creating and connecting a display, and the settings worth knowing about.

## Install

1. [Download Mirage](/mirage/download/), unzip it and move **Mirage.app** to Applications.
2. Open it. The first time, macOS blocks it because it isn't notarized: go to **System Settings › Privacy & Security**
   and click **Open Anyway**, then open it again.
3. Open **General** and turn on **Start Mirage at login**. Virtual displays exist only while Mirage is running, so
   this is what brings them back after a restart.

The [download page](/mirage/download/) has the details, including checking the archive and building from source.

## The menu bar

Mirage lives in the menu bar and has no Dock icon. Its icon shows the state at a glance: a dashed monitor when no
virtual display is connected, a filled one when at least one is, and a dot in the corner while Keep Awake is keeping
things awake.

The menu has:

| Item | What it does |
| --- | --- |
| **Virtual Displays** | Your displays. A check mark means connected; click one to connect or disconnect it. |
| *Current mode* | Under each connected display. Its submenu lists the modes (HiDPI and 1x), **Open Preview** and **Edit…**. |
| **New Virtual Display** | Create a display from a preset, or **Custom…**, and connect it. |
| **Prevent Display Sleep** | Turn Keep Awake on or off. The line under it says what it's doing. |
| **Open Mirage…** <span class="keys"><kbd>⌘</kbd><kbd>,</kbd></span> | Open the window. |
| **Quit Mirage** <span class="keys"><kbd>⌘</kbd><kbd>Q</kbd></span> | Quit. If displays are connected, Mirage asks first, because they disappear when it quits. |

When a newer release exists, the menu also shows **Update Available**.

## Create a display

The first time you open Mirage, the window offers a few common sizes, the **New Display** menu with every preset, and
an import if BetterDisplay has virtual screens set up.

<figure>
  <img class="screenshot theme-light-only" src="/mirage/images/welcome-light.webp" width="1880" height="1360" alt="Mirage's welcome page: Create a virtual display, with 1920 × 1080 HiDPI, 2560 × 1440 HiDPI and 3840 × 2160 1x cards, a New Display menu, and Import 1 display from BetterDisplay" loading="lazy" decoding="async" />
  <img class="screenshot theme-dark-only" src="/mirage/images/welcome-dark.webp" width="1880" height="1360" alt="Mirage's welcome page in dark mode" loading="lazy" decoding="async" />
</figure>

Presets come in five groups: **16:9**, **16:10**, **Ultrawide**, **4:3, 3:2 and Square**, and **Portrait**, from
1280 × 720 up to 5K. Each has a suggested HiDPI setting: on for sizes a Retina panel would show, off for sizes that
would need a very large framebuffer at 2x. **Custom…** starts from a blank display.

You can also create displays from the menu bar (**New Virtual Display**) or with **New Display** at the bottom of the
window's sidebar. **Duplicate** copies a display's settings into a new one with its own identity (mirroring and the
main-display choice are left off).

## Connect it

The switch at the top of a display's page connects and disconnects it. Once it's connected, macOS shows it in
**System Settings › Displays** like any other monitor, and you can drag windows onto it, arrange it, or share it.

<figure>
  <img class="screenshot theme-light-only" src="/mirage/images/stream-light.webp" width="1880" height="1360" alt="The editor for a display named Stream 4K, 3840 × 2160 at 60 Hz, not connected, with its connect switch off" loading="lazy" decoding="async" />
  <img class="screenshot theme-dark-only" src="/mirage/images/stream-dark.webp" width="1880" height="1360" alt="The Stream 4K display's editor in dark mode" loading="lazy" decoding="async" />
</figure>

A connected display's page adds a **Running Display** section:

- **Current mode** switches the running size and refresh rate. A change made here lasts until the display
  disconnects. **Make Default** makes the display start in that mode every time.
- **Open Preview Window** shows what's on the display in a window on your own screen. It needs **Screen Recording**
  permission; the window links to the right place in System Settings.

You can switch modes from the menu bar too, without opening the window.

## Edit a display

Everything about a display is on its page, grouped like this:

| Section | Settings |
| --- | --- |
| **Resolution** | A preset, or a size in points ("looks like" size). Landscape or portrait. **HiDPI (Retina)** renders at 2x: 1920 × 1080 HiDPI draws 3840 × 2160 pixels. **Offer scaled sizes** adds smaller and larger sizes of the same shape (50% to 150%) so the display can be rescaled from System Settings. **Extra sizes** adds sizes of any shape. |
| **Refresh Rate** | A default rate, and any extra rates to offer: 24, 25, 30, 48, 50, 60, 72, 75, 90, 100, 120, 144, 165 and 240 Hz. |
| **Physical Size** | The diagonal in inches, which sets the millimetres and pixels per inch the display reports. **Use Typical** fills in the diagonal of a typical desktop panel at that size. |
| **Color** | sRGB, Display P3, Rec. 2020, Adobe RGB, or custom primaries and white point. |
| **Arrangement** | **Position** relative to the main display. **Mirroring**: show another display here, or show this display on another. **Make this the main display** moves the menu bar and Dock to it. |
| **Startup and Power** | **Connect when Mirage starts**, and **Counts for Keep Awake**. |
| **Identity** | The vendor, product and serial number macOS sees. They stay the same so macOS remembers the display's arrangement and color profile. **New Identity** makes a fresh one. |

The line at the end of **Resolution** sums up what the display offers, for example "Offers 8 sizes at 2 refresh
rates, up to 5760 × 3240 pixels". macOS adds a few standard sizes of its own. Very large sizes show a warning, because
they use a lot of graphics memory.

### Mirroring

**Show another display here** makes this display show the same picture as another one. **Show this display on
another** does the opposite: the other display, a physical monitor for example, shows this display's picture. Use
that to give a monitor HiDPI scaling, or a resolution it doesn't offer on its own.

A display that shows another display's picture can't also be the main display. Mirage says so and won't apply it.

## Applying changes

Editing a display that isn't connected just saves the change. Editing a connected one shows a bar at the top of its
page: **Changes not applied yet**, with **Revert** and **Apply**. It says how the change will reach the display:

- **Without reconnecting** for sizes, HiDPI, refresh rates, position, mirroring and the main-display choice.
- **By reconnecting** for a new name, color, physical size or identity, or a size bigger than the display started
  with. The button then says **Reconnect**: the display disappears for a moment, its windows move to another
  display, and it comes back with the new settings.

<figure>
  <img class="screenshot theme-light-only" src="/mirage/images/pending-light.webp" width="1880" height="1360" alt="The Studio display with an unapplied change to 120 Hz: Changes not applied yet, Applies to the running display without reconnecting it, with Revert and Apply" loading="lazy" decoding="async" />
  <img class="screenshot theme-dark-only" src="/mirage/images/pending-dark.webp" width="1880" height="1360" alt="The Apply bar in dark mode" loading="lazy" decoding="async" />
</figure>

If macOS can't use an applied change, the display comes back with its previous settings.

## Keep Awake

**Keep Awake** in the sidebar has one main switch, **Prevent display sleep while a virtual display is connected**, and
a few choices:

- **What stays awake**: **Displays and Mac** (displays never dim or sleep when idle, and the Mac stays awake too), or
  **Mac only** (the displays may still sleep).
- **Which displays count**: any virtual display, or only the ones you choose. With the second, switch each display on
  in the list, or use **Counts for Keep Awake** on its page.
- **Pause on battery power** lets the Mac sleep as usual while it isn't plugged in.

The **Status** box says what Keep Awake is doing right now, and the menu bar shows the same line under **Prevent
Display Sleep**. Keep Awake prevents idle sleep only: choosing **Sleep** from the Apple menu still sleeps the Mac.
[Closed-lid and remote Macs](remote-mac.md) explains how it fits with a closed lid.

## General

- **Start Mirage at login** brings your displays back after a restart. Displays set to connect when Mirage starts come
  up right away. If Mirage isn't in Applications, it asks you to move it there first so the login item keeps working.
- **Import** lists BetterDisplay's virtual screens and recreates them in Mirage. See
  [switching from another app](remote-mac.md#switch-from-another-virtual-display-app).
- **Updates**: once a day Mirage asks GitHub for the latest release and tells you if there's a newer one, here and in
  the menu bar. Nothing is downloaded or installed. **Check Now** checks straight away.
- **About** shows the version, whether this macOS lets apps create virtual displays, and where the settings file is.

Your displays and settings are saved in `~/Library/Application Support/Mirage/configuration.json`.
