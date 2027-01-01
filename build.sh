#!/bin/zsh
# Builds Mistara.app beside this file, or in the folder given. The command line is Mistara.app/Contents/MacOS/Mistara.
set -e
here=${0:A:h}; a=${1:-$here}/Mistara.app; mkdir -p $a/Contents/MacOS; v=$(cat $here/VERSION)
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 $here/*.swift -o $a/Contents/MacOS/Mistara
cat > $a/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleExecutable</key><string>Mistara</string><key>CFBundleIconFile</key><string>Mistara</string><key>CFBundleIdentifier</key><string>local.mistara</string><key>CFBundleName</key><string>Mistara</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>$v</string><key>LSMinimumSystemVersion</key><string>14.0</string><key>NSHighResolutionCapable</key><true/></dict></plist>
P
mkdir -p $a/Contents/Resources; cp $here/Compile.java $here/Mistara.icns $a/Contents/Resources/
codesign -s - -f $a 2>/dev/null; echo $a
