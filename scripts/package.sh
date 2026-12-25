#!/bin/zsh
# Makes dist/BannerlordML.dmg for other people's Macs: signed with a Developer ID, notarized and stapled.
# On your own Mac, with the login that `xcrun notarytool store-credentials NAME` keeps in the keychain:
#   NOTARY_PROFILE=NAME scripts/package.sh
# On a build server, with an App Store Connect key:
#   NOTARY_KEY_FILE=… NOTARY_KEY_ID=… NOTARY_ISSUER=… scripts/package.sh
set -eu
cd "${0:A:h}/.."
IDENTITY="${IDENTITY:-Developer ID Application}"
if [ -n "${NOTARY_PROFILE:-}" ]; then login=(--keychain-profile "$NOTARY_PROFILE")
else login=(--key "${NOTARY_KEY_FILE:?or NOTARY_PROFILE}" --key-id "${NOTARY_KEY_ID:?}" --issuer "${NOTARY_ISSUER:?}"); fi
security find-identity -v -p codesigning | grep -qF "$IDENTITY" || { echo "No certificate \"$IDENTITY\" in the keychain" >&2; exit 1; }
[ "${NEXUS_TEST:-0}" = 0 ] || { echo "Not with NEXUS_TEST: see docs/nexus.md" >&2; exit 1; }

app=dist/BannerlordML.app; dmg=dist/BannerlordML.dmg; stage=$(mktemp -d); trap 'rm -rf "$stage"' EXIT
notarize() {  # Apple's answer decides, not the exit code: it is 0 for a refused file too
  local answer id; answer=$(xcrun notarytool submit "$1" "${login[@]}" --wait --output-format json) || { echo "$answer" >&2; return 1; }
  id=$(print -r -- "$answer" | plutil -extract id raw -o - -)
  [ "$(print -r -- "$answer" | plutil -extract status raw -o - -)" = Accepted ] || { xcrun notarytool log "$id" "${login[@]}" >&2; return 1; }
}
scripts/build-app.sh
codesign --force --options runtime --timestamp -s "$IDENTITY" "$app"
# The app carries its own ticket, so that it also opens on a Mac without a connection.
ditto -c -k --keepParent "$app" "$stage/app.zip"; notarize "$stage/app.zip"; xcrun stapler staple "$app"
mkdir "$stage/disk"; ditto "$app" "$stage/disk/BannerlordML.app"; ln -s /Applications "$stage/disk/Applications"; rm -f "$dmg"
hdiutil create -volname BannerlordML -srcfolder "$stage/disk" -format UDZO -ov "$dmg" >/dev/null
codesign --force --timestamp -s "$IDENTITY" "$dmg"; notarize "$dmg"; xcrun stapler staple "$dmg"
spctl --assess --type execute -v "$app"; spctl --assess --type open --context context:primary-signature -v "$dmg"
(cd dist && shasum -a 256 BannerlordML.dmg > BannerlordML.dmg.sha256)
