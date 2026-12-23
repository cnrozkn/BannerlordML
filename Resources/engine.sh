#!/bin/zsh
# Runs Steam and Bannerlord inside the environment setup.sh built.
#   launch EXE [ARG..]  start the game (blocks until it quits)
#   steam [URL]         open Steam with its window, optionally on a steam:// address (game closed)
#   install             ask Steam to install Bannerlord (signed in)
#   status              machine-readable state
#   stop                stop everything in this environment (game closed)
# Lines that start with "@" are progress for the app. Exit codes are listed in Engine.swift.
#
# Why MONO_PATH: under Wine Mono, BLSE cannot find 0Harmony.dll by itself (BLSE #90, #113, #157).
# Why CompiledPrefabs is off: Mono ignores IgnoresAccessChecksTo (UIExtenderEx #361).
set -eu
. "${0:A:h}/env.sh"
CFG="$DOCS/Mount and Blade II Bannerlord/Configs/engine_config.txt"
BIN="$GAME/bin/Win64_Shipping_Client"
BIN_WIN='C:\Program Files (x86)\Steam\steamapps\common\Mount & Blade II Bannerlord\bin\Win64_Shipping_Client'
LOGIN_LOG="$STEAM/logs/connection_log.txt"
mkdir -p "$RUN" "$LOGS"

mode() { cat "$RUN/steam-mode" 2>/dev/null || true; }

start_steam() {  # start_steam window|game [ARG]. Wine fixes the sync mode when its server starts:
  # the game is fastest with msync, but Steam's own window hangs under it. So each mode gets a fresh start.
  local want="$1"; shift
  if steam_running && [ "$(mode)" != "$want" ]; then echo "@steam-switch"; stop_wine || return 14; fi
  [ "$want" = game ] && export WINEMSYNC=1 || export WINEMSYNC=0
  if steam_running; then [ $# -gt 0 ] && ( cd "$STEAM" && wine steam.exe "$@" >/dev/null 2>&1 ); return 0; fi
  echo "@steam-start"; print -r -- "$want" > "$RUN/steam-mode"
  local flags=(-no-cef-sandbox); [ "$want" = game ] && flags+=(-silent)
  # Not nohup: macOS strips DYLD_* from system programs, Wine then loses FreeType and Steam draws no text at all.
  ( trap '' HUP; cd "$STEAM"; exec wine steam.exe $flags "$@" >"$LOGS/steam.log" 2>&1 </dev/null ) &!
}

signed_in() { tail -n +$(( ${1:-0} + 1 )) "$LOGIN_LOG" 2>/dev/null | grep -E '\[(Logged On|Logged Off|Logging On)' | tail -1 | grep -q '\[Logged On'; }

set_config() {  # keeps the CRLF line endings the game writes
  [ -f "$CFG" ] || return 0
  if grep -q "^$1 = " "$CFG"; then K=$1 V=$2 perl -i -pe 's/^(\Q$ENV{K}\E = )[^\r\n]*/$1$ENV{V}/' "$CFG"
  else printf '%s = %s\r\n' "$1" "$2" >> "$CFG"; fi
}

mono_safe_prefabs() {  # Steam may restore this file when the mod updates, so it is checked at every launch
  local x="${UIEXTENDER_XML:-}"
  [ -n "$x" ] && [ -f "$x" ] || return 0
  grep -q '<Bool Id="CompiledPrefabs"' "$x" || return 0
  grep -q '<Bool Id="CompiledPrefabs"[^>]* Value="false"' "$x" && return 0
  perl -i -pe 'if (/<Bool Id="CompiledPrefabs"/) { s/ Value="[^"]*"//; s/<Bool Id="CompiledPrefabs"/<Bool Id="CompiledPrefabs" Value="false"/ }' "$x"
}

game_mode() { xcrun gamepolicyctl game-mode set "$1" >/dev/null 2>&1 || true; }  # needs Xcode; skipped without it

case "${1:-}" in
  launch)
    exe="$2"; shift 2
    [ -x "$RUNTIME/bin/wine" ] && [ -f "$STEAM/steam.exe" ] || exit 15
    game_running && exit 10
    pgrep -f 'SkyrimSE\.exe' >/dev/null 2>&1 && exit 11
    [ -f "$BIN/$exe" ] || exit 13
    echo "@prepare"
    if steam_running && [ "$(mode)" = game ]; then export WINEMSYNC=1
    else
      n=0; [ -f "$LOGIN_LOG" ] && n=$(( $(wc -l < "$LOGIN_LOG") ))
      start_steam game
      for i in {1..75}; do signed_in $n && break; sleep 1; done
      signed_in $n || exit 14
    fi
    mono_safe_prefabs
    [ -n "${HARMONY_BIN:-}" ] && export MONO_PATH="$HARMONY_BIN"
    set_config safely_exited 1                       # or a half-finished quit asks about safe mode
    set_config enable_dynamic_resolution_scale 0     # DXMT never finishes its GPU timers: Load Game hangs
    set_config keep_shader_cache_on_module_change 1  # or every mod change stops at a message box
    if [ -f "$CFG" ] && [ ! -f "$APP_HOME/.defaults-set" ]; then  # once, so later choices in the game stay
      set_config antialiasing_technique 2            # SMAA; the default, SMAA x2, makes a still picture shake
      set_config postfx_motion_blur 0
      set_config max_framerate 60
      touch "$APP_HOME/.defaults-set"
    fi
    game_mode on; trap 'game_mode auto' EXIT; trap 'exit 130' INT TERM
    echo "@game-start"
    cd "$BIN"; wine "$BIN_WIN\\$exe" "$@" ;;
  steam)   game_running && exit 10; start_steam window "${@:2}" ;;
  install) game_running && exit 10; start_steam window "steam://install/$APPID" ;;
  stop)    game_running && exit 10; stop_wine ;;
  status)
    steam_running && echo "steam=$(mode)" || echo "steam=off"
    signed_in && echo "account=yes" || echo "account=no"
    m="$STEAM/steamapps/appmanifest_$APPID.acf"
    [ -f "$m" ] && tr -d '\r' < "$m" | awk -F'"' '/"(StateFlags|BytesToDownload|BytesDownloaded|BytesToStage|BytesStaged)"/ && !s[$2]++ {print $2"="$4}' || true ;;
  *) sed -n '2,8p' "$0"; exit 2 ;;
esac
