#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
repo=samuelvi/my-mac-uninstaller
account=org.mymacuninstaller.app
existing=$(gh variable list --repo "$repo" --json name,value --jq '.[] | select(.name == "SPARKLE_PUBLIC_KEY") | .value')
secrets=$(gh secret list --repo "$repo" --json name --jq '.[].name')
if grep -qx SPARKLE_PRIVATE_KEY <<< "$secrets"; then
    echo "SPARKLE_PRIVATE_KEY already exists. Refusing to replace the signing identity." >&2
    exit 1
fi

xcodebuild -resolvePackageDependencies -onlyUsePackageVersionsFromResolvedFile \
    -project MyMacUninstaller.xcodeproj -scheme MyMacUninstaller -derivedDataPath "$PWD/build/Derived"
keys=build/Derived/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys
"$keys" --account "$account"
public=$("$keys" --account "$account" -p)
if [[ -n "$existing" ]]; then
    [[ "$existing" == "$public" ]] || { echo "Sparkle public key mismatch" >&2; exit 1; }
else
    gh variable set SPARKLE_PUBLIC_KEY --repo "$repo" --body "$public"
fi

umask 077
work=$(mktemp -d "${TMPDIR:-/tmp}/sparkle.XXXXXXXX")
trap 'rm -f "$work/key"; rmdir "$work"' EXIT
"$keys" --account "$account" -x "$work/key"
gh secret set SPARKLE_PRIVATE_KEY --repo "$repo" < "$work/key"
