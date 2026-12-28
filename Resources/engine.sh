#!/bin/zsh
# Runs Steam and Bannerlord inside the environment setup.sh built.
#   launch EXE [ARG..]  start the game (blocks until it quits)
#   steam [URL]         open Steam with its window, optionally on a steam:// address (game closed)
#   begin [again]       open Steam with Bannerlord already on its list: it only shows its sign-in, then downloads out of sight.
#                       again: close Steam first, for a download that got stuck
#   install             have Steam ask whether to install Bannerlord (signed in)
#   update              have Steam update the game now, out of sight
#   hold on|off         leave the game at its version until somebody asks for the update
#   downloads | verify  show Steam's downloads, or have it check every game file
#   workshop list | needs ID | add ID.. | remove ID..    the account's Workshop mods, without showing Steam (game closed)
#   status              machine-readable state
#   close               end the game at once, without saving
#   stop                stop everything in this environment (game closed)
#   rest                the same, unless Steam is downloading or updating something
# Lines that start with "@" are progress for the app. Exit codes are listed in Engine.swift.
#
# OWN_RUNTIME=1 starts the game on the .NET that ships with it (Runtime.c), otherwise it runs on Wine Mono. For Wine Mono:
# Why MONO_PATH: under Wine Mono, BLSE cannot find 0Harmony.dll by itself (BLSE #90, #113, #157).
# Why CompiledPrefabs is off: Mono ignores IgnoresAccessChecksTo (UIExtenderEx #361).
set -eu
HERE="${0:A:h}"; . "$HERE/env.sh"
CFG="$DOCS/Mount and Blade II Bannerlord/Configs/engine_config.txt"
BIN="$GAME/bin/Win64_Shipping_Client"
BIN_WIN='C:\Program Files (x86)\Steam\steamapps\common\Mount & Blade II Bannerlord\bin\Win64_Shipping_Client'
LOGIN_LOG="$STEAM/logs/connection_log.txt"; WEB_LOG="$STEAM/logs/webhelper.txt"
mkdir -p "$RUN" "$LOGS"

mode() { cat "$RUN/steam-mode" 2>/dev/null || true; }

# Asks what Steam itself asks to find out. A hotel's sign-in page does not count.
online() {
  case "${STEAM_NET:-}" in up) return 0 ;; down) return 1 ;; esac      # for tests
  [ "$(curl -s -m 5 -o /dev/null -w '%{http_code}' http://steamconnecttest.com/204)" = 204 ] || curl -s -m 5 -o /dev/null https://store.steampowered.com
}
# Without the internet Steam knows the account from last time and lets its games run, if it is told so before it starts. It reads
# this when it starts, so every start sets it.
steam_offline() { local f="$STEAM/config/loginusers.vdf"; [ -f "$f" ] && N=$1 perl -i -pe 's/("(?:WantsOfflineMode|SkipOfflineModeWarning)"\s+")\d/${1}$ENV{N}/' "$f" || true; if [ $1 = 1 ]; then : > "$RUN/offline"; else rm -f "$RUN/offline"; fi; }

