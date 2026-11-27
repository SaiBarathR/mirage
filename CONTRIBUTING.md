# Contributing to Mirage

Bug reports and pull requests are welcome.

## Reporting a bug

Open an issue and include:

- your macOS version, your Mac (Apple silicon or Intel), and the Mirage version (General › About);
- the display's settings: size, HiDPI, refresh rates, arrangement and mirroring;
- what you expected and what happened, including any message under the display's name.

## Changing the app

1. Read `AGENTS.md`, the repository contract.
2. Run `swift build`, `swift test` and `./scripts/build-app.sh --native`.
3. Keep changes focused. Logic that can live in `MirageCore` belongs there, with a test.
4. Check UI changes with `Mirage --render-ui <dir>` (light and dark, at the minimum window size and with tall
   windows).
5. Changes to how displays are created or arranged need a run of `Mirage --selftest` on a Mac. It adds a temporary
   display for about fifteen seconds. Changes to mirroring or the main display also need
   `Mirage --selftest-arrangement`, which moves the main display for a few seconds.
6. Open a pull request describing what changed and why. CI must pass.

By contributing you agree that your contributions are licensed under the MIT License.
