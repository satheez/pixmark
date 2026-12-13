#!/bin/bash
# Makes the Mac zip for a GitHub release: universal build, ad hoc or Developer ID signed.
#   bash scripts/release-mac.sh                       ad hoc signed zip
#   SIGN_IDENTITY="Developer ID Application: ..." bash scripts/release-mac.sh
# For a notarized disk image use mac/release.sh (see docs/PUBLISHING.md).
set -euo pipefail
cd "$(dirname "$0")/../mac"
UNIVERSAL=1 bash build.sh --no-install
NAME=$(/usr/libexec/PlistBuddy -c "Print :CFBundleName" Resources/Info.plist)
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
mkdir -p ../dist
ZIP="../dist/$NAME-$VERSION-mac.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "build/$NAME.app" "$ZIP"
(cd ../dist && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
echo "Made dist/$(basename "$ZIP")"
