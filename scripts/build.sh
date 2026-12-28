#!/bin/sh
# Builds a universal build/Navring.app and a release zip. Pass `install` to also copy it to /Applications.
# ARCHS=arm64 builds for one architecture only, which is quicker while developing.
set -eu
cd "$(dirname "$0")/.."
APP=build/Navring.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
ARCHS=${ARCHS:-"arm64 x86_64"}

rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Each architecture gets its own scratch folder, because SwiftPM locks it, so they can build at the same time
SLICES= PIDS=
for arch in $ARCHS; do
    swift build -c release --arch "$arch" --product Navring --scratch-path ".build/release-$arch" &
    PIDS="$PIDS $!"
done
for pid in $PIDS; do wait "$pid"; done
for arch in $ARCHS; do
    BIN=$(swift build -c release --arch "$arch" --scratch-path ".build/release-$arch" --show-bin-path)
    cp "$BIN/Navring" "build/Navring-$arch"
    SLICES="$SLICES build/Navring-$arch"
done
lipo -create $SLICES -output "$APP/Contents/MacOS/Navring"
rm $SLICES
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/"
codesign --force --sign "${SIGN_IDENTITY:--}" --options runtime --entitlements Resources/Navring.entitlements "$APP"
ditto -c -k --keepParent "$APP" "build/Navring-$VERSION.zip"
echo "Built $APP and build/Navring-$VERSION.zip"

if [ "${1:-}" = install ]; then
    osascript -e 'quit app id "io.github.josthedude.Navring"' 2>/dev/null || true # a clean quit resets Awake and Focus
    sleep 1
    rm -rf /Applications/Navring.app && cp -R "$APP" /Applications/
    open /Applications/Navring.app
    echo "Installed and launched /Applications/Navring.app"
fi
