#!/bin/zsh
# Builds dist/Bannerlord.app. The icon comes from your own copy of the game and is not part of this repository.
set -eu
cd "${0:A:h}/.."
swift build -c release --arch arm64
app=dist/Bannerlord.app; rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --arch arm64 --show-bin-path)/BannerlordApp" "$app/Contents/MacOS/Bannerlord"
cp Resources/engine.sh "$app/Contents/Resources/"
ico="$HOME/Library/Application Support/Highball/bottles/Bannerlord/drive_c/Program Files (x86)/Steam/steamapps/common/Mount & Blade II Bannerlord/Icons/bannerlord_icon.ico"
if [ -f "$ico" ]; then
  t=$(mktemp -d); mkdir "$t/i.iconset"; sips -s format png "$ico" --out "$t/a.png" >/dev/null 2>&1 || true
  if [ -f "$t/a.png" ]; then
    for n in 16 32 128 256 512; do sips -z $n $n "$t/a.png" --out "$t/i.iconset/icon_${n}x${n}.png" >/dev/null; sips -z $((n*2)) $((n*2)) "$t/a.png" --out "$t/i.iconset/icon_${n}x${n}@2x.png" >/dev/null; done
    iconutil -c icns "$t/i.iconset" -o "$app/Contents/Resources/AppIcon.icns"
  fi; rm -rf "$t"
fi
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Bannerlord</string><key>CFBundleIdentifier</key><string>local.bannerlord-mac</string>
<key>CFBundleName</key><string>Bannerlord</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string><key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>en</string><key>CFBundleLocalizations</key><array><string>en</string><string>tr</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string><key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSDocumentsFolderUsageDescription</key><string>Bannerlord keeps its saves and settings in Documents.</string>
</dict></plist>
P
codesign --force -s - "$app" 2>/dev/null; echo "$app"
