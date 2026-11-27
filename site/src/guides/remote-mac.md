---
title: Closed-lid and remote Macs
description: Use a virtual display on a Mac you reach remotely, with its lid closed or no monitor at all. Why it keeps the Mac awake on power, Keep Awake, connecting at launch, starting at login, and switching from another app.
---

# Closed-lid and remote Macs

A common use for Mirage is a Mac nobody sits in front of: a desktop Mac with no monitor attached, or a laptop with its
lid closed, reached with Screen Sharing, Parsec or a similar remote app. A virtual display gives that Mac a screen of
the size you want to work at, and Mirage is careful not to take it away. This page covers how to set that up.

## Why a virtual display helps

**It gives the remote session a screen to show.** A remote app shows one of the Mac's displays. With no monitor
attached, or with the lid closed, there may be no display at the size you want, or none at all. A virtual display is
a screen of any size and refresh rate, with HiDPI if you want sharp text, and remote apps can show it like any other
display.

**It keeps a closed-lid Mac running on power.** A Mac laptop normally sleeps when you close the lid. macOS keeps it
awake with the lid closed only while it's plugged in and has a display connected, and a virtual display counts. On
battery power, closing the lid still sleeps it, whatever Mirage is doing.

## Set it up

Do this while you're at the Mac, or while you can still see it another way.

1. **Create a display at the size you'll view it at**, such as the size of the screen or window you connect from.
   Turn on **HiDPI** if that screen is a Retina one and you want sharp text. A higher refresh rate only helps if
   your remote app streams that fast; it also uses more GPU time. 60 Hz is a sensible start.
2. **Turn on Connect when Mirage starts** on the display's page, under **Startup and Power**. Mirage retries these
   displays for as long as it runs if macOS ever removes them.
3. **Turn on General › Start Mirage at login.** Virtual displays exist only while Mirage is running. Mirage starts
   when your user account logs in, so after a restart the display comes back once the Mac has logged in.
4. **Turn on Keep Awake** (Prevent Display Sleep, in the menu bar or the Keep Awake page) so the display doesn't dim
   or sleep while you're idle in the remote session. **Displays and Mac** keeps both awake.
5. **Optionally, make it the main display** (Arrangement › Make this the main display), so the menu bar, the Dock
   and new windows are on the screen you're looking at.

<figure>
  <img class="screenshot theme-light-only" src="/mirage/images/keep-awake-light.webp" width="1880" height="1360" alt="Mirage's Keep Awake page: Prevent display sleep is on, the status reads Keeping displays awake for Studio and Portrait, with Displays and Mac and Any virtual display chosen" loading="lazy" decoding="async" />
  <img class="screenshot theme-dark-only" src="/mirage/images/keep-awake-dark.webp" width="1880" height="1360" alt="Mirage's Keep Awake page in dark mode" loading="lazy" decoding="async" />
</figure>

## Keep Awake and the lid

Keep Awake stops *idle* sleep while a virtual display that counts is connected. What that means in practice:

| Situation | What happens |
| --- | --- |
| Lid open, or a desktop Mac, left idle | With Keep Awake on, the displays and the Mac stay awake (or only the Mac, if you chose **Mac only**). |
| Lid closed, plugged in, virtual display connected | The Mac keeps running, because a display is connected. Keep Awake stops idle sleep as above. |
| Lid closed, on battery power | The Mac sleeps. |
| **Sleep** chosen from the Apple menu | The Mac sleeps. |
| **Pause on battery power** on, Mac unplugged | Keep Awake pauses, and the Mac sleeps on its usual schedule. |

To check that Keep Awake is holding, look at the menu bar icon (it has a dot in the corner), the line under
**Prevent Display Sleep** in its menu, or run this in Terminal:

```sh
pmset -g assertions
```

Mirage's entry reads like *Mirage is keeping displays awake while Studio is connected*.

## If the display disappears

**macOS can remove a virtual display**, for example when WindowServer restarts. Mirage notices and reconnects it:
after 1, 2, 4, 8 and 16 seconds, then every 30 seconds for about three minutes in all, then once a minute. Displays set
to **connect when Mirage starts** are retried for as long as Mirage runs, so a remote Mac doesn't stay without a
screen. Other displays stop after about three minutes of failed attempts.

**Mirage asks before it takes your only screen away.** Disconnecting or deleting a display asks first when it's the
only screen the Mac is showing, because over a remote session you'd lose the picture until a display comes back.
Quitting Mirage while displays are connected asks too.

**If Mirage itself quits unexpectedly**, its displays disappear until it's opened again or you next log in.

## Switch from another virtual-display app

Switch while you're at the Mac. For a moment there may be no display at all, which you can't fix from a remote
session that has nothing left to show.

### From BetterDisplay

1. Open Mirage. The welcome page and **General › Import** list BetterDisplay's virtual screens. Import them. Each
   one's name, sizes, refresh rates and HiDPI setting come over.
2. Imported displays get their own identity, so both apps can run side by side. Connect the Mirage display and check
   that it looks right.
3. Turn off BetterDisplay's virtual screen, or quit BetterDisplay. Then turn on **Start Mirage at login** and, on the
   display's page, **Connect when Mirage starts**.

<figure>
  <img class="screenshot theme-light-only" src="/mirage/images/imported-light.webp" width="1880" height="1360" alt="A display imported from BetterDisplay, Virtual 16:9 at 1920 × 1080 HiDPI and 60 Hz, not connected yet, with a reminder in the sidebar to start Mirage at login" loading="lazy" decoding="async" />
  <img class="screenshot theme-dark-only" src="/mirage/images/imported-dark.webp" width="1880" height="1360" alt="The imported display in dark mode" loading="lazy" decoding="async" />
  <figcaption>An imported display, before connecting it. Mirage reminds you to start at login.</figcaption>
</figure>

<figure>
  <img class="screenshot theme-light-only" src="/mirage/images/connected-light.webp" width="1880" height="1360" alt="The imported Virtual 16:9 display connected as display 9, with its current mode and Open Preview Window" loading="lazy" decoding="async" />
  <img class="screenshot theme-dark-only" src="/mirage/images/connected-dark.webp" width="1880" height="1360" alt="The imported display connected, in dark mode" loading="lazy" decoding="async" />
  <figcaption>The same display, connected and ready to check.</figcaption>
</figure>

### From any other app

Create a display in Mirage with the same size, HiDPI setting and refresh rate as the one you use now, connect it and
check it. Then turn off the other app's display and set Mirage to start at login, as above.
