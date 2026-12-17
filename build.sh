#!/bin/sh
# Builds Dusk.app into ~/Applications. With --redswitch it also builds the redswitch command
# into ~/.local/bin, which sets red mode from a script.
set -e
cd "$(dirname "$0")"
[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ] || { echo "Dusk needs a Mac with an Apple chip."; exit 1; }
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 15 ] || { echo "Dusk needs macOS 15 or later."; exit 1; }
xcrun --find swiftc >/dev/null 2>&1 || { echo "Install Apple's free Command Line Tools first: xcode-select --install"; exit 1; }
app="$HOME/Applications/Dusk.app"
if pgrep -xq Dusk; then osascript -e 'tell application id "io.aiforoperations.dusk" to quit'; sleep 1; fi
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
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
swiftc -O -target arm64-apple-macos15.0 -import-objc-header src/bridge.h \
  -F/System/Library/PrivateFrameworks -framework CoreDisplay -framework IOKit \
  -o "$app/Contents/MacOS/Dusk" src/*.swift
codesign --force --sign - "$app"
if [ "$1" = --redswitch ]; then
  mkdir -p "$HOME/.local/bin"
  swiftc -O -o "$HOME/.local/bin/redswitch" src/red_engine.swift src/redswitch/main.swift
fi
echo "built $app"
