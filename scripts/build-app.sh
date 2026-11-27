#!/bin/bash
#
# Builds Mirage.app into dist/.
#
#   ./scripts/build-app.sh              build and sign the bundle
#   ./scripts/build-app.sh --install    also copy it to /Applications
#   ./scripts/build-app.sh --debug      build the debug configuration
#   ./scripts/build-app.sh --native     build only for this machine's CPU
#
# The bundle is universal (arm64 + x86_64) and ad-hoc signed with a stable
# identifier, so macOS treats rebuilds as the same app. Not sandboxed: the
# private CGVirtualDisplay API isn't available to sandboxed apps.
#
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIGURATION=release
INSTALL=0
UNIVERSAL=1
for argument in "$@"; do
    case "$argument" in
        --install) INSTALL=1 ;;
        --debug) CONFIGURATION=debug ;;
        --native) UNIVERSAL=0 ;;
        *) echo "unknown option: $argument" >&2; exit 1 ;;
    esac
done

APP_NAME="Mirage"
BUNDLE_ID="dev.saibarath.mirage"
BUNDLE="dist/${APP_NAME}.app"
CONTENTS="${BUNDLE}/Contents"

rm -rf "$BUNDLE"
mkdir -p "${CONTENTS}/MacOS" "${CONTENTS}/Resources"

if [ "$UNIVERSAL" -eq 1 ]; then
    ARCHITECTURES=(arm64 x86_64)
else
    ARCHITECTURES=("$(uname -m)")
fi

SLICES=()
for architecture in "${ARCHITECTURES[@]}"; do
    echo "==> Building ${architecture} (${CONFIGURATION})"
    SCRATCH=".build/${architecture}"
    swift build -c "$CONFIGURATION" --arch "$architecture" --scratch-path "$SCRATCH" --product "$APP_NAME"
    BIN_PATH="$(swift build -c "$CONFIGURATION" --arch "$architecture" --scratch-path "$SCRATCH" --show-bin-path)"
    SLICES+=("${BIN_PATH}/${APP_NAME}")
done

echo "==> Assembling ${BUNDLE}"
if [ "${#SLICES[@]}" -gt 1 ]; then
    lipo -create "${SLICES[@]}" -output "${CONTENTS}/MacOS/${APP_NAME}"
else
    cp "${SLICES[0]}" "${CONTENTS}/MacOS/${APP_NAME}"
fi
cp Resources/Info.plist "${CONTENTS}/Info.plist"
printf 'APPL????' > "${CONTENTS}/PkgInfo"

BUILT_ARCHITECTURES="$(lipo -archs "${CONTENTS}/MacOS/${APP_NAME}" | tr ' ' '\n' | sort | tr '\n' ' ' | sed 's/ $//')"
if [ "$UNIVERSAL" -eq 1 ] && [ "$BUILT_ARCHITECTURES" != "arm64 x86_64" ]; then
    echo "expected [arm64 x86_64], got [${BUILT_ARCHITECTURES}]" >&2
    exit 1
fi

echo "==> Rendering icon"
ICON_WORK="$(mktemp -d)"
swift scripts/make-icon.swift "${ICON_WORK}/${APP_NAME}.iconset" >/dev/null
iconutil -c icns "${ICON_WORK}/${APP_NAME}.iconset" -o "${CONTENTS}/Resources/AppIcon.icns"
rm -rf "$ICON_WORK"

echo "==> Signing"
codesign --force --sign - \
    --identifier "$BUNDLE_ID" \
    --options runtime \
    --timestamp=none \
    "$BUNDLE" 2>&1 | sed 's/^/    /'
codesign --verify --deep --strict "$BUNDLE" && echo "    signature OK"

# Nudge Launch Services so the new icon and name show up right away.
touch "$BUNDLE"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -f "$BUNDLE" 2>/dev/null || true

SIZE="$(du -sh "$BUNDLE" | cut -f1)"
echo "==> Built ${BUNDLE} (${SIZE}, ${BUILT_ARCHITECTURES})"

if [ "$INSTALL" -eq 1 ]; then
    echo "==> Installing to /Applications"
    if pgrep -x "$APP_NAME" >/dev/null; then
        echo "    Mirage is running; quit it first (its virtual displays go away when it quits)." >&2
        exit 1
    fi
    rm -rf "/Applications/${APP_NAME}.app"
    cp -R "$BUNDLE" "/Applications/${APP_NAME}.app"
    echo "    installed /Applications/${APP_NAME}.app"
else
    echo
    echo "Run it with:  open ${BUNDLE}"
fi
