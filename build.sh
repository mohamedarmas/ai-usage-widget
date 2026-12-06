#!/bin/zsh
# Builds "AI Usage Widget.app" in ./build
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
BIN=$(swift build -c release --show-bin-path)
APP="build/AI Usage Widget.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/AIUsageWidget" "$APP/Contents/MacOS/"
cp "$BIN/claude-bridge" "$APP/Contents/MacOS/"
cp Resources/*.svg Resources/AppIcon.icns "$APP/Contents/Resources/"
# Use your private config if present, otherwise the committed example.
if [[ -f Config/LicenseConfig.json ]]; then CFG=Config/LicenseConfig.json; else CFG=Config/LicenseConfig.example.json; fi
cp "$CFG" "$APP/Contents/Resources/LicenseConfig.json"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>AI Usage Widget</string>
  <key>CFBundleDisplayName</key><string>AI Usage Widget</string>
  <key>CFBundleIdentifier</key><string>local.aiusagewidget</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>AIUsageWidget</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
echo "Built: $PWD/$APP"
