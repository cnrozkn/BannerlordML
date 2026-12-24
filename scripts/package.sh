#!/bin/zsh
# Makes dist/BannerlordML.dmg for other people's Macs: signed with a Developer ID, notarized and stapled.
#   IDENTITY="Developer ID Application" NOTARY_KEY_FILE=… NOTARY_KEY_ID=… NOTARY_ISSUER=… scripts/package.sh
set -eu
cd "${0:A:h}/.."
: "${IDENTITY:?a Developer ID Application identity}" "${NOTARY_KEY_FILE:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER:?}"
scripts/build-app.sh
app=dist/BannerlordML.app; dmg=dist/BannerlordML.dmg; stage=$(mktemp -d)
codesign --force --options runtime --timestamp -s "$IDENTITY" "$app"
cp -R "$app" "$stage/"; ln -s /Applications "$stage/Applications"; rm -f "$dmg"
hdiutil create -volname BannerlordML -srcfolder "$stage" -format UDZO -ov "$dmg" >/dev/null; rm -rf "$stage"
codesign --force --timestamp -s "$IDENTITY" "$dmg"
xcrun notarytool submit "$dmg" --key "$NOTARY_KEY_FILE" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait
xcrun stapler staple "$dmg"
spctl --assess --type open --context context:primary-signature -v "$dmg"
(cd dist && shasum -a 256 BannerlordML.dmg > BannerlordML.dmg.sha256)
