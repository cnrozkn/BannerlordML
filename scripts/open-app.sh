#!/bin/zsh
# Opens an app this repository built, with an empty folder for its data, and fails if it shows no window or quits by itself.
#   scripts/open-app.sh dist/BannerlordML.app
set -eu
app="${1:A}"; cd "${0:A:h}/.."
export APP_HOME; APP_HOME=$(mktemp -d); trap 'kill $pid 2>/dev/null; rm -rf "$APP_HOME"' EXIT
"$app/Contents/MacOS/BannerlordML" -lookForReleases NO & pid=$!
sleep 15
kill -0 $pid 2>/dev/null || { echo "The app quit by itself"; exit 1; }
swift scripts/windows.swift $pid
