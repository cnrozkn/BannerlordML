#!/bin/zsh
# Builds the environment the game runs in. Every step can be repeated: finished ones are skipped.
#   setup.sh check | rosetta | runtime | prefix | steam | all     then, once the game is installed:  mods
# Output for the app: "@step NAME", "@progress PERCENT", "@skip NAME", "@done". Exit codes: SetupFailure in Setup.swift.
set -eu
HERE="${0:A:h}"; . "$HERE/env.sh"; . "$HERE/components.sh"
mkdir -p "$CACHE" "$RUN" "$LOGS"
# One setup at a time, and stopping it stops its downloads: a curl left behind would write into the next one's file.
# The number alone proves nothing: after a restart it can belong to any program.
other=$(cat "$RUN/setup.pid" 2>/dev/null || true)
if [ -n "$other" ] && [ "$other" != $$ ] && [[ "$(ps -ww -o command= -p "$other" 2>/dev/null)" == *setup.sh* ]]; then exit 24; fi
print -r -- $$ > "$RUN/setup.pid"
trap 'rm -f "$RUN/setup.pid"' EXIT
trap 'pkill -P $$ 2>/dev/null; rm -f "$RUN/setup.pid"; exit 25' TERM INT HUP
trap '' PIPE   # when the app is gone, writing to it fails instead of ending the script without its traps
NEED_GB=85   # the game is about 65 GB; Steam needs room to unpack it
EMPTY_GB=70   # of that must be empty right now: Steam reserves 64 GB before it begins, and Wine and Steam itself take 4

fetch() {  # fetch URL FILE [SHA256]; resumes, reports progress, refuses a wrong file
  local url="$1" file="$2" sum="${3:-}" total size pid
  if [ -f "$file" ] && [ -n "$sum" ] && echo "$sum  $file" | shasum -a 256 -c - >/dev/null 2>&1; then return 0; fi
  if [ -n "${CACHE_FROM:-}" ] && [ -f "$CACHE_FROM/${file:t}" ]; then cp -c "$CACHE_FROM/${file:t}" "$file.part"   # tests: use a local copy
  else
    curl -fsSIL --connect-timeout 20 --max-time 60 -o "$file.head" "$url" & wait $! || return 20   # in the background, so stopping does not wait for it
    total=$(tr -d '\r' < "$file.head" | awk 'tolower($1)=="content-length:"{l=$2} END{print l+0}'); rm -f "$file.head"
    # Gives up on a dead connection instead of showing the same percentage for ever
    curl -fsSL --connect-timeout 20 --speed-limit 1000 --speed-time 30 --retry 5 --retry-delay 2 -C - -o "$file.part" "$url" & pid=$!
    while kill -0 $pid 2>/dev/null; do
      size=$(stat -f %z "$file.part" 2>/dev/null || echo 0); [ "$total" -gt 0 ] && echo "@progress $(( size * 100 / total ))" 2>/dev/null || { kill $pid; exit 25; }; sleep 1
    done
    wait $pid || return 20
  fi
  if [ -n "$sum" ] && ! echo "$sum  $file.part" | shasum -a 256 -c - >/dev/null 2>&1; then rm -f "$file.part"; return 21; fi
  mv -f "$file.part" "$file"
}

no_backup() { tmutil addexclusion "$@" >/dev/null 2>&1 </dev/null &! }   # tmutil waits for Spotlight, sometimes for minutes: nothing here waits for tmutil

