#!/bin/sh
# Builds Vasistas.app, with its icon, in .build/. `--install` also copies it to ~/Applications.
set -eu
cd "$(dirname "$0")/.."

swift build -c release --product vasistas
swift build -c release --product vasistas-art
bin="$(swift build -c release --show-bin-path)"
app=".build/Vasistas.app"

rm -rf "$app" .build/Vasistas.iconset
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
"$bin/vasistas-art" icon .build/Vasistas.iconset
iconutil -c icns .build/Vasistas.iconset -o "$app/Contents/Resources/Vasistas.icns"
cp "$bin/vasistas" "$app/Contents/MacOS/vasistas"
# The app carries the runner, so it can set up an iPhone without the sources.
cp -R Runner "$app/Contents/Resources/Runner"
find "$app/Contents/Resources/Runner" -name xcuserdata -type d -prune -exec rm -rf {} +

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Vasistas</string>
  <key>CFBundleIdentifier</key><string>dev.vasistas.mac</string>
  <key>CFBundleExecutable</key><string>vasistas</string>
  <key>CFBundleIconFile</key><string>Vasistas</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.3.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"

if [ "${1:-}" = "--install" ]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Vasistas.app"
  cp -R "$app" "$HOME/Applications/Vasistas.app"
  echo "Installed in ~/Applications."
else
  echo "Built $app"
fi
