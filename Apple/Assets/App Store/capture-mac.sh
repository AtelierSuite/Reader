#!/bin/zsh
set -euo pipefail
HERE=${0:A:h}
DD=${MAC_DERIVED_DATA:-/tmp/ReaderScreenshotsMacDD}
if [[ ${1:-} == --help ]]; then
    print "Use ./capture-mac.sh [en] [ja] with the shared macOS VM running."
    print "Set SKIP_BUILD=1 only if prepare-mac.sh is current."
    "$HERE/compose.swift" --list Mac
    exit 0
fi
languages=("$@")
(( $# )) || languages=(en ja)
for lang in $languages; do
    [[ $lang == en || $lang == ja ]] || exit 2
done
if [[ ${SKIP_BUILD:-0} != 1 ]]; then "$HERE/prepare-mac.sh"; fi
build=$(<"$DD/isolated-mac-path")
[[ $build == "$DD"/Isolated.* && -x $build/MacWindow ]] || exit 1
data=$(mktemp -d "$DD/Samples.XXXXXX")
for lang in $languages; do
    mkdir "$data/$lang"
    export ATELIER_SEED_ROOT="$data"
    export SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-$(date +%s)}
    PYTHONDONTWRITEBYTECODE=1 python3 "$HERE/Seed/seed.py" --media-grid --language "$lang" --container "$data/Seed-$lang"
    cp -R "$data/Seed-$lang/." "$data/$lang/"
done
PYTHONDONTWRITEBYTECODE=1 python3 "$HERE/Capture/MacRun.py" --data "$data" --build "$build" $languages
