#!/bin/sh
set -eu
products="${1:?Pass the macOS Debug products directory}"
directory="$(mktemp -d)"
trap 'rm -rf "$directory"' EXIT
for source in "$(dirname "$0")"/*.swift; do
    executable="$directory/$(basename "$source" .swift)"
    set -- "$source"
    if [ "$(basename "$source")" = ArticleWindowChecks.swift ]; then
        set -- "$source" "$(dirname "$0")/../App/Article Feed/ArticleWindow.swift" "$(dirname "$0")/../App/Article Viewer/ArticleVisibilityTracker.swift"
    fi
    xcrun swiftc -I "$products" -F "$products" -framework Hanami \
        -Xlinker -rpath -Xlinker "$products" "$@" -o "$executable"
    "$executable"
done
