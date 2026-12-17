#!/bin/sh
# Builds Dusk.app into ~/Applications and the redswitch command into ~/.local/bin.
# Both stay outside ~/Documents, so macOS does not ask for Documents access.
set -e
cd "$(dirname "$0")"
app="$HOME/Applications/Dusk.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
[ -f icon/dusk.icns ] || { swift icon/draw.swift icon/dusk.iconset && iconutil -c icns -o icon/dusk.icns icon/dusk.iconset; }
cp icon/dusk.icns "$app/Contents/Resources/dusk.icns"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.aiforoperations.dusk</string>
<key>CFBundleIconFile</key><string>dusk</string>
<key>CFBundleName</key><string>Dusk</string>
<key>CFBundleExecutable</key><string>Dusk</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
swiftc -O -target arm64-apple-macos15.0 -import-objc-header src/bridge.h \
  -F/System/Library/PrivateFrameworks -framework CoreDisplay -framework IOKit \
  -o "$app/Contents/MacOS/Dusk" src/*.swift
codesign --force --sign - "$app"
swiftc -O -o "$HOME/.local/bin/redswitch" src/red_engine.swift src/redswitch/main.swift
echo "built $app"
