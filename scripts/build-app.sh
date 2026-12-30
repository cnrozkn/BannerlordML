#!/bin/zsh
# Builds dist/BannerlordML.app, signed for this Mac only. ARCH=x86_64 makes one that opens on GitHub's Intel Macs. It cannot run the game.
set -eu
cd "${0:A:h}/.."
VERSION="${VERSION:-0.11.0}"
ARCH="${ARCH:-arm64}"
swift build -c release --arch $ARCH
app=dist/BannerlordML.app; rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --arch $ARCH --show-bin-path)/BannerlordApp" "$app/Contents/MacOS/BannerlordML"
cp -R Resources/*.sh Resources/Workshop.cs Resources/Runtime.cs Resources/*.lproj Resources/AppIcon.icns "$app/Contents/Resources/"
scripts/make-runtime.sh "$app/Contents/Resources/BannerlordML.exe"
languages=(Resources/*.lproj(:t:r))
# Test builds also take "Mod manager download" links from Nexus. Release builds must not until Nexus has registered the app: docs/nexus.md
# NEXUS_SERVER=http://127.0.0.1:8000 makes one that talks to Tests/StandIns/nexus.py instead of Nexus.
nexus=""; [ "${NEXUS_TEST:-0}" = 1 ] && nexus='<key>NexusTest</key><true/>'"${NEXUS_SERVER:+<key>NexusServer</key><string>$NEXUS_SERVER</string>}"'<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>Nexus Mods download</string><key>CFBundleTypeRole</key><string>Viewer</string><key>CFBundleURLSchemes</key><array><string>nxm</string></array></dict></array>'
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>BannerlordML</string><key>CFBundleIdentifier</key><string>io.github.cnrozkn.bannerlordml</string>
<key>CFBundleName</key><string>BannerlordML</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string><key>CFBundleVersion</key><string>$VERSION</string>
<key>CFBundleDevelopmentRegion</key><string>en</string><key>CFBundleLocalizations</key><array>$(printf "<string>%s</string>" $languages)</array>
<key>UTExportedTypeDeclarations</key><array><dict><key>UTTypeIdentifier</key><string>io.github.cnrozkn.bannerlordml.modlist</string><key>UTTypeDescription</key><string>BannerlordML mod list</string><key>UTTypeConformsTo</key><array><string>public.json</string></array><key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>bannerlordml</string></array></dict></dict></array>
<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeName</key><string>BannerlordML mod list</string><key>CFBundleTypeRole</key><string>Editor</string><key>LSHandlerRank</key><string>Owner</string><key>LSItemContentTypes</key><array><string>io.github.cnrozkn.bannerlordml.modlist</string></array></dict></array>
<key>NSDownloadsFolderUsageDescription</key><string>To install a mod as soon as you have downloaded it.</string>
<key>NSLocalNetworkUsageDescription</key><string>Steam looks for your other devices with Steam. The game does not need this, you can decline.</string>$nexus
<key>LSMinimumSystemVersion</key><string>15.0</string><key>LSArchitecturePriority</key><array><string>arm64</string></array>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
</dict></plist>
P
codesign --force -s - "$app" 2>/dev/null; echo "$app"
