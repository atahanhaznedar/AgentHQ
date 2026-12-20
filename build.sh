#!/bin/bash
# Build with Apple's command line tools and the pinned Sparkle release.
set -euo pipefail
src="$(cd "$(dirname "$0")" && pwd)"
dest="${1:-$(mktemp -d "${TMPDIR:-/tmp}/AgentHQ.XXXXXXXX")}"
mkdir -p "$dest"
mode="${2:-}"
dest="$(cd "$dest" && pwd)"
bundle="$dest/AgentHQ.app"
if [[ -e "$bundle" ]]; then
    echo "An app already exists at $bundle. Choose another destination folder." >&2
    exit 1
fi

for room in office nordic garden orbit; do
    for suffix in "" "-night" "-mask"; do
        image="$src/Web/assets/$room$suffix.webp"
        [[ -s "$image" ]] || { echo "Missing scene artwork: $image" >&2; exit 1; }
    done
done
for image in "$src"/Web/assets/{people/{0..16}{,-face},cafe/counter{,-night}}.webp; do
    [[ -s "$image" ]] || { echo "Missing office artwork: $image" >&2; exit 1; }
done

sparkle="$("$src/BuildTools/fetch-sparkle.sh")"
# File-provider folders may add Finder metadata while the bundle is unsigned.
stage="$(mktemp -d "${TMPDIR:-/tmp}/AgentHQ-build.XXXXXXXX")"
contents="$stage/AgentHQ.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$contents/Frameworks"
cp "$src/Info.plist" "$contents/Info.plist"
cp "$src/AgentHQ.icns" "$contents/Resources/AgentHQ.icns"
/usr/bin/ditto --noextattr --norsrc "$src/Web" "$contents/Resources/Web"
# Keep the framework's symlinks, helpers, and nested code signatures intact.
/usr/bin/ditto --noextattr --norsrc "$sparkle/Sparkle.framework" "$contents/Frameworks/Sparkle.framework"
cp "$sparkle/LICENSE" "$contents/Resources/Sparkle-LICENSE.txt"

flags=(-swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx13.0")
flags+=(-F "$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker '@executable_path/../Frameworks')
if [[ -n "${SWIFT_MODULECACHE_PATH:-}" ]]; then
    flags+=(-module-cache-path "$SWIFT_MODULECACHE_PATH")
fi
if [[ "$mode" = "--smoke-test" ]]; then
    flags+=(-D APP_TEST "$src/Tests/OfficeSmoke.swift" "$src/Tests/MotionSmoke.swift")
    plutil -replace CFBundleIdentifier -string local.agenthq.smoketest "$contents/Info.plist"
elif [[ "$mode" = "--talk-preview" || "$mode" = "--talk-ui-test" ]]; then
    flags+=(-D TALK_PREVIEW)
    plutil -replace CFBundleIdentifier -string local.agenthq.talkpreview "$contents/Info.plist"
    plutil -replace CFBundleDisplayName -string "AgentHQ Talk" "$contents/Info.plist"
    plutil -replace CFBundleName -string "AgentHQ Talk" "$contents/Info.plist"
    if [[ "$mode" = "--talk-ui-test" ]]; then
        flags+=(-D TALK_UI_TEST "$src/Tests/TalkUI.swift")
        plutil -replace CFBundleIdentifier -string local.agenthq.talkuitest "$contents/Info.plist"
    else
        flags+=(-O -whole-module-optimization)
    fi
elif [[ -z "$mode" ]]; then
    flags+=(-O -whole-module-optimization)
else
    echo "Unknown AgentHQ build mode: $mode" >&2
    exit 1
fi
plutil -lint "$contents/Info.plist"
xcrun swiftc "${flags[@]}" "$src"/Source/*.swift -lsqlite3 -framework WebKit -framework AppKit -o "$contents/MacOS/AgentHQ"
/usr/bin/codesign --force --sign - --timestamp=none "$stage/AgentHQ.app"
/usr/bin/codesign --verify --strict --deep "$stage/AgentHQ.app"
mv "$stage/AgentHQ.app" "$bundle"
rmdir "$stage"
/usr/bin/codesign --verify --strict --deep "$bundle"
echo "Built $bundle"
