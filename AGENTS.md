# AGENTS.md

Mirage is a macOS 14+ menu bar app (SwiftPM, no Xcode project) that creates virtual displays through CoreGraphics'
private `CGVirtualDisplay` API and keeps displays awake while one is connected.

## Commands

- Build: `swift build`
- Unit tests: `swift test` (MirageCore only)
- End-to-end on real hardware: `.build/debug/Mirage --selftest`. It creates a temporary display for about 15 s.
  `--selftest-arrangement` adds mirroring and main-display checks; it moves the main display briefly.
- UI snapshots without Screen Recording: `.build/debug/Mirage --render-ui <dir>`. Review them in light and dark, at
  the minimum window size and with tall windows, before calling UI work done.
- Clean screens for the website and videos: `dist/Mirage.app/Contents/MacOS/Mirage --render-docs <dir>` (from the
  bundle, so the version shows). Offscreen; touches no displays.
- Website: `site/` (Astro, GitHub Pages via `.github/workflows/pages.yml`); see `site/README.md`.
- Videos: an untracked Remotion project in `promo/` (gitignored, like the sibling apps); see `promo/README.md` there.
- App bundle: `./scripts/build-app.sh` (`--native`, `--install`, `--debug`).
- Releases: tag-driven through `.github/workflows/release.yml`; see `docs/releasing.md`. Never publish from a laptop.

## Rules

- **Never mirror displays, make a display main, or run anything that rearranges existing screens on a
  developer's Mac without asking.** It may be in use remotely with a virtual display as its only screen. Even
  `--selftest` and launching the app add a display, so ask first. `swift build`, `swift test` and `--render-ui`
  never touch displays.
- Only `CVirtualDisplay.m` touches the private classes. Look them up at run time (`NSClassFromString`) and check
  selectors in `isAvailable`; never link against the class symbols.
- Display changes go through `DisplayManager`. Mode/arrangement changes use one
  `CGBeginDisplayConfiguration` … `CGCompleteDisplayConfiguration(.forSession)` transaction.
- Reconnect timing lives in `RetryPolicy` (MirageCore, tested). Displays that connect at launch are never given
  up on, because they may be a remote Mac's only screen. Anything that removes a display the user might be looking
  at goes through `AppActions.confirmDisconnect` / `confirmDelete`.
- The update checker (`UpdateChecker`) only reads `api.github.com/repos/SaiBarathR/mirage/releases/latest` and only
  opens this repository's release pages. Snapshots never start it.
- `ApplyKind` decides how an edit reaches a running display (none / arrangement / modes / reconnect). Keep it in sync
  with any new `DisplayConfig` field and add a test.
- Settings decoding must tolerate missing and unknown values (`decodeIfPresent` with defaults).
- Design: solid neutrals plus one amber accent. No purple and no gradients anywhere (icon, UI, docs).
- Don't put `.fixedSize(horizontal: false, vertical: true)` on wrapped text outside a scroll view (the sidebar inset,
  for example). SwiftUI measures minimum sizes at a tiny width, and the window grows hundreds of points.
