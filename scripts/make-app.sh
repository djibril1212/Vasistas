#!/bin/sh
# Builds Vasistas.app, with its icon, in .build/. `--install` also copies it to ~/Applications.
# `--dmg` makes .build/Vasistas.dmg instead, for Apple and Intel chips, to give to someone else.
set -eu
cd "$(dirname "$0")/.."

set -- "${1:-}"
chips=
[ "$1" != --dmg ] || chips="--arch arm64 --arch x86_64"
# shellcheck disable=SC2086 # Several words on purpose.
swift build -c release $chips --product vasistas
swift build -c release --product vasistas-art
bin="$(swift build -c release $chips --show-bin-path)"
art="$(swift build -c release --show-bin-path)"
app=".build/Vasistas.app"
# Beside the other one, which may be open.
[ "$1" != --dmg ] || app=".build/dmg/Vasistas.app"

rm -rf "$app" .build/Vasistas.iconset
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
"$art/vasistas-art" icon .build/Vasistas.iconset
iconutil -c icns .build/Vasistas.iconset -o "$app/Contents/Resources/Vasistas.icns"
cp "$bin/vasistas" "$app/Contents/MacOS/vasistas"
# The debug notes name the folders of the Mac that built it.
strip -S "$app/Contents/MacOS/vasistas"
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
  <key>CFBundleShortVersionString</key><string>0.4.0</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>Vasistas finds and drives the Android phone you pair over Wi-Fi.</string>
  <key>NSBonjourServices</key><array><string>_vasistas._tcp</string></array>
</dict></plist>
PLIST
codesign --force --sign - "$app"

if [ "$1" = "--dmg" ]; then
  if grep -rqaF "$HOME" "$app"; then
    echo "The app names your home folder, so it isn't fit to give away." >&2
    exit 1
  fi
  disk="$(mktemp -d)"
  trap 'rm -rf "$disk"' EXIT
  cp -R "$app" "$disk/Vasistas.app"
  ln -s /Applications "$disk/Applications"
  rm -f .build/Vasistas.dmg
  hdiutil create -quiet -volname Vasistas -srcfolder "$disk" -format UDZO .build/Vasistas.dmg
  # Not signed on purpose: with a signature Apple doesn't know, macOS refuses to open the
  # downloaded image. Without one it opens, and only the app has to be allowed.
  echo "Built .build/Vasistas.dmg"
elif [ "$1" = "--install" ]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Vasistas.app"
  cp -R "$app" "$HOME/Applications/Vasistas.app"
  echo "Installed in ~/Applications."
else
  echo "Built $app"
fi
