#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SPARKLE_PRIVATE_KEY:?Configure the Sparkle signing secret}"
key=$SPARKLE_PRIVATE_KEY
unset SPARKLE_PRIVATE_KEY
: "${GITHUB_REF_NAME:?Missing release tag}"
: "${GITHUB_REPOSITORY:?Missing repository}"
[[ "$GITHUB_REPOSITORY" == "samuelvi/my-mac-uninstaller" ]] || { echo "Unexpected release repository" >&2; exit 1; }
signer="$PWD/build/Derived/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update"
plist="$PWD/build/Derived/Build/Products/Release/MyMacUninstaller.app/Contents/Info.plist"
cd "${1:?Missing artifact directory}"
archive=MyMacUninstaller-arm64.zip
shasum -a 256 -c SHA256SUMS

sign_update() {
    printf '%s\n' "$key" | "$signer" --ed-key-file - "$@"
}

signature=$(sign_update -p "$archive")
public_key=$(plutil -extract SUPublicEDKey raw "$plist")
# Verify against the key shipped to clients, not just the key used by sign_update.
swift - "$public_key" "$signature" "$archive" <<'SWIFT'
import CryptoKit
import Foundation
let args = CommandLine.arguments
guard let bytes = Data(base64Encoded: args[1]), let signature = Data(base64Encoded: args[2]) else { exit(1) }
let key = try Curve25519.Signing.PublicKey(rawRepresentation: bytes)
let archive = try Data(contentsOf: URL(fileURLWithPath: args[3]))
guard key.isValidSignature(signature, for: archive) else {
    print("The Sparkle signing key does not match the public key in the app.")
    exit(1)
}
SWIFT

bundle=$(plutil -extract CFBundleIdentifier raw "$plist")
[[ "$bundle" == "org.mymacuninstaller.app" ]] || { echo "Unexpected app identifier" >&2; exit 1; }
build=$(plutil -extract CFBundleVersion raw "$plist")
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
minimum=$(plutil -extract LSMinimumSystemVersion raw "$plist")
length=$(stat -f %z "$archive")
cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>MyMacUninstaller</title>
    <sparkle:bundleIdentifier>$bundle</sparkle:bundleIdentifier>
    <item>
      <title>$GITHUB_REF_NAME</title>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <enclosure url="https://github.com/$GITHUB_REPOSITORY/releases/download/$GITHUB_REF_NAME/$archive"
                 sparkle:edSignature="$signature" length="$length" type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
sign_update appcast.xml
sign_update --verify appcast.xml
xmllint --noout appcast.xml
shasum -a 256 appcast.xml >> SHA256SUMS
