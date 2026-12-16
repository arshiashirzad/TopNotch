#!/bin/zsh
# Build TopNotch.app and install to /Applications. Usage: ./build.sh
set -e
cd "${0:a:h}"
# a local build reports the latest release tag, so the in-app updater doesn't offer that same release back
: ${VERSION:=$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//')}
: ${VERSION:=1.0.0}
# SwiftUI in the macOS 27 SDK needs a macro plugin that only Xcode ships; Command Line Tools alone build against an older SDK
if [[ -z $SDKROOT && ! -e "$(xcode-select -p)/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" && \
      ! -e "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]]; then
  for sdk in /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk(NOn); do export SDKROOT=$sdk; break; done
fi
swift build -c release
APP=/Applications/TopNotch.app
pkill -x TopNotch || true
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/TopNotch "$APP/Contents/MacOS/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.arshia.topnotch</string>
  <key>CFBundleName</key><string>TopNotch</string>
  <key>CFBundleExecutable</key><string>TopNotch</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSAppleEventsUsageDescription</key><string>TopNotch controls Spotify and Music and lists web tabs in Google Chrome for notch TV.</string>
  <key>NSAudioCaptureUsageDescription</key><string>TopNotch sets the volume of each app from the Music mixer.</string>
</dict></plist>
PLIST
# stable identity => macOS keeps Full Disk Access / Automation grants across rebuilds; ad-hoc fallback elsewhere
ID="TopNotch Dev"; security find-identity -p codesigning | grep -q "$ID" || ID=-
codesign --force --sign "$ID" "$APP"
open "$APP"
echo "running: $APP"
