#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# == 0 ]]; then
    [[ "${DEVELOPER_ID:-}" == "Developer ID Application: "* ]] || { echo "Set DEVELOPER_ID" >&2; exit 1; }
    : "${NOTARY_PROFILE:?Set the notarytool keychain profile name}"
    mode=notarized
elif [[ $# == 1 && "$1" == --adhoc ]]; then
    mode=adhoc
else
    echo "Usage: bash scripts/distribute.sh [--adhoc]" >&2
    exit 1
fi

bash scripts/validate-mac.sh
work=$(mktemp -d "$PWD/build/release.XXXXXXXX")
mkdir "$work/image" "$work/artifacts"
app="$work/image/MyMacUninstaller.app"
ditto build/Derived/Build/Products/Release/MyMacUninstaller.app "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
build=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
name="MyMacUninstaller-$version-build.$build-arm64-$mode"
if [[ "$mode" == notarized ]]; then
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$app"
    ditto -c -k --keepParent "$app" "$work/app.zip"
    xcrun notarytool submit "$work/app.zip" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$app"
    spctl --assess --type execute --verbose "$app"
fi
codesign --verify --strict --verbose=2 "$app"
ditto -c -k --keepParent "$app" "$work/artifacts/$name.zip"
ln -s /Applications "$work/image/Applications"
dmg="$work/artifacts/$name.dmg"
hdiutil create -volname MyMacUninstaller -srcfolder "$work/image" -format UDZO "$dmg"
if [[ "$mode" == notarized ]]; then
    codesign --timestamp --sign "$DEVELOPER_ID" "$dmg"
    xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
fi
hdiutil verify "$dmg"
cd "$work/artifacts"
shasum -a 256 "$name.dmg" "$name.zip" | tee SHA256SUMS
echo "Artifacts: $PWD"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    printf 'name=%s\npath=%s\n' "$name" "$PWD" >> "$GITHUB_OUTPUT"
fi
