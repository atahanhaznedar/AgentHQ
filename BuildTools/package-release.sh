#!/bin/bash
# Prepare the assets for one GitHub release. The signing key stays in Keychain.
set -euo pipefail
export LC_ALL=C
fail() { echo "AgentHQ release: $*" >&2; exit 1; }
[[ $# == 2 ]] || fail "Usage: $0 /path/to/AgentHQ.app /path/to/empty/output-dir"

tools="$(cd "$(dirname "$0")" && pwd -P)"
app="$(cd "$1" && pwd -P)"
[[ "${app##*/}" == AgentHQ.app ]] || fail "Expected an AgentHQ.app bundle."
mkdir -p "$2"
out="$(cd "$2" && pwd -P)"
[[ "$out/" != "$app/"* ]] || fail "Choose an output folder outside AgentHQ.app."
[[ -z "$(ls -A "$out")" ]] || fail "Output folder must be empty."

account=local.agenthq.office
releases=https://github.com/atahanhaznedar/AgentHQ/releases
zip=AgentHQ-Mac-arm64.zip
info() { /usr/bin/plutil -extract "$1" raw -expect "${2:-string}" "$app/Contents/Info.plist"; }
[[ "$(info CFBundleIdentifier)" == "$account" ]] || fail "Only production builds can be packaged."
[[ "$(info CFBundleExecutable)" == AgentHQ ]] || fail "Unexpected executable."
[[ "$(info SUFeedURL)" == "$releases/latest/download/appcast.xml" ]] || fail "Unexpected update feed."
for setting in SURequireSignedFeed SURequireFeedBundleIdentifier SUVerifyUpdateBeforeExtraction; do
    [[ "$(info "$setting" bool)" == true ]] || fail "$setting must be enabled."
done
version="$(info CFBundleShortVersionString)"
build="$(info CFBundleVersion)"
minimum="$(info LSMinimumSystemVersion)"
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || fail "Invalid release version."
[[ "$build" =~ ^[1-9][0-9]*$ ]] || fail "Expected a positive build number."
[[ "$minimum" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || fail "Invalid minimum system version."
/usr/bin/lipo "$app/Contents/MacOS/AgentHQ" -verify_arch arm64
/usr/bin/codesign --verify --deep --strict "$app"

# fetch-sparkle.sh validates the kit even when SPARKLE_DIR is supplied.
kit="$("$tools/fetch-sparkle.sh")"
cmp -s "$kit/Sparkle.framework/Sparkle" "$app/Contents/Frameworks/Sparkle.framework/Sparkle" \
    || fail "The embedded Sparkle framework does not match the pinned kit."
publicKey="$(info SUPublicEDKey)"
[[ "$publicKey" =~ ^[A-Za-z0-9+/]{43}=$ ]] || fail "Invalid Sparkle public key."
key="$("$kit/bin/generate_keys" --account "$account" -p)"
[[ "$key" == "$publicKey" ]] || fail "The signing key does not match this app."
sign_update() { "$kit/bin/sign_update" --account "$account" "$@"; }

stage="$(mktemp -d "$out/.package.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
cd "$stage"
/usr/bin/ditto --noextattr --norsrc -c -k --keepParent "$app" "$zip"
# Verify the exact bundle that users will extract, including framework symlinks.
/usr/bin/ditto -x -k "$zip" extracted
/usr/bin/codesign --verify --deep --strict extracted/AgentHQ.app
signature="$(sign_update -p "$zip")"
[[ "$signature" =~ ^[A-Za-z0-9+/]{86}==$ ]] || fail "Unexpected archive signature."
sign_update --verify "$zip" "$signature"

cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>AgentHQ</title>
    <sparkle:bundleIdentifier>$account</sparkle:bundleIdentifier>
    <item>
      <title>AgentHQ $version</title>
      <pubDate>$(date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
      <enclosure url="$releases/download/v$version/$zip" length="$(stat -f %z "$zip")"
                 sparkle:edSignature="$signature" type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
sign_update appcast.xml
sign_update --verify appcast.xml
/usr/bin/shasum -a 256 "$zip" appcast.xml > SHA256SUMS.txt
mv "$zip" appcast.xml SHA256SUMS.txt "$out/"
echo "Verified release assets for v$version (build $build) in $out"
