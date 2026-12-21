#!/bin/sh
# Baut "QR-Karten.app" (Apple Silicon und Intel) neben dieses Skript.
set -e
cd "$(dirname "$0")"
APP="QR-Karten.app"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

for arch in arm64 x86_64; do
  xcrun swiftc -O -parse-as-library -target "$arch-apple-macosx13.0" App.swift -o "$TMP/$arch"
done
mkdir -p "$APP/Contents/MacOS"
lipo -create "$TMP/arm64" "$TMP/x86_64" -output "$APP/Contents/MacOS/QRKarten"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>QRKarten</string>
  <key>CFBundleIdentifier</key><string>local.qrkarten</string>
  <key>CFBundleName</key><string>QR-Karten</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Fertig: $(pwd)/$APP"
