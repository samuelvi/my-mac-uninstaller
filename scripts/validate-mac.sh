#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo "Requires macOS arm64" >&2; exit 1; }
swift test
args=(-project MyMacUninstaller.xcodeproj -scheme MyMacUninstaller -destination 'platform=macOS,arch=arm64' -derivedDataPath "$PWD/build/Derived")
xcodebuild "${args[@]}" -configuration Debug test
xcodebuild "${args[@]}" -configuration Release build
app="$PWD/build/Derived/Build/Products/Release/MyMacUninstaller.app"
test -f "$app/Contents/Resources/SafetyRules.json"
test -f "$app/Contents/Resources/AppIcon.icns"
test "$(lipo -archs "$app/Contents/MacOS/MyMacUninstaller")" = arm64
codesign --verify --strict --verbose=2 "$app"
