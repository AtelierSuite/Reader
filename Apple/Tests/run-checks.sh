#!/bin/sh
set -eu
products="${1:?Pass the macOS Debug products directory}"
directory="$(mktemp -d)"
trap 'rm -rf "$directory"' EXIT
for source in "$(dirname "$0")"/*.swift; do
    executable="$directory/$(basename "$source" .swift)"
    xcrun swiftc -I "$products" -F "$products" -framework Hanami \
        -Xlinker -rpath -Xlinker "$products" "$source" -o "$executable"
    "$executable"
done
