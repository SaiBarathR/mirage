# Releasing

Releases are built and published by GitHub Actions from a tag. Nothing is uploaded from a developer machine, and the
workflow refuses to overwrite an existing release or asset.

## What a release contains

| Asset | Contents |
| --- | --- |
| `Mirage-<version>-macos-universal.zip` | The `.app`, universal (`arm64` + `x86_64`), ad-hoc signed |
| `SHA256SUMS.txt` | Checksum of the archive |

## Steps

1. **Bump the version.** Edit `CFBundleShortVersionString` in `Resources/Info.plist` to the new
   `MAJOR.MINOR.PATCH`, and increment `CFBundleVersion` by one. The app, `--version` and the update checker read
   these, so nothing else needs editing.

2. **Write the release notes** at `docs/releases/v<version>.md`. The workflow publishes this file verbatim as the
   release body, so it has to make sense to someone who has never seen the repository.

3. **Check that CI is green on the commit you'll tag.** CI runs `swift test` and also `Mirage --selftest`, which
   passes on GitHub's macOS 15 runners. The self-test step is informational (it can't fail the build), so read its
   log for "All checks passed". Running `--selftest` on your own Mac as well is worthwhile, but it adds a temporary
   display for about fifteen seconds, so not on a Mac you're using remotely through a virtual display. If mirroring
   or the main display changed, also run `Mirage --selftest-arrangement` on a real Mac; CI can't, because mirroring
   hangs on GitHub's virtual machines.

4. **Validate locally** before tagging:

   ```bash
   ./scripts/validate-release.sh v0.1.0
   ```

   It prints the version on success. Otherwise it says what disagrees: a malformed tag, a version that doesn't match
   the bundle, a build number that isn't a positive integer, or missing release notes.

5. **Dry-run the packaging** (optional). Run the *Release macOS app* workflow with `workflow_dispatch`, giving the
   intended tag and the ref to package. It builds, verifies and uploads the assets as a workflow artifact without
   publishing anything. The ref must be a branch name or a full 40-character SHA:

   ```bash
   gh workflow run "Release macOS app" -f tag=v0.1.0 -f ref="$(git rev-parse main)"
   ```

6. **Tag and push.**

   ```bash
   git tag -a v0.1.0 -m "Mirage 0.1.0"
   git push origin main --follow-tags
   ```

7. **Watch the run** with `gh run watch`. Pushing a `v*` tag triggers build, verification and publication.

## What the workflow verifies

Before anything is published:

- the tag, the bundle version and the release notes agree;
- `swift build` and `swift test` succeed;
- the bundle contains both `arm64` and `x86_64` slices;
- the icon is present and non-empty;
- the ad-hoc signature verifies with `--deep --strict`.

After archiving, it extracts the zip into a clean directory and checks the checksum, version, architectures, icon and
signature again on the extracted copy, so what gets uploaded is what was verified.

## Signing

Mirage is ad-hoc signed, not Developer ID signed or notarized: that needs a paid Apple Developer account. As a result:

- **Users get a Gatekeeper prompt** on first launch and approve the app with **Open Anyway** in System Settings ›
  Privacy & Security. macOS 15 removed the Control-click › Open shortcut for apps that aren't notarized, so release
  notes should point at Open Anyway.
- **Screen Recording permission is tied to the exact binary**, and an ad-hoc signature changes with every build, so
  the preview window asks again after an update. Release notes should say so.
