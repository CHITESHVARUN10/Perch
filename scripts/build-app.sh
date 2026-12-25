#!/bin/sh
# Builds build/Perch.app, signed for local use.
set -eu
cd "$(dirname "$0")/.."
swift build -c release
bin=$(swift build -c release --show-bin-path)
app=build/Perch.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# Without names only a debugger needs, it's less than half the size.
strip -o "$app/Contents/MacOS/Perch" "$bin/Perch"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# A real certificate lets macOS remember Perch's permissions between builds.
found=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
# The hardened runtime stops other programs from loading their code into Perch and using its permissions.
codesign --force --options runtime --sign "${SIGN_IDENTITY:-${found:--}}" "$app"
echo "Built $app"
