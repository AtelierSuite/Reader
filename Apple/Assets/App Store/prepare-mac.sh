#!/bin/zsh
set -euo pipefail
export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:$PATH"
HERE=${0:A:h}
BASE="$HERE/../.."
NAME="Reader"
PROJECT="$BASE/SakuraRSS.xcodeproj"
DD=${MAC_DERIVED_DATA:-/tmp/${NAME}ScreenshotsMacDD}
[[ $DD == /* && ${DD:A} != / && ${DD:A} != ${BASE:A} && ${DD:A} != ${BASE:A}/* ]] || exit 2
mkdir -p "$DD"
deadline=$((SECONDS + 600))
while [[ ${SLOT_CHECKED:-0} != 1 ]]; do
    load=$(uptime | awk -F 'load averages?: ' '{print $2}' | awk '{print $1}')
    pressure=$(sysctl -n kern.memorystatus_vm_pressure_level)
    xcode=$(ps -Aww -o ucomm=,args= | awk '$1=="xcodebuild" && !(/test-without-building/ && /AgentDeviceRunner/) {n++} END {print n+0}')
    others=$(ps -Aww -o ucomm=,args= | awk '$1=="cargo" || $1=="gradle" || ($1=="swiftc" && / -O(fast|size)?( |$)/) || ($1=="java" && /org.gradle.launcher.GradleMain/) {n++} END {print n+0}')
    limit=2
    if (( pressure > 1 )); then limit=1; fi
    if (( xcode + others < limit && load <= 30 )); then break; fi
    if (( SECONDS >= deadline )); then
        print -u2 "Waited 10 minutes for a build slot. Xcode $xcode, other tools $others, pressure $pressure, load $load."
        break
    fi
    sleep 2
done
jobs=${SCREENSHOT_JOBS:-4}
[[ $jobs == [1-4] ]] || { print -u2 "Use 1–4 build jobs"; exit 2; }

xcodebuild -project "$PROJECT" -scheme "Sakura for Mac" -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$DD" -jobs "$jobs" -skipPackageUpdates \
  'OTHER_SWIFT_FLAGS=$(inherited) -j1 -driver-batch-count 1' \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) DEBUG ATELIER_SCREENSHOTS' \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build -quiet
SOURCE="$DD/Build/Products/Debug/$NAME.app"
[[ -f "$SOURCE/Contents/Info.plist" ]] || { print -u2 "Missing $SOURCE"; exit 1; }
DEST=$(mktemp -d "$DD/Isolated.XXXXXX")
APP="$DEST/$NAME.app"
/usr/bin/rsync -a --exclude='/Contents/PlugIns' --exclude='/Contents/Extensions' "$SOURCE/" "$APP/"
PLIST="$APP/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "com.tsubuzaki.AtelierScreenshots.$NAME" "$PLIST"
plutil -insert AtelierScreenshotBuild -bool YES "$PLIST"
for key in CFBundleURLTypes NSUbiquitousContainers NSUserActivityTypes; do
    plutil -remove "$key" "$PLIST" 2>/dev/null || true
done
for nested in "$APP"/Contents/Frameworks/*.(dylib|framework)(N); do
    codesign --force --sign - --timestamp=none "$nested"
done
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --deep --strict "$APP"
xcrun swiftc "$HERE/Capture/MacWindow.swift" -o "$DEST/MacWindow"
codesign --force --sign - --timestamp=none "$DEST/MacWindow"
print -r -- "$DEST" > "$DD/isolated-mac-path"
