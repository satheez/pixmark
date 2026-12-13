#!/bin/bash
# Builds the app from source and installs it.
#   bash build.sh              build and install
#   bash build.sh --no-install build only (result in ./build)
#
# Optional environment variables:
#   SIGN_IDENTITY="Certificate name"  sign with a certificate instead of ad hoc
#   HARDENED=1                        hardened runtime and timestamp (needed for notarization)
#   UNIVERSAL=1                       build for both Apple silicon and Intel
set -euo pipefail
cd "$(dirname "$0")"

if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "The Swift compiler is missing. Run:  xcode-select --install"
    echo "then run this script again."
    exit 1
fi

# The name lives in Info.plist only.
NAME=$(/usr/libexec/PlistBuddy -c "Print :CFBundleName" Resources/Info.plist)
APP="build/$NAME.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

compile() {  # $1 = architecture, $2 = output file
    xcrun --sdk macosx swiftc -swift-version 5 -O \
        -target "$1-apple-macos13.0" \
        -o "$2" Sources/*.swift
}

echo "Compiling $NAME (this can take a minute)..."
if [ "${UNIVERSAL:-0}" = "1" ]; then
    compile arm64 build/app-arm64
    compile x86_64 build/app-x86_64
    lipo -create build/app-arm64 build/app-x86_64 -output "$APP/Contents/MacOS/$NAME"
else
    compile "$(uname -m)" "$APP/Contents/MacOS/$NAME"
fi

cp Resources/Info.plist "$APP/Contents/Info.plist"

# A 1024x1024 Resources/icon.png replaces the built-in icon.
if [ -f Resources/icon.png ]; then
    echo "Making the icon from Resources/icon.png..."
    SET=build/AppIcon.iconset
    mkdir -p "$SET"
    for size in 16 32 128 256 512; do
        double=$((size * 2))
        sips -s format png -z "$size" "$size" Resources/icon.png --out "$SET/icon_${size}x${size}.png" >/dev/null
        sips -s format png -z "$double" "$double" Resources/icon.png --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"
else
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

# "-" is an ad-hoc signature. A real certificate keeps macOS permissions across rebuilds.
if [ "${HARDENED:-0}" = "1" ]; then
    codesign --force --options runtime --timestamp --sign "${SIGN_IDENTITY:--}" "$APP"
else
    codesign --force --sign "${SIGN_IDENTITY:--}" "$APP"
fi

if [ "${1:-}" = "--no-install" ]; then
    echo "Built $APP"
    exit 0
fi

DEST=/Applications
if [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi
pkill -x "$NAME" 2>/dev/null || true
# Earlier names of this app, so an old copy does not keep running next to the new one.
for old in SnapMark Framenib Nibmark; do pkill -x "$old" 2>/dev/null || true; done
rm -rf "$DEST/$NAME.app"
cp -R "$APP" "$DEST/"
open "$DEST/$NAME.app"
echo "Installed to $DEST/$NAME.app"

for old in SnapMark Framenib Nibmark; do
    if [ -d "$DEST/$old.app" ]; then
        echo
        echo "The old $old app is still in $DEST."
        echo "Remove it from System Settings > General > Login Items if listed, then move it to the Bin."
    fi
done
