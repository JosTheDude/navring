#!/bin/sh
# Builds a universal build/Navring.app, the disk image people download, and the zip that Homebrew and the updater use. Pass `install` to also copy it to /Applications.
# ARCHS=arm64 builds for one architecture only, which is quicker while developing.
set -eu
cd "$(dirname "$0")/.."
APP=build/Navring.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
ARCHS=${ARCHS:-"arm64 x86_64"}
# The team that will sign with a Developer ID. Empty until there is one: see docs/NOTARIZATION.md
APPLE_TEAM_ID=${APPLE_TEAM_ID:-}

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
sign() { codesign --force --sign "${SIGN_IDENTITY:--}" --options runtime --entitlements Resources/Navring.entitlements "$@" "$APP"; }
case "${SIGN_IDENTITY:-}" in
"Developer ID Application: "*) sign --timestamp ;; # notarization needs Apple's timestamp
"JosTheDude Code Signing")
    # The updater only installs what fits the running app's own rule, so the last releases with this certificate must already accept the Developer ID
    if [ -n "$APPLE_TEAM_ID" ]; then
        sign --requirements "=designated => identifier \"io.github.josthedude.Navring\" and (certificate leaf = H\"b582ff449771cbd029196763067f66b381162225\" or (anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = \"$APPLE_TEAM_ID\"))"
    else
        sign
    fi ;;
*) sign ;;
esac
if [ -n "${NOTARY_KEY_ID:-}" ]; then
    ditto -c -k --keepParent "$APP" build/notarize.zip
    xcrun notarytool submit build/notarize.zip --key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait --timeout 30m
    rm build/notarize.zip
    # Before packaging, so that the copies in the zip and the disk image open without internet. Fails if Apple said no.
    xcrun stapler staple "$APP"
fi
ditto -c -k --keepParent "$APP" "build/Navring-$VERSION.zip"

# The disk image: the app beside a link to Applications, laid out by the files that scripts/disk-image.* made
DISK=build/disk
mkdir "$DISK"
ditto "$APP" "$DISK/Navring.app"
ln -s /Applications "$DISK/Applications"
cp Resources/disk-image/background.tiff "$DISK/.background.tiff"
cp Resources/disk-image/DS_Store "$DISK/.DS_Store"
# hdiutil sometimes fails with "Resource busy" while macOS scans the new files
for try in 1 2 3 4 5; do
    hdiutil create -quiet -ov -srcfolder "$DISK" -volname Navring -fs HFS+ -format ULMO "build/Navring-$VERSION.dmg" && break
    [ "$try" -lt 5 ] || exit 1
    sleep 3
done
rm -rf "$DISK"
echo "Built $APP, build/Navring-$VERSION.dmg and build/Navring-$VERSION.zip"

if [ "${1:-}" = install ]; then
    osascript -e 'quit app id "io.github.josthedude.Navring"' 2>/dev/null || true # a clean quit resets Awake and Focus
    sleep 1
    rm -rf /Applications/Navring.app && cp -R "$APP" /Applications/
    open /Applications/Navring.app
    echo "Installed and launched /Applications/Navring.app"
fi
