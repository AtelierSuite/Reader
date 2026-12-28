#!/bin/zsh
set -euo pipefail
HERE=${0:A:h}
export DEVICE=${DEVICE:-iPhone}
if [[ ${1:-} == --help ]]; then
    echo "DEVICE=iPhone UDID=<simulator> AGENT_DEVICE=<bound command> ./capture.sh [en] [ja]"
    echo "Use SKIP_BUILD=1 to reuse a prepared app or ONLY=01-example,02-example to retake specific shots."
    "$HERE/compose.swift" --list
    exit 0
fi
[[ $DEVICE == iPhone || $DEVICE == iPad ]] || { echo "Use DEVICE=iPhone or DEVICE=iPad" >&2; exit 2; }
slot=${(U)DEVICE}_UDID
export UDID=${UDID:-${(P)slot:-}}
[[ -n $UDID && -x ${AGENT_DEVICE:-} ]] || { echo "Set UDID and AGENT_DEVICE to the pair from device_open" >&2; exit 2; }
export SCREENSHOT_ROOT=${SCREENSHOT_ROOT:-$HERE}
export SCREENSHOT_IDS=$("$HERE/compose.swift" --list "$DEVICE" | cut -f2 | paste -sd, -)
[[ -n $SCREENSHOT_IDS ]] || exit 1
export DERIVED_DATA=${DERIVED_DATA:-/tmp/ReaderScreenshotsDD}
languages=("$@")
(( $# )) || languages=(en ja)
for lang in $languages; do
    [[ $lang == en || $lang == ja ]] || { echo "Use en or ja" >&2; exit 2; }
done
if [[ ${SKIP_BUILD:-0} == 1 ]]; then
    "$HERE/prepare.sh" install
else
    "$HERE/prepare.sh" prepare
fi
DEVELOPER="$(xcode-select -p)/Platforms/MacOSX.platform/Developer"
for lang in $languages; do
    export SCREENSHOT_LANGUAGE=$lang
    export SCREENSHOT_DIR="$SCREENSHOT_ROOT/Raw/$DEVICE/$lang"
    export SCREENSHOT_RUN=$(uuidgen)
    container=$(xcrun simctl get_app_container "$UDID" com.tsubuzaki.AtelierScreenshots.Reader data)
    [[ -n $container && $container == */Containers/Data/Application/* ]] || exit 1
    export SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-$(date +%s)}
    PYTHONDONTWRITEBYTECODE=1 python3 "$HERE/Seed/seed.py" --media-grid --language "$lang" --container "$container/Library/Caches/$SCREENSHOT_RUN"
    DYLD_FRAMEWORK_PATH="$DEVELOPER/Library/Frameworks" DYLD_LIBRARY_PATH="$DEVELOPER/usr/lib" \
        xcrun swift -F "$DEVELOPER/Library/Frameworks" -I "$DEVELOPER/usr/lib" -L "$DEVELOPER/usr/lib" \
        -lXCTestSwiftSupport "$HERE/Capture/AppStoreScreenshots.swift"
done
