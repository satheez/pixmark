#!/bin/bash
# Makes a signed and notarized disk image that other people can install.
# Read PUBLISHING.md first.
#
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#   NOTARY_PROFILE="pixmark" \
#   bash release.sh
set -euo pipefail
cd "$(dirname "$0")"

if [ -z "${SIGN_IDENTITY:-}" ] || [ -z "${NOTARY_PROFILE:-}" ]; then
    echo "Set SIGN_IDENTITY and NOTARY_PROFILE first. See PUBLISHING.md."
    exit 1
fi

NAME=$(/usr/libexec/PlistBuddy -c "Print :CFBundleName" Resources/Info.plist)
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)

SIGN_IDENTITY="$SIGN_IDENTITY" HARDENED=1 UNIVERSAL=1 bash build.sh --no-install
codesign --verify --strict --verbose=2 "build/$NAME.app"

STAGE=build/dmg
DMG="build/$NAME-$VERSION.dmg"
mkdir -p "$STAGE"
cp -R "build/$NAME.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"

echo "Sending to Apple for notarization (usually a few minutes)..."
RESULT=build/notary.txt
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait | tee "$RESULT"
if ! grep -q "status: Accepted" "$RESULT"; then
    echo "Notarization was not accepted. Run:"
    echo "  xcrun notarytool log <submission id> --keychain-profile $NOTARY_PROFILE"
    exit 1
fi

xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"

echo
echo "Ready to publish: $DMG"
shasum -a 256 "$DMG"
