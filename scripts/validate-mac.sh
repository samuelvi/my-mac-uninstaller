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
if [[ "${GITHUB_REF_TYPE:-}" == tag ]]; then
    tag=${GITHUB_REF_NAME:-}
    suffix=${tag#"v$version"}
    if [[ "$suffix" == "$tag" || ( -n "$suffix" && ! "$suffix" =~ ^-beta\.[1-9][0-9]*$ ) ]]; then
        echo "Expected v$version or v$version-beta.N" >&2
        exit 1
    fi
    : "${SPARKLE_PUBLIC_KEY:?Configure the Sparkle public key before tagging a release}"
fi
if [[ -n "${SPARKLE_PUBLIC_KEY:-}" && ! "$SPARKLE_PUBLIC_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
    echo "Invalid Sparkle public key" >&2
    exit 1
fi
echo "MyMacUninstaller $version ($build)"
swift test
args=(-project MyMacUninstaller.xcodeproj -scheme MyMacUninstaller -destination 'platform=macOS,arch=arm64' -derivedDataPath "$PWD/build/Derived")
args+=(-onlyUsePackageVersionsFromResolvedFile "CURRENT_PROJECT_VERSION=$build" "SPARKLE_PUBLIC_KEY=${SPARKLE_PUBLIC_KEY:-}")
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
test "$(plutil -extract SUFeedURL raw "$plist")" = "https://github.com/samuelvi/my-mac-uninstaller/releases/latest/download/appcast.xml"
if [[ -n "${SPARKLE_PUBLIC_KEY:-}" ]]; then
    test "$(plutil -extract SUPublicEDKey raw "$plist")" = "$SPARKLE_PUBLIC_KEY"
fi
for flag in SUVerifyUpdateBeforeExtraction SURequireSignedFeed SURequireFeedBundleIdentifier; do
    test "$(plutil -extract "$flag" raw "$plist")" = true
done
for flag in SUAllowsAutomaticUpdates SUEnableAutomaticChecks SUAllowsPackageUpdates; do
    test "$(plutil -extract "$flag" raw "$plist")" = false
done
test "$(plutil -extract SUSignedFeedFailureExpirationInterval raw "$plist")" = 0
framework="$app/Contents/Frameworks/Sparkle.framework"
test -x "$framework/Sparkle"
test -x "$framework/Autoupdate"
test -x "$framework/Versions/Current/Updater.app/Contents/MacOS/Updater"
test -f "$app/Contents/Resources/SafetyRules.json"
test -f "$app/Contents/Resources/AppIcon.icns"
test "$(lipo -archs "$app/Contents/MacOS/MyMacUninstaller")" = arm64
codesign --verify --deep --strict --verbose=2 "$app"
