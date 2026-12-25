#!/bin/sh
# Builds build/Perch.app, signed for local use.
set -eu
cd "$(dirname "$0")/.."
swift build -c release
app=build/Perch.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Perch" "$app/Contents/MacOS/Perch"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# A real certificate lets macOS remember Perch's permissions between builds.
found=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${SIGN_IDENTITY:-${found:--}}" "$app"
echo "Built $app"
