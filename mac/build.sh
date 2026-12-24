#!/bin/bash
# Builds CatLock.app (and CatLock-mac.zip for sharing).
# Needs the Xcode Command Line Tools:  xcode-select --install
set -euo pipefail
cd "$(dirname "$0")"

APP=CatLock.app
FLAGS=(-O -swift-version 5)

rm -rf build "$APP" CatLock-mac.zip
mkdir -p build

# Universal binary (Apple silicon + Intel) if possible, otherwise just this Mac's architecture.
if swiftc "${FLAGS[@]}" -target arm64-apple-macos11 -o build/CatLock-arm64 CatLock.swift &&
   swiftc "${FLAGS[@]}" -target x86_64-apple-macos11 -o build/CatLock-x86_64 CatLock.swift; then
    lipo -create -output build/CatLock build/CatLock-arm64 build/CatLock-x86_64
else
    echo "Universal build failed - building for this Mac only."
    swiftc "${FLAGS[@]}" -o build/CatLock CatLock.swift
fi

# App bundle
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/CatLock "$APP/Contents/MacOS/CatLock"
cp Info.plist "$APP/Contents/Info.plist"

# Icon: the app draws its own cat face, then sips/iconutil turn it into an .icns
ICONSET=build/CatLock.iconset
mkdir -p "$ICONSET"
build/CatLock --render-icon build/icon_1024.png
for s in 16 32 128 256 512; do
    sips -z $s $s build/icon_1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2))
    sips -z $d $d build/icon_1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/CatLock.icns"

# Ad-hoc signature, so macOS can recognise the app when you grant it Accessibility permission
codesign --force --deep --sign - "$APP"

# Zip for sharing
ditto -c -k --keepParent "$APP" CatLock-mac.zip

echo
echo "Built $APP (and CatLock-mac.zip for sharing)."
echo "Run it with:  open $APP"