start_steam() {  # start_steam window|game [ARG]. Wine fixes the sync mode when its server starts:
  # the game is fastest with msync, but Steam's own window hangs under it. So each mode gets a fresh start.
  local want="$1"; shift
  if steam_running && [ "$(mode)" != "$want" ]; then echo "@steam-switch"; stop_wine || return 14; fi
  [ "$want" = game ] && export WINEMSYNC=1 || export WINEMSYNC=0
  if steam_running; then ( cd "$STEAM" && wine steam.exe "${@:-steam://open/main}" >/dev/null 2>&1 ); return 0; fi   # an open Steam brings its window to the front
  steam_offline "${OFFLINE:-0}"
  echo "@steam-start"; print -r -- "$want" > "$RUN/steam-mode"; bring_back; log_lines > "$RUN/steam-line"; WEB_LINE=$(( $(cat "$WEB_LOG" 2>/dev/null | wc -l) ))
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

# The game keeps to its frame limit by turning in circles until it is time for the next frame. That takes more power than drawing as
# many frames as it can: 7.9 W for 60 frames a second on an M4, instead of 4.2. So macOS holds the frame rate (FRAME_PACE, through
# DXMT), and the game gets a limit it never reaches. Its own number is kept here and comes back afterwards, unless somebody changed it
# in the game.
LIFTED=240
get_config() { [ -f "$CFG" ] && tr -d '\r' < "$CFG" | sed -n "s/^$1 = //p" | head -1; }
lift_limit() {
  local n; n=$(get_config max_framerate) || true; [[ "${FRAME_PACE:-}" == <1-> && "$n" == <1-> ]] || return 0
  print -r -- "$n" > "$RUN/frame-limit"; set_config max_framerate $LIFTED; export DXMT_CONFIG="d3d11.preferredMaxFrameRate=$FRAME_PACE;"
}
return_limit() {
  local n; n=$(cat "$RUN/frame-limit" 2>/dev/null) || return 0
  if [[ "$n" == <1-> && "$(get_config max_framerate || true)" = $LIFTED ]]; then set_config max_framerate "$n"; fi
  rm -f "$RUN/frame-limit"
}

mono_safe_prefabs() {  # Steam may restore this file when the mod updates, so it is checked at every launch
  local x="${UIEXTENDER_XML:-}"
  [ -n "$x" ] && [ -f "$x" ] || return 0
  grep -q '<Bool Id="CompiledPrefabs"' "$x" || return 0
  grep -q '<Bool Id="CompiledPrefabs"[^>]* Value="false"' "$x" && return 0
  perl -i -pe 'if (/<Bool Id="CompiledPrefabs"/) { s/ Value="[^"]*"//; s/<Bool Id="CompiledPrefabs"/<Bool Id="CompiledPrefabs" Value="false"/ }' "$x"
}

MANIFEST="$STEAM/steamapps/appmanifest_$APPID.acf"
# Steam keeps a record of every game. One that says "update required" (2 + 1024, what Steam itself writes after a click on
# Install) and nothing more is taken up as soon as the owner signs in. Steam then adds the rest, "buildid" among it.
request_game() {
  [ -f "$MANIFEST" ] && return 0
  mkdir -p "$MANIFEST:h"
  printf '"AppState"\n{\n\t"appid"\t\t"%s"\n\t"Universe"\t\t"1"\n\t"name"\t\t"%s"\n\t"StateFlags"\t\t"1026"\n\t"installdir"\t\t"%s"\n}\n' \
    "$APPID" "Mount & Blade II: Bannerlord" "${GAME:t}" > "$MANIFEST.new" && mv -f "$MANIFEST.new" "$MANIFEST"
}
from_manifest() { tr -d '\r' < "$MANIFEST" 2>/dev/null | awk -F'"' -v k="$1" '$2==k{print $4; exit}'; }
# Steam's own setting for each game: 0 keeps it up to date, 1 updates it only when Steam itself starts it, which this app never
# does, 2 puts it before everything else. Steam writes the file when it quits, so it is only changed while Steam is closed.
updates() { [ -f "$MANIFEST" ] && N=$1 perl -i -pe 's/^(\s*"AutoUpdateBehavior"\s+")\d+/$1$ENV{N}/' "$MANIFEST"; }
# A download Steam has no room for is paused, and Steam never takes it up again by itself, not even after a restart with room
# enough (seen on 28 December 2026). 512 is its mark for "paused", 12 the reason. Like "updates", only while Steam is closed.
unpause() { [ ! -f "$MANIFEST" ] || perl -i -pe 's/^(\s*"StateFlags"\s+")(\d+)/$1.($2 & ~512)/e; s/^(\s*"UpdateResult"\s+")12"/${1}0"/' "$MANIFEST"; }

# Closing takes a while. Whoever wants Steam meanwhile waits for it: a new Steam started now would be closed along with the old one.
closing() {
  local p; p=$(cat "$RUN/closing" 2>/dev/null) || return 1
  [ -n "$p" ] && [ "$p" != $$ ] && [[ "$(ps -ww -o command= -p "$p" 2>/dev/null)" == *engine.sh* ]]
}
wait_for_closing() { local i; for i in {1..60}; do closing || return 0; sleep 0.5; done; }
quit_steam() {  # asked nicely, Steam notes how far a download got. In game mode it does not listen.
  local i code=0
  wait_for_closing; print -r -- $$ > "$RUN/closing"
  if [ "$(mode)" = window ] && steam_running; then
    ( cd "$STEAM"; exec wine steam.exe -shutdown >/dev/null 2>&1 </dev/null ) &!      # not waited for: a Steam that hangs does not answer
    for i in {1..20}; do steam_running || break; sleep 0.5; done
  fi
  if game_running; then code=10; else stop_wine || code=14; fi
  rm -f "$RUN/closing"; return $code
}
request_ignored() { [ -f "$MANIFEST" ] && ! grep -q '"buildid"' "$MANIFEST"; }

# Now and then the browser Steam signs in with freezes in its first second (once in about sixty starts), and Steam waits for it for ever.
browser_frozen() { local new; new=$(tail -n +$(( ${WEB_LINE:-0} + 1 )) "$WEB_LOG" 2>/dev/null) || return 1; [[ "$new" == *'webhelper launched'* && "$new" != *LoadEnd* ]]; }

wait_signed_in() {  # wait_signed_in LINE SECONDS [MODE ARG..]. Slow Macs and slow networks need longer, and Steam may be updating itself first:
  # gives up only when nothing moves. With MODE a frozen Steam is started a second time.
  local boot="$STEAM/logs/bootstrap_log.txt" n=$1 patience=$2 quiet=0 frozen=0 lost=0 still=0 last="" seen="" now; shift 2
  until signed_in $n; do
    now="$(stat -f %z "$boot" "$LOGIN_LOG" 2>/dev/null | tr '\n' ' ')"
    if [ "$now" = "$seen" ]; then quiet=$((quiet+1)); else quiet=0; fi; seen="$now"
    [ $quiet -lt $patience ] || return 1
    # Without a network, or where Steam is blocked, it goes on writing about that for ever. Only an update of its own is worth waiting for.
    now=$(stat -f %z "$boot" 2>/dev/null || true); if [ "$now" = "$last" ]; then still=$((still+1)); else still=0; fi; last="$now"
    [ $still -lt $(( patience * 2 )) ] || return 1
    if tail -n +$((n+1)) "$LOGIN_LOG" 2>/dev/null | grep 'Connectivity test: result=' | tail -1 | grep -q Failed; then lost=$((lost+1)); else lost=0; fi
    [ $lost -lt ${LOST_SECONDS:-45} ] || return 1
    if [ $# -gt 0 ] && browser_frozen; then frozen=$((frozen+1)); else frozen=0; fi
    if [ $frozen -ge ${FREEZE_SECONDS:-20} ]; then quit_steam || return 1; n=$(log_lines); start_steam "$@"; shift $#; quiet=0; frozen=0; fi
    sleep 1
  done
}
# The network needs a moment after the lid was opened. Not longer than this, or a train ride begins with waiting.
has_network() { local end=$(( $(date +%s) + ${NET_SECONDS:-$1} )); until online; do [ $(date +%s) -lt $end ] || return 1; sleep 1; done; }
# Where this Steam's own lines begin in its log. Older ones tell of other days.
steam_line() { local n; n=$(cat "$RUN/steam-line" 2>/dev/null || echo 0); [ "$n" -le "$(log_lines)" ] && echo "$n" || echo 0; }
knows_account() { tail -n +$(( $(steam_line) + 1 )) "$LOGIN_LOG" 2>/dev/null | grep -q 'SetSteamID( \[U:1:[1-9]'; }
reached_steam() { tail -n +$(( $(steam_line) + 1 )) "$LOGIN_LOG" 2>/dev/null | grep -qE '\[(Connected|Logging On)'; }
in_game_mode() { steam_running && [ "$(mode)" = game ]; }

make_way() {  # ends a Steam that was started for something else, but not one that is loading
  if steam_running; then
    if downloading; then exit 17; fi
    echo "@steam-switch"; stop_wine || exit 14
  fi
}
go_online() {
  if in_game_mode && [ ! -f "$RUN/offline" ]; then export WINEMSYNC=1; wait_signed_in "$(steam_line)" 60; return; fi
  make_way; if [ "$(from_manifest AutoUpdateBehavior)" = 2 ]; then updates 0; fi      # the update somebody asked for is through
  start_steam game; wait_signed_in "$(steam_line)" 60 game || return 1
  sleep 2      # Steam learns of an update in the second after the sign-in
}
go_offline() {
  local try i
  if in_game_mode && [ -f "$RUN/offline" ] && knows_account; then export WINEMSYNC=1; return 0; fi
  for try in 1 2; do      # its browser may freeze, as with the network
    make_way; OFFLINE=1 start_steam game; echo "@offline"
    for i in {1..${OFFLINE_SECONDS:-40}}; do knows_account && return 0; sleep 1; done
  done
  return 1
}
connect() {  # Steam in the background, with the network or without
  if in_game_mode && [ ! -f "$RUN/offline" ] && signed_in "$(steam_line)"; then export WINEMSYNC=1; return 0; fi      # never touch one that works
  if has_network 8; then
    go_online && return 0
    if reached_steam; then return 1; fi      # Steam answered: somebody has to sign in, or it is Steam's own trouble
  fi
  go_offline && return 0
  has_network 0 && go_online      # it came back while we were busy
}
log_lines() { [ -f "$LOGIN_LOG" ] && echo $(( $(wc -l < "$LOGIN_LOG") )) || echo 0; }

# The C# sources of this app, compiled by the compiler that is part of Wine Mono: compile SOURCE PROGRAM [LIBRARY..]
# Done again when the source or a library changes.
compile() {
  local source="$HERE/$1" out="$2" mcs stamp r=(); shift 2
  mcs=$(print -r -- "$RUNTIME"/share/wine/mono/wine-mono-*/lib/mono/4.5/mcs.exe(N[1])); [ -f "$mcs" ] && [ -f "$source" ] || return 1
  stamp=$(cat "$source" "$@" | shasum -a 256 | cut -c1-64)
  [ -f "$out" ] && [ "$(cat "$RUN/${out:t:r}.stamp" 2>/dev/null)" = "$stamp" ] && return 0
  local new="$RUN/new/${out:t}"      # the same name: it becomes part of the program
  echo "@prepare"; rm -f "$out" "$new"; mkdir -p "$new:h"; for l in "$@"; do r+=("/r:$(z "$l")"); done
  wine "$(z "$mcs")" /nologo "/out:$(z "$new")" $r "$(z "$source")" >"$LOGS/${out:t:r}.log" 2>&1 && [ -f "$new" ] || return 1
  mv -f "$new" "$out" && print -r -- "$stamp" > "$RUN/${out:t:r}.stamp"
}
workshop_helper() { [ -f "$BIN/Steamworks.NET.dll" ] && compile Workshop.cs "$RUN/workshop.exe" "$BIN/Steamworks.NET.dll"; }
# The game's own .NET, see Runtime.c. The two programs have to be next to the game's.
own_runtime() {
  [ -f "$BIN/Microsoft.NETCore.App/coreclr.dll" ] && [ -f "$HERE/BannerlordML.exe" ] || return 1
  cmp -s "$HERE/BannerlordML.exe" "$BIN/BannerlordML.exe" || cp -f "$HERE/BannerlordML.exe" "$BIN/BannerlordML.exe" || return 1
  compile Runtime.cs "$BIN/BannerlordML.Start.exe"
}
z() { print -r -- "Z:${1//\//\\}"; }      # a Mac path as Wine names it

# Now and then (4 of about 140 starts, on either .NET) two threads of the game's engine trip over each other right after the first four lines of its log,
# and it waits for ever with nothing on the screen. The fifth line normally comes within a second. Nobody has seen the game yet, so it
# is started again.
run_game() {  # run_game PROGRAM [ARG..]
  local try code watch
  for try in 1 2 3; do
    rm -f "$RUN/stuck"; watch_start & watch=$!
    code=0; wine "$@" || code=$?
    kill $watch 2>/dev/null || true
    [ -f "$RUN/stuck" ] || break
    echo "@again"
  done
  return $code
}
watch_start() {
  local begun=$(date +%s) log lines i
  for i in {1..180}; do
    sleep 1; log=("$WINEPREFIX/drive_c/ProgramData/Mount and Blade II Bannerlord/logs/"rgl_log_<->.txt(Nom[1])); [ -n "$log" ] && [ "$(stat -f %m "$log")" -ge $begun ] || continue
    lines=$(grep -c '^\[' "$log" || true); [ $lines -le 4 ] || return 0
    [ $(( $(date +%s) - $(stat -f %m "$log") )) -ge ${STUCK_SECONDS:-20} ] || continue
    game_running || return 0; : > "$RUN/stuck"; end_game; return 0
  done
}
# One call for all of them: a second one would start while the first one's end stops the server, and hang.
end_game() { wine taskkill /f /im BannerlordML.exe /im Bannerlord.BLSE.Standalone.exe /im Bannerlord.exe >/dev/null 2>&1 || true; }

game_mode() {  # Never through xcrun: on a Mac without Xcode it asks to install the command line tools, over the game
  local d; d=$(xcode-select -p 2>/dev/null) || return 0
  if [ -x "$d/usr/bin/gamepolicyctl" ]; then "$d/usr/bin/gamepolicyctl" game-mode set "$1" >/dev/null 2>&1 || true; fi
}

downloading() { local d="$STEAM/steamapps/downloading" w="$STEAM/steamapps/workshop/downloads"; [ -n "$(find "$d" "$w" -type f -mmin -2 2>/dev/null | head -1)" ]; }

case "${1:-}" in launch|workshop|steam|begin|install|update|hold|downloads|verify) wait_for_closing ;; esac
case "${1:-}" in
  launch)
    exe="$2"; shift 2
    [ -x "$RUNTIME/bin/wine" ] && [ -f "$STEAM/steam.exe" ] || exit 15
    game_running && exit 10
    [ -f "$BIN/$exe" ] || exit 13
    echo "@prepare"
    connect || exit 14
    flags=$(from_manifest StateFlags); flags=${flags:-4}
    # Steam has an update: never start the game while its files change. When updates are held it only knows about one (2, 16).
    [ "$flags" = 4 ] || { { [ "$(from_manifest AutoUpdateBehavior)" = 1 ] || [ -f "$RUN/offline" ]; } && [ $(( flags & ~22 )) = 0 ]; } || exit 16
    # After playing offline Steam may have to ask which of two saves is the right one, and its browser is what asks.
    if [ -f "$RUN/offline" ]; then : > "$RUN/unsent"; fi
    if [ -f "$RUN/unsent" ] && [ ! -f "$RUN/offline" ]; then sent=1; else sent=""; drop_browser; fi
    [ "${SKIP_INTRO:-0}" != 1 ] || put_away "$GAME/Modules/Native/Videos/"TWLogo_and_Partners.ivf(N)     # 16 seconds of logos; without the file the game goes on
    [[ "$exe" == *BLSE* ]] || unset HARMONY_CORE        # only the mod loader needs Harmony, and it needs the right one
    own=""; if [ "${OWN_RUNTIME:-0}" = 1 ] && [[ "$exe" != *BLSE* || -n "${HARMONY_CORE:-}" ]] && own_runtime; then own=1; fi
    mono_safe_prefabs
    [ -n "${HARMONY_BIN:-}" ] && export MONO_PATH="$HARMONY_BIN"
    set_config safely_exited 1                       # or a half-finished quit asks about safe mode
    set_config enable_dynamic_resolution_scale 0     # DXMT never finishes its GPU timers: Load Game hangs
    set_config keep_shader_cache_on_module_change 1  # or every mod change stops at a message box
    return_limit; lift_limit
    # The game sees a Retina display as half its size, and macOS would blow the picture up. Apple's MetalFX does that better.
    unset DXMT_METALFX_SPATIAL_SWAPCHAIN; [ "${SHARPEN:-0}" != 1 ] || export DXMT_METALFX_SPATIAL_SWAPCHAIN=1
    game_mode on; trap 'return_limit; game_mode auto' EXIT; trap 'exit 130' INT TERM
    echo "@game-start"
    print -r -- $$ > "$RUN/session"
    cd "$BIN"; code=0
    if [ -n "$own" ]; then
      echo "@runtime own"; COMPlus_legacyCorruptedStateExceptionsPolicy=1 run_game "$BIN_WIN\\BannerlordML.exe" "$exe" "$@" || code=$?
      if [ $code = 90 ]; then own=""; rm -f "$RUN/BannerlordML.Start.stamp"; fi      # it did not even start
    fi
    if [ -z "$own" ]; then echo "@runtime mono"; code=0; run_game "$BIN_WIN\\$exe" "$@" || code=$?; fi
    return_limit; game_mode auto; trap - EXIT; echo "@exit $code"; echo "@game-end"; bring_back videos      # the browser stays away as long as this Steam runs
    [ -z "$sent" ] || rm -f "$RUN/unsent"
    # Played offline, and the network is there again: Steam goes online, so that the saves can go too.
    if [ -f "$RUN/offline" ] && has_network 0 && [ "$(cat "$RUN/session" 2>/dev/null)" = $$ ]; then ( go_online ) >/dev/null 2>&1 || true; fi
    # Steam gets time to upload the saves, then stops: it would sit in memory and on the battery for nothing.
    if [ "${KEEP_STEAM:-0}" != 1 ]; then
      # Mod updates may still be coming in. Another start, or somebody opening Steam's window, takes over from here.
      while sleep 40; do
        [ "$(cat "$RUN/session" 2>/dev/null)" = $$ ] && ! game_running && [ "$(mode)" = game ] || break
        downloading || pgrep -f 'engine\.sh workshop' >/dev/null || { quit_steam || true; break; }
      done
    fi
    exit $code ;;
  workshop)
    what="${2:-}"; shift $(( $# > 1 ? 2 : 1 ))
    [[ "$what" == (list|needs|add|remove) ]] || exit 2; for id in "$@"; do [[ "$id" == <-> ]] || exit 2; done
    [ -x "$RUNTIME/bin/wine" ] && [ -f "$STEAM/steam.exe" ] || exit 15
    game_running && exit 10
    has_network 3 || exit 14
    workshop_helper || exit 18
    [ ! -f "$RUN/offline" ] || ! steam_running || quit_steam || exit 14      # it was started without the internet
    n=0 again=(); if ! steam_running; then n=$(log_lines); again=(window -silent); start_steam $again; fi      # shows a window only when somebody has to sign in
    wait_signed_in $n 300 $again || exit 14        # somebody may be looking for the code Steam sent to their phone
    cd "$BIN"; code=0
    MONO_PATH="$(z "$BIN")" SteamAppId=$APPID SteamGameId=$APPID wine "$(z "$RUN/workshop.exe")" "$what" "$@" 2>>"$LOGS/workshop.log" | tr -d '\r' | grep '^@' || code=$?
    [ "$what" = needs ] && exit 0      # a mod that needs nothing has nothing to say
    exit $code ;;
  steam)   game_running && exit 10; start_steam window "${@:2}" ;;
  update)  game_running && exit 10; quit_steam || exit 14; updates 2; unpause; start_steam window -silent ;;
  hold)    game_running && exit 10; quit_steam || exit 14; [ "${2:-}" = off ] && updates 0 || updates 1 ;;
  downloads) game_running && exit 10; start_steam window "steam://open/downloads" ;;
  verify)  game_running && exit 10; start_steam window "steam://validate/$APPID" ;;
  begin)
    game_running && exit 10
    if [ "${2:-}" = again ] || { steam_running && [ "$(mode)" != window ]; }; then quit_steam || exit 14; fi
    if ! steam_running || ! signed_in; then request_game; fi      # Steam reads its records at the sign-in, later ones go unseen
    if steam_running; then start_steam window; else unpause; start_steam window -silent; fi ;;
  install)
    game_running && exit 10
    if request_ignored; then stop_wine || exit 14; rm -f "$MANIFEST"; fi      # or Steam believes the game is there and does not ask
    start_steam window "steam://install/$APPID" ;;
  close)   end_game ;;
  stop)    game_running && exit 10; quit_steam ;;
  rest)    # stop, but only when Steam has nothing left to do
    game_running && exit 10; downloading && exit 17
    flags=$(from_manifest StateFlags); [ $(( ${flags:-4} & ~22 )) = 0 ] || exit 17
    quit_steam ;;
  status)
    steam_running && echo "steam=$(mode)" || echo "steam=off"
    signed_in && echo "account=yes" || echo "account=no"
    [ -f "$MANIFEST" ] && tr -d '\r' < "$MANIFEST" | awk -F'"' '/"(StateFlags|BytesToDownload|BytesDownloaded|BytesToStage|BytesStaged)"/ && !s[$2]++ {print $2"="$4}' || true ;;
  *) sed -n '2,10p' "$0"; exit 2 ;;
esac
