#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="../HamsterCursor.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp Info.plist "$app/"
cp Hamster.metal "$app/Resources/"
cp ../LICENSE "$app/Resources/LICENSE"
minimum=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
binary="$app/MacOS/HamsterCursor"
compile_slice() {
  swiftc -O -whole-module-optimization -num-threads 1 -swift-version 5 \
    -target "${1}-apple-macosx${minimum}" *.swift -o "$2"
}

case "${1:-}" in
  --universal)
    slices=$(mktemp -d)
    trap 'rm -rf "$slices"' EXIT
    for architecture in arm64 x86_64; do
      compile_slice "$architecture" "$slices/$architecture"
    done
    xcrun lipo -create "$slices/arm64" "$slices/x86_64" -output "$binary"
    ;;
  "") compile_slice "$(uname -m)" "$binary" ;;
  *) echo "Usage: $0 [--universal]" >&2; exit 2 ;;
esac
"$app/MacOS/HamsterCursor" --icon "$app/Resources/HamsterCursor.icns"
for attempt in 1 2 3; do
  xattr -rd com.apple.FinderInfo "../HamsterCursor.app" 2>/dev/null || true
  if codesign --force --sign - "../HamsterCursor.app"; then
    exit 0
  fi
done
exit 1