do_check() {
  echo "@step check"
  [ "$(uname -m)" = arm64 ] || [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ] || exit 30
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 15 ] || exit 31   # DXMT is built for macOS 15 and later
  if [ ! -d "$GAME/bin" ]; then
    local free="${FREE_GB:-$(( $(df -k "$APP_HOME" | tail -1 | awk '{print $4}') / 1048576 ))}"   # the app passes macOS's own figure, which counts purgeable space
    [ "$free" -ge "${MIN_FREE_GB:-$NEED_GB}" ] || { echo "@free $free"; exit 32; }
    # macOS counts files it would clear later as free. Steam does not, and refuses to begin.
    free=$(( $(df -k "$APP_HOME" | tail -1 | awk '{print $4}') * 1024 / 1000000000 )); free="${EMPTY_NOW_GB:-$free}"
    [ "$free" -ge "${MIN_FREE_GB:-$EMPTY_GB}" ] || { echo "@free $free"; exit 35; }
  fi
  arch -x86_64 /usr/bin/true 2>/dev/null || exit 33
  # 65 GB that can be downloaded again does not belong in Time Machine. Saves and profiles stay in.
  mkdir -p "$RUNTIME" "$STEAM/steamapps"; no_backup "$RUNTIME" "$CACHE" "$STEAM/steamapps"
}

do_rosetta() {  # only after the person agreed to Apple's licence in the app
  echo "@step rosetta"; arch -x86_64 /usr/bin/true 2>/dev/null || softwareupdate --install-rosetta --agree-to-license >/dev/null 2>&1 || exit 34
}

clear_the_way() { if game_running || ! stop_wine; then exit 23; fi; }   # Steam may close, a running game never

# An update replaces what a working game stands on. Until the Windows environment has taken to the new Wine, the old one waits here
# with a copy of the registry, and comes back if that fails. Nobody should lose their game to an update.
OLD="$APP_HOME/runtime.old"
keep_old() {
  [ -x "$RUNTIME/bin/wine" ] && prefix_ready || return 0      # half a setup is nothing to go back to
  rm -rf "$OLD"; cp -Rcp "$RUNTIME" "$OLD" && mkdir -p "$OLD/registry" && cp -cp "$WINEPREFIX/"*.reg "$OLD/registry/" && cp -p "$WINEPREFIX/.version" "$OLD/registry/" || rm -rf "$OLD"
}
go_back() {
  [ -d "$OLD/registry" ] || return 1
  stop_wine || return 1
  rm -rf "$RUNTIME"; mv "$OLD" "$RUNTIME"; cp -p "$RUNTIME/registry/"*.reg "$WINEPREFIX/"; rm -f "$WINEPREFIX/.update-timestamp"
  wine wineboot --init >>"$LOGS/prefix.log" 2>&1 || true; settle
  prefix_built && cp -p "$RUNTIME/registry/.version" "$WINEPREFIX/.version"; rm -rf "$RUNTIME/registry"; prefix_ready && wine_runs && settle
}

