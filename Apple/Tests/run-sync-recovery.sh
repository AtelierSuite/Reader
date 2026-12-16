#!/bin/sh
set -eu
products="${1:?Pass the macOS Debug products directory}"
executable="$(mktemp -d)/SyncRecovery"
trap 'rm -f "$executable"; rmdir "$(dirname "$executable")"' EXIT
xcrun swiftc -I "$products" -F "$products" -framework Hanami \
    -Xlinker -rpath -Xlinker "$products" "$(dirname "$0")/SyncRecovery.swift" -o "$executable"
"$executable"
