#!/usr/bin/env bash
# Builds Mistara.app beside this file, or in the folder given. The command line is Mistara.app/Contents/MacOS/Mistara.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
v=$(cat "$here/VERSION")
a=${1:-$here}/Mistara.app
swift build -c release --product Mistara --package-path "$here"
mkdir -p "$a/Contents/MacOS" "$a/Contents/Resources"
cp "$here/.build/release/Mistara" "$a/Contents/MacOS/Mistara"
cat > "$a/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleExecutable</key><string>Mistara</string><key>CFBundleIconFile</key><string>Mistara</string><key>CFBundleIdentifier</key><string>local.mistara</string><key>CFBundleName</key><string>Mistara</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>$v</string><key>LSMinimumSystemVersion</key><string>14.0</string><key>NSHighResolutionCapable</key><true/></dict></plist>
P
cp "$here/Resources/Compile.java" "$here/Resources/Mistara.icns" "$a/Contents/Resources/"
codesign -s - -f "$a" 2>/dev/null || true
echo "$a"
