#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="../HamsterCursor.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp Info.plist "$app/"
cp Hamster.metal "$app/Resources/"
swiftc -O -whole-module-optimization -num-threads 1 -swift-version 5 *.swift -o "$app/MacOS/HamsterCursor"
"$app/MacOS/HamsterCursor" --icon "$app/Resources/HamsterCursor.icns"
for attempt in 1 2 3; do
  xattr -rd com.apple.FinderInfo "../HamsterCursor.app" 2>/dev/null || true
  if codesign --force --sign - "../HamsterCursor.app"; then
    exit 0
  fi
done
exit 1
