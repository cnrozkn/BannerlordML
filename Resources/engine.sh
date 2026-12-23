#!/bin/zsh
# Starts Bannerlord inside the Highball environment with the fixes it needs on Apple Silicon.
#   launch EXE [ARG..]  start the game (blocks until it quits)
#   steam [ITEM]        show Steam's window, optionally on a Workshop page (game closed)
#   stop-steam          stop the environment (game closed)
# Lines that start with "@" are progress for the app. Exit codes are listed in Engine.swift.
#
# Why our own DXMT: the one in Highball's engine r30 (331c552) draws Bannerlord all black on M4 / macOS 27.2.1.
# Why MONO_PATH: under Wine Mono, BLSE cannot find 0Harmony.dll by itself (BLSE #90, #113, #157).
# Why CompiledPrefabs is off: Mono ignores IgnoresAccessChecksTo (UIExtenderEx #361).
set -eu
DATA="${DATA:-$HOME/Library/Application Support/bannerlord-mac}"
HB_APP="${HB_APP:-/Applications/Highball.app/Contents/MacOS/Highball}"
HB="$DATA/bin/highball"   # Highball is its own command line tool, but only when called by this name; by any other it opens its window
BOTTLE_NAME="${BOTTLE_NAME:-Bannerlord}"
BOTTLE="$HOME/Library/Application Support/Highball/bottles/$BOTTLE_NAME"
STEAM="$BOTTLE/drive_c/Program Files (x86)/Steam"
CFG="${CFG:-$HOME/Documents/Mount and Blade II Bannerlord/Configs/engine_config.txt}"
DXMT="${DXMT:-$DATA/dxmt}"
BIN="$STEAM/steamapps/common/Mount & Blade II Bannerlord/bin/Win64_Shipping_Client"
BIN_WIN='C:\Program Files (x86)\Steam\steamapps\common\Mount & Blade II Bannerlord\bin\Win64_Shipping_Client'

game_running()  { pgrep -f 'Win64_Shipping_Client.(Bannerlord(\.BLSE\.[A-Za-z]+)?|TaleWorlds\.MountAndBlade\.Launcher)\.exe' >/dev/null 2>&1; }
steam_running() { pgrep -f "Highball/bottles/$BOTTLE_NAME/.*/Steam/steam\.exe|^C:.Program Files .x86..Steam.steam\.exe" >/dev/null 2>&1; }
steam_sync()    { "$HB" bottle ps "$BOTTLE_NAME" 2>/dev/null | grep -E '[[:space:]]steam\.exe' | grep -oE 'sync=[a-z]+' | head -1; }

set_config() {  # keeps the CRLF line endings the game writes
  [ -f "$CFG" ] || return 0
  if grep -q "^$1 = " "$CFG"; then K=$1 V=$2 perl -i -pe 's/^(\Q$ENV{K}\E = )[^\r\n]*/$1$ENV{V}/' "$CFG"
  else printf '%s = %s\r\n' "$1" "$2" >> "$CFG"; fi
}

prepare_steam() {  # the game needs Steam running with the same sync mode; Steam's own window needs sync off
  if steam_running && [ "$(steam_sync)" = "sync=none" ]; then
    echo "@steam-switch"
    "$HB" run "$BOTTLE_NAME" Steam -- -shutdown >/dev/null 2>&1 || true
    for i in {1..30}; do steam_running || break; sleep 1; done
    "$HB" bottle kill "$BOTTLE_NAME" >/dev/null 2>&1 || true
  fi
  steam_running && return 0
  local log="$STEAM/logs/connection_log.txt" n=0
  [ -f "$log" ] && n=$(( $(wc -l < "$log") ))
  echo "@steam-start"
  ( cd "$STEAM" && nohup wine 'C:\Program Files (x86)\Steam\steam.exe' -silent >/dev/null 2>&1 & )
  for i in {1..60}; do
    tail -n +$((n+1)) "$log" 2>/dev/null | grep -q "\[Logged On.*processing complete" && return 0
    sleep 1
  done
  return 14
}

mono_safe_prefabs() {  # Steam may restore this file when the mod updates, so it is checked at every launch
  local x="${UIEXTENDER_XML:-}"
  [ -n "$x" ] && [ -f "$x" ] || return 0
  grep -q '<Bool Id="CompiledPrefabs"' "$x" || return 0
  grep -q '<Bool Id="CompiledPrefabs"[^>]* Value="false"' "$x" && return 0
  perl -i -pe 'if (/<Bool Id="CompiledPrefabs"/) { s/ Value="[^"]*"//; s/<Bool Id="CompiledPrefabs"/<Bool Id="CompiledPrefabs" Value="false"/ }' "$x"
}

need_highball() {
  [ -x "$HB_APP" ] || exit 15
  [ "$(readlink "$HB" 2>/dev/null)" = "$HB_APP" ] || { mkdir -p "$DATA/bin"; ln -sfn "$HB_APP" "$HB"; }
}

game_mode() { xcrun gamepolicyctl game-mode set "$1" >/dev/null 2>&1 || true; }  # needs Xcode; skipped without it

case "${1:-}" in
  launch)
    exe="$2"; shift 2
    need_highball
    game_running && exit 10
    pgrep -f 'SkyrimSE\.exe' >/dev/null 2>&1 && exit 11
    [ -f "$DXMT/x86_64-windows/d3d11.dll" ] && [ -f "$DXMT/x86_64-unix/winemetal.so" ] || exit 12
    [ -f "$BIN/$exe" ] || exit 13
    echo "@prepare"
    eval "$("$HB" env "$BOTTLE_NAME")"
    export WINEDLLPATH_PREPEND="$DXMT:${WINEDLLPATH_PREPEND#*:}"
    [ -n "${HARMONY_BIN:-}" ] && export MONO_PATH="$HARMONY_BIN"
    prepare_steam || exit 14
    mono_safe_prefabs
    set_config safely_exited 1                 # or a half-finished quit asks about safe mode
    set_config enable_dynamic_resolution_scale 0   # DXMT never finishes its GPU timers: Load Game hangs
    set_config keep_shader_cache_on_module_change 1  # or every mod change stops at a message box
    game_mode on; trap 'game_mode auto' EXIT; trap 'exit 130' INT TERM
    echo "@game-start"
    cd "$BIN"; wine "$BIN_WIN\\$exe" "$@" ;;
  steam)
    game_running && exit 10
    need_highball
    # Steam started for the game cannot draw its window and ignores -shutdown: stop the environment first
    if steam_running && [ "$(steam_sync)" = "sync=msync" ]; then
      "$HB" bottle kill "$BOTTLE_NAME" >/dev/null; for i in {1..20}; do steam_running || break; sleep 1; done
    fi
    fresh=1; steam_running && fresh=0
    ( nohup "$HB" run "$BOTTLE_NAME" Steam >/dev/null 2>&1 & )
    if [ -n "${2:-}" ]; then
      [ $fresh = 1 ] && sleep 15
      "$HB" run "$BOTTLE_NAME" Steam -- "steam://url/CommunityFilePage/$2" >/dev/null 2>&1
    fi ;;
  stop-steam)
    game_running && exit 10
    need_highball
    "$HB" bottle kill "$BOTTLE_NAME" >/dev/null ;;
  *) sed -n '2,6p' "$0"; exit 2 ;;
esac