do_runtime() {
  local want="$RUNTIME_VERSION+dxmt-$DXMT_VERSION" stage="$APP_HOME/runtime.new" have dx a
  have=$(cat "$RUNTIME/.version" 2>/dev/null || true)
  [ "$have" = "$want" ] && { echo "@skip runtime"; return 0; }
  [ "${have%%+*}" = "$RUNTIME_VERSION" ] && have=same       # only the graphics layer is new: no need to download Wine again
  echo "@step runtime"
  [ "$have" = same ] || fetch "$RUNTIME_URL" "$CACHE/${RUNTIME_URL:t}" "$RUNTIME_SHA256" || exit $?
  [ "$have" = same ] || fetch "$MONO_URL" "$CACHE/${MONO_URL:t}" "$MONO_SHA256" || exit $?
  fetch "$DXMT_URL" "$CACHE/${DXMT_URL:t}" "$DXMT_SHA256" || exit $?
  echo "@step unpack"
  rm -rf "$stage" "$stage.dx"; mkdir -p "$stage" "$stage.dx"
  if [ "$have" = same ]; then cp -Rcp "$RUNTIME" "$stage/wine" || exit 22
  else tar -xJf "$CACHE/${RUNTIME_URL:t}" -C "$stage" && mkdir -p "$stage/wine/share/wine/mono" && tar -xJf "$CACHE/${MONO_URL:t}" -C "$stage/wine/share/wine/mono" || exit 22; fi
  tar -xzf "$CACHE/${DXMT_URL:t}" -C "$stage.dx" || exit 22
  dx=$(print -r -- "$stage.dx"/*/x86_64-windows(N[1])); dx="${dx:h}"
  [ -x "$stage/wine/bin/wine" ] && [ -f "$dx/x86_64-unix/winemetal.so" ] || exit 22
  for a in x86_64-windows i386-windows x86_64-unix; do cp -f "$dx/$a/"* "$stage/wine/lib/wine/$a/"; done
  xattr -dr com.apple.quarantine "$stage/wine" 2>/dev/null || true
  print -r -- "$want" > "$stage/wine/.version"
  clear_the_way
  keep_old
  rm -rf "$RUNTIME"; mv "$stage/wine" "$RUNTIME"; rm -rf "$stage" "$stage.dx"
  for a in "$CACHE"/(dxmt-*|tf2mt-runtime-*|BannerlordML-wine-*|wine-mono-*)(N); do [[ "${a:t}" == (${DXMT_URL:t}|${RUNTIME_URL:t}|${MONO_URL:t}) ]] || rm -f "$a"; done
  no_backup "$RUNTIME"
}

# Wine copies its own files into the environment. Two of them tell whether it was this Wine, with this graphics layer.
prefix_built() {
  local f; [ -f "$WINEPREFIX/system.reg" ] && [ -f "$WINEPREFIX/drive_c/windows/syswow64/kernel32.dll" ] || return 1
  for f in kernelbase d3d11; do cmp -s "$RUNTIME/lib/wine/x86_64-windows/$f.dll" "$WINEPREFIX/drive_c/windows/system32/$f.dll" || return 1; done
}
prefix_ready() { prefix_built && cmp -s "$RUNTIME/.version" "$WINEPREFIX/.version"; }   # .version comes last, so a half-finished update is done again
wine_runs() { local code=0; wine cmd /c "exit 7" >>"$LOGS/prefix.log" 2>&1 || code=$?; [ $code = 7 ]; }

settle() {  # lets Wine finish writing. A program that stays open must not hold setup for ever
  local w i; wineserver -w & w=$!
  for i in {1..120}; do kill -0 $w 2>/dev/null || return 0; sleep 0.5; done
  kill $w 2>/dev/null || true; stop_wine || true
}

do_prefix() {
  if ! prefix_ready; then
    echo "@step prefix"
    clear_the_way
    rm -f "$WINEPREFIX/.update-timestamp"      # makes Wine build or update the environment again
    # --init, not -u: -u also starts what is set to start with Windows. That is Steam, and setup would wait for it to quit.
    wine wineboot --init >"$LOGS/prefix.log" 2>&1 || true; settle
    if ! prefix_built || ! wine_runs; then go_back && exit 44; exit 40; fi
    wine winecfg /v win10 >>"$LOGS/prefix.log" 2>&1 || true; settle
    cp -f "$RUNTIME/.version" "$WINEPREFIX/.version"
    rm -rf "$OLD"
  else echo "@skip prefix"; fi
  # Wine points Documents and friends at the Mac's own folders. Real folders keep saves here, and need no permission.
  local u="$DOCS:h" d; u="${DOCS:h}"
  for d in Desktop Documents Downloads Music Pictures Videos; do [ -L "$u/$d" ] && { rm "$u/$d"; mkdir -p "$u/$d"; }; done
  # Saves and settings that outlived an earlier installation (see Removal.swift)
  if [ -d "$APP_HOME/kept" ] && [ ! -e "$DOCS/Mount and Blade II Bannerlord" ]; then mkdir -p "$DOCS"; mv "$APP_HOME/kept" "$DOCS/Mount and Blade II Bannerlord"; fi
}

do_steam() {
  [ -f "$STEAM/steam.exe" ] && { echo "@skip steam"; return 0; }
  echo "@step steam"
  fetch "$STEAM_URL" "$CACHE/SteamSetup.exe" || exit $?
  wine "$CACHE/SteamSetup.exe" /S >"$LOGS/steam-setup.log" 2>&1 || true
  for i in {1..60}; do [ -f "$STEAM/steam.exe" ] && break; sleep 1; done
  stop_wine || true
  [ -f "$STEAM/steam.exe" ] || exit 41
}

has_module() { grep -lqs "<Id[[:space:]]*value[[:space:]]*=[[:space:]]*\"$1\"" "$GAME/Modules/"*/SubModule.xml(N) "$STEAM/steamapps/workshop/content/$APPID/"*/SubModule.xml(N) /dev/null; }

record() { local f="$RUN/mod-support"; grep -v "^$1|" "$f" > "$f.new" 2>/dev/null || true; print -r -- "$1|$2" >> "$f.new"; mv -f "$f.new" "$f"; }

# 0 when a newer app brings a newer environment or newer mod support than what is installed
is_outdated() {
  [ "$(cat "$RUNTIME/.version" 2>/dev/null)" = "$RUNTIME_VERSION+dxmt-$DXMT_VERSION" ] || return 0
  [ ! -f "$WINEPREFIX/system.reg" ] || prefix_ready || return 0
  local url sum id; [ -s "$RUN/mod-support" ] || return 1
  IFS='|' read -r url sum <<< "$MOD_LOADER"; grep -q '^BLSE|' "$RUN/mod-support" && ! grep -qF "$url" "$RUN/mod-support" && return 0
  for line in "${MOD_LIBRARIES[@]}"; do IFS='|' read -r id url sum <<< "$line"; grep -q "^$id|" "$RUN/mod-support" && ! grep -qF "$url" "$RUN/mod-support" && return 0; done
  return 1
}

do_mods() {  # BLSE next to the game's own programs, libraries as ordinary modules. Never replaces a file.
  [ -f "$GAME/bin/Win64_Shipping_Client/Bannerlord.exe" ] || exit 42
  local url sum id file t="$APP_HOME/mods.new"
  echo "@step mods"
  local have="$RUN/mod-support"; touch "$have"   # what we installed ourselves, by address: only that is ever upgraded
  IFS='|' read -r url sum <<< "$MOD_LOADER"
  if [ ! -f "$GAME/bin/Win64_Shipping_Client/Bannerlord.BLSE.Standalone.exe" ] || { grep -q "BLSE" "$have" && ! grep -qF "$url" "$have"; }; then
    fetch "$url" "$CACHE/${url:t}" "$sum" || exit $?
    rm -rf "$t"; mkdir -p "$t"; bsdtar -xf "$CACHE/${url:t}" -C "$t" || exit 22
    cp -f "$t/bin/Win64_Shipping_Client/"* "$GAME/bin/Win64_Shipping_Client/"   # BLSE's own names, none of the game's
    [ -f "$GAME/bin/Win64_Shipping_Client/Bannerlord.BLSE.Standalone.exe" ] || exit 43; record BLSE "$url"
  fi
  for line in "${MOD_LIBRARIES[@]}"; do
    IFS='|' read -r id url sum <<< "$line"
    if has_module "$id"; then { grep -q "$id" "$have" && ! grep -qF "$url" "$have" && [ -d "$GAME/Modules/$id" ]; } || continue; fi
    fetch "$url" "$CACHE/${url:t}" "$sum" || exit $?
    rm -rf "$t"; mkdir -p "$t"; bsdtar -xf "$CACHE/${url:t}" -C "$t" || exit 22
    file=$(find "$t" -name SubModule.xml -maxdepth 4 | head -1); [ -n "$file" ] || exit 43
    [ -e "$GAME/Modules/$id" ] && mv "$GAME/Modules/$id" "$APP_HOME/replaced.$id.$$"
    mv "${file:h}" "$GAME/Modules/$id"; record "$id" "$url"; rm -rf "$APP_HOME/replaced.$id.$$"
  done
  rm -rf "$t"
}

case "${1:-all}" in
  check) do_check ;; rosetta) do_rosetta ;; runtime) do_runtime ;; prefix) do_prefix ;; steam) do_steam ;; mods) do_mods ;;
  outdated) if is_outdated; then echo "@outdated"; fi ;;
  all) do_check; do_runtime; do_prefix; do_steam ;;
  *) sed -n '2,5p' "$0"; exit 2 ;;
esac
echo "@done"
