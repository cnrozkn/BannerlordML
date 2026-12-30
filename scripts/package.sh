#!/bin/zsh
# Makes dist/BannerlordML.dmg for other people's Macs: signed with a Developer ID and notarized.
# Xcode does both with the account under Settings > Accounts, so there is no certificate or password to look after.
# It must be the Account Holder of a paid team. For a team of your own: TEAM=ABCDE12345 scripts/package.sh
set -eu
cd "${0:A:h}/.."
[ -z "${NEXUS_SERVER:-}" ] || { echo "Not with NEXUS_SERVER: that one is for this Mac" >&2; exit 1; }
TEAM="${TEAM:-77N364HGJ9}"
app=dist/BannerlordML.app; name=BannerlordML; [ "${NEXUS_TEST:-0}" = 1 ] && name=BannerlordML-nexus-test; dmg=dist/$name.dmg      # the second is for Nexus, never for a release: docs/nexus.md
stage=$(mktemp -d); trap 'rm -rf "$stage"' EXIT
archive="$stage/BannerlordML.xcarchive"; log="$stage/xcode.log"
plist() { print -r -- '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>'"$1"'</dict></plist>'; }
of_app() { plutil -extract "$1" raw -o - "$app/Contents/Info.plist"; }

scripts/build-app.sh
# What Xcode calls an archive: the app and a few words about it.
mkdir -p "$archive/Products/Applications"; ditto "$app" "$archive/Products/Applications/BannerlordML.app"
codesign --force --options runtime -s - "$archive/Products/Applications/BannerlordML.app" 2>/dev/null      # Apple wants the hardened runtime
plist "<key>ArchiveVersion</key><integer>2</integer><key>CreationDate</key><date>$(date -u +%Y-%m-%dT%H:%M:%SZ)</date>
<key>Name</key><string>BannerlordML</string><key>SchemeName</key><string>BannerlordML</string><key>ApplicationProperties</key><dict>
<key>ApplicationPath</key><string>Applications/BannerlordML.app</string><key>Architectures</key><array><string>arm64</string></array>
<key>CFBundleIdentifier</key><string>$(of_app CFBundleIdentifier)</string><key>CFBundleVersion</key><string>$(of_app CFBundleVersion)</string>
<key>CFBundleShortVersionString</key><string>$(of_app CFBundleShortVersionString)</string>
<key>SigningIdentity</key><string>-</string><key>Team</key><string>$TEAM</string></dict>" > "$archive/Info.plist"
plist "<key>method</key><string>developer-id</string><key>destination</key><string>upload</string>
<key>signingStyle</key><string>automatic</string><key>teamID</key><string>$TEAM</string>" > "$stage/options.plist"

xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$stage/options.plist" -exportPath "$stage/sent" -allowProvisioningUpdates > "$log" 2>&1 || { grep -i error "$log" >&2; exit 1; }
echo "Sent to Apple. The answer usually takes a few minutes."
until xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$stage/approved" > "$log" 2>&1; do
  grep -q "is processing" "$log" || { grep -i error "$log" >&2; exit 1; }      # Apple refused it
  sleep 15
done
# The app carries Apple's ticket, so that it also opens on a Mac without a connection.
rm -rf "$app"; ditto "$stage/approved/BannerlordML.app" "$app"
xcrun stapler validate -q "$app"; spctl --assess --type execute -v "$app"

# The disk image has no signature of its own: macOS checks the app in it.
mkdir "$stage/disk"; ditto "$app" "$stage/disk/BannerlordML.app"; ln -s /Applications "$stage/disk/Applications"
hdiutil create -volname BannerlordML -srcfolder "$stage/disk" -format UDZO -ov "$dmg" >/dev/null 2>&1
(cd dist && shasum -a 256 $name.dmg | tee $name.dmg.sha256)
