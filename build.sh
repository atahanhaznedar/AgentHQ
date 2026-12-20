#!/bin/bash
# Build a local Mac app with Apple's command line tools. No downloads required.
set -euo pipefail
src="$(cd "$(dirname "$0")" && pwd)"
dest="${1:-$(mktemp -d "${TMPDIR:-/tmp}/AgentHQ.XXXXXXXX")}"
mkdir -p "$dest"
dest="$(cd "$dest" && pwd)"
bundle="$dest/AgentHQ.app"
if [[ -e "$bundle" ]]; then
    echo "An app already exists at $bundle. Choose another destination folder." >&2
    exit 1
fi

# File-provider folders may add Finder metadata while the bundle is unsigned.
stage="$(mktemp -d "${TMPDIR:-/tmp}/AgentHQ-build.XXXXXXXX")"
contents="$stage/AgentHQ.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "$src/Info.plist" "$contents/Info.plist"
cp "$src/AgentHQ.icns" "$contents/Resources/AgentHQ.icns"
/usr/bin/ditto --noextattr --norsrc "$src/Web" "$contents/Resources/Web"

flags=(-swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx13.0")
if [[ -n "${SWIFT_MODULECACHE_PATH:-}" ]]; then
    flags+=(-module-cache-path "$SWIFT_MODULECACHE_PATH")
fi
if [[ "${2:-}" = "--smoke-test" ]]; then
    flags+=(-D APP_TEST "$src/Tests/OfficeSmoke.swift" "$src/Tests/MotionSmoke.swift")
    plutil -replace CFBundleIdentifier -string local.agenthq.smoketest "$contents/Info.plist"
else
    flags+=(-O -whole-module-optimization)
fi
plutil -lint "$contents/Info.plist"
xcrun swiftc "${flags[@]}" "$src"/Source/*.swift -lsqlite3 -framework WebKit -framework AppKit -o "$contents/MacOS/AgentHQ"
/usr/bin/codesign --force --sign - --timestamp=none "$stage/AgentHQ.app"
/usr/bin/codesign --verify --strict --deep "$stage/AgentHQ.app"
mv "$stage/AgentHQ.app" "$bundle"
rmdir "$stage"
/usr/bin/codesign --verify --strict --deep "$bundle"
echo "Built $bundle"
