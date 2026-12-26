#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo "Requires macOS arm64" >&2; exit 1; }
version=$(awk '$1 == "MARKETING_VERSION" {print $3}' Version.xcconfig)
build=${GITHUB_RUN_NUMBER:-$(awk '$1 == "CURRENT_PROJECT_VERSION" {print $3}' Version.xcconfig)}
component='(0|[1-9][0-9]*)'
if ! [[ "$version" =~ ^$component\.$component\.$component$ && "$build" =~ ^[1-9][0-9]*$ ]]; then
    echo "Expected MAJOR.MINOR.PATCH and a positive build number" >&2
    exit 1
fi
if [[ "${GITHUB_REF_TYPE:-}" == tag && "${GITHUB_REF_NAME:-}" != "v$version" ]]; then
    echo "Tag must match Version.xcconfig: v$version" >&2
    exit 1
fi
echo "MyMacUninstaller $version ($build)"
swift test
args=(-project MyMacUninstaller.xcodeproj -scheme MyMacUninstaller -destination 'platform=macOS,arch=arm64' -derivedDataPath "$PWD/build/Derived")
args+=("CURRENT_PROJECT_VERSION=$build")
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    results="$PWD/build/UITests.xcresult"
    xcodebuild "${args[@]}" -configuration Debug -resultBundlePath "$results" test
    xcrun xcresulttool export attachments --path "$results" --output-path "$PWD/build/screenshots"
else
    xcodebuild "${args[@]}" -configuration Debug test
fi
xcodebuild "${args[@]}" -configuration Release build
app="$PWD/build/Derived/Build/Products/Release/MyMacUninstaller.app"
plist="$app/Contents/Info.plist"
test "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$version"
test "$(plutil -extract CFBundleVersion raw "$plist")" = "$build"
test -f "$app/Contents/Resources/SafetyRules.json"
test -f "$app/Contents/Resources/AppIcon.icns"
test "$(lipo -archs "$app/Contents/MacOS/MyMacUninstaller")" = arm64
codesign --verify --strict --verbose=2 "$app"
