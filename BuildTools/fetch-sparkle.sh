#!/bin/bash
# Print the absolute path of the Sparkle kit. Set SPARKLE_DIR for offline builds.
set -euo pipefail
version=2.11.0
archive="Sparkle-$version.tar.xz"
digest=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
url="https://github.com/sparkle-project/Sparkle/releases/download/$version/$archive"

if [[ -n "${SPARKLE_DIR:-}" ]]; then
    kit="$SPARKLE_DIR"
else
    cache="${XDG_CACHE_HOME:-$HOME/Library/Caches}/local.agenthq.office"
    kit="$cache/Sparkle-$version"
    if [[ ! -d "$kit" ]]; then
        mkdir -p "$cache"
        stage="$(mktemp -d "$cache/.fetch.XXXXXXXX")"
        trap 'rm -rf "$stage"' EXIT
        echo "Fetching Sparkle $version from the official release…" >&2
        /usr/bin/curl --fail --silent --show-error --location --proto '=https' \
            --max-time 120 --retry 2 -o "$stage/$archive" "$url"
        (
            cd "$stage"
            printf '%s  %s\n' "$digest" "$archive" | /usr/bin/shasum -a 256 -c - >&2
            mkdir kit
            /usr/bin/tar -xf "$archive" -C kit ./Sparkle.framework ./bin ./LICENSE
            /usr/bin/codesign --verify --strict --deep kit/Sparkle.framework
        )
        mv "$stage/kit" "$kit"
    fi
fi

cd "$kit"
if [[ "$(/usr/bin/plutil -extract CFBundleShortVersionString raw Sparkle.framework/Resources/Info.plist)" != "$version" ]]; then
    echo "Expected Sparkle $version in $kit" >&2
    exit 1
fi
# Check cached and explicitly supplied tools before any release signing.
/usr/bin/shasum -a 256 -c - >/dev/null <<'SUMS'
d83cfc0bf8c162862081d1ebd876ce619a81bd91f78ae384f4c08173f12e66e2  Sparkle.framework/Sparkle
43c249771bafc3aa581228abae00731a012d324691b8292860896635050be76b  bin/sign_update
c37679f98d9121981cf7b2d18592fdc8b44931bffa604acf10c9e11791b6222e  bin/generate_keys
389a4e4e9a32f059775b13a06e25a591445ba229d2838d26dd3e7c0c45127cfe  LICENSE
SUMS
/usr/bin/codesign --verify --strict --deep Sparkle.framework
pwd -P
