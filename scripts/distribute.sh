#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "${DEVELOPER_ID:-}" == "Developer ID Application: "* ]] || { echo "Set DEVELOPER_ID" >&2; exit 1; }
: "${NOTARY_PROFILE:?Set the notarytool keychain profile name}"
bash scripts/validate-mac.sh
work=$(mktemp -d "$PWD/build/release.XXXXXXXX")
mkdir "$work/image"
app="$work/image/MyMacUninstaller.app"
ditto build/Derived/Build/Products/Release/MyMacUninstaller.app "$app"
codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$app"
codesign --verify --strict --verbose=2 "$app"
ditto -c -k --keepParent "$app" "$work/app.zip"
xcrun notarytool submit "$work/app.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$app"
spctl --assess --type execute --verbose "$app"
ln -s /Applications "$work/image/Applications"
dmg="$work/MyMacUninstaller-arm64.dmg"
hdiutil create -volname MyMacUninstaller -srcfolder "$work/image" -format UDZO "$dmg"
codesign --timestamp --sign "$DEVELOPER_ID" "$dmg"
xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
hdiutil verify "$dmg"
shasum -a 256 "$dmg"
