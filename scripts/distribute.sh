#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || ( $# == 1 && "$1" != --adhoc ) ]]; then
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
artifact="MyMacUninstaller-$version-build.$build-arm64-adhoc"
name=MyMacUninstaller-arm64
codesign --verify --deep --strict --verbose=2 "$app"
ditto -c -k --keepParent "$app" "$work/artifacts/$name.zip"
ln -s /Applications "$work/image/Applications"
cp scripts/installation.txt "$work/image/Instalación - Read Me.txt"
dmg="$work/artifacts/$name.dmg"
hdiutil create -volname MyMacUninstaller -srcfolder "$work/image" -format UDZO "$dmg"
if codesign --display "$dmg" 2>/dev/null; then
    echo "Expected an unsigned disk image" >&2
    exit 1
fi
hdiutil verify "$dmg"
cd "$work/artifacts"
shasum -a 256 "$name.dmg" "$name.zip" | tee SHA256SUMS
echo "Artifacts: $PWD"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    printf 'name=%s\npath=%s\n' "$artifact" "$PWD" >> "$GITHUB_OUTPUT"
fi
