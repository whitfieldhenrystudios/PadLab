#!/bin/bash
# Builds PadLab.app with the Xcode Command Line Tools (no full Xcode needed).
# Install the tools once with:  xcode-select --install
set -euo pipefail
cd "$(dirname "$0")"

APP="build/PadLab.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "Compiling…"
xcrun swiftc -O -parse-as-library \
  -target arm64-apple-macos13.0 \
  -framework IOKit -framework AppKit -framework SwiftUI \
  -framework ServiceManagement -framework ApplicationServices \
  Sources/*.swift -o "$APP/Contents/MacOS/PadLab"

cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"

echo "Built $APP"
echo "Move it to /Applications, then open it:  open \"$APP\""
