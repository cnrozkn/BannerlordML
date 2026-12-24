# Shared by setup.sh and engine.sh. APP_HOME holds everything this app creates; nothing is installed system-wide.
APP_HOME="${${APP_HOME:?set APP_HOME}:A}"   # the real path: Wine shows no other
RUNTIME="$APP_HOME/runtime"; CACHE="$APP_HOME/cache"; RUN="$APP_HOME/run"; LOGS="$APP_HOME/logs"
export WINEPREFIX="$APP_HOME/prefix"
STEAM="$WINEPREFIX/drive_c/Program Files (x86)/Steam"
GAME="$STEAM/steamapps/common/Mount & Blade II Bannerlord"
DOCS="$WINEPREFIX/drive_c/users/$(id -un)/Documents"
APPID=261550
export PATH="$RUNTIME/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export DYLD_FALLBACK_LIBRARY_PATH="$RUNTIME/lib:/usr/lib"
export WINEDEBUG="${WINEDEBUG:--all}" WINEDLLOVERRIDES="winemenubuilder.exe=d;winedbg.exe=d" MVK_CONFIG_LOG_LEVEL=0

# Compared as plain text: a disk called "Games (SSD)" is no pattern, and another script's own search is no server.
server_running() { local c; for c in ${(f)"$(ps -xww -o command=)"}; do [[ "$c" == "$RUNTIME/"*bin/wineserver* ]] && return 0; done; return 1; }
# Other Wine setups show the same C:\ paths in ps, so ask our own prefix.
# Not anchored to the line start: in some languages (Turkish) the heading runs into the first row.
steam_running()  { server_running && wine tasklist 2>/dev/null | LC_ALL=C grep -qiE 'steam\.exe +[0-9]'; }
game_running()   { pgrep -f 'Win64_Shipping_Client.(Bannerlord(\.BLSE\.[A-Za-z]+)?|TaleWorlds\.MountAndBlade\.Launcher)\.exe' >/dev/null 2>&1; }
# Programs of this environment that outlived its server. They never end by themselves and keep the processor busy.
# ps shows the same C:\ paths for every Wine setup, so they are told apart by the server folder they have open.
# One that was still starting has no such folder yet, but its command still names our runtime. Only asked once the server is gone.
leftovers() {
  local id all p c
  ps -xww -o pid=,command= | while read -r p c; do [[ "$c" == "$RUNTIME/"*bin/wine\ * ]] && print -r -- "$p"; done
  id=$(printf 'server-%x-%x' $(stat -f '%d %i' "$WINEPREFIX" 2>/dev/null)); all=$(pgrep -u $UID -f '\.exe' | paste -sd, -)
  [ -n "$all" ] || return 0
  lsof -n -P -w -Fpn -p "$all" 2>/dev/null | awk -v id="/$id/" '/^p/ {p=substr($0,2)} /^n/ && index($0,id) && !seen[p]++ {print p}'
}
stop_wine() {
  local i p
  if server_running; then
    wineserver -k 2>/dev/null || true
    for i in {1..20}; do server_running || break; sleep 0.5; done
    if server_running; then return 1; fi
  fi
  p=(${(f)"$(leftovers)"}); [ ${#p} -eq 0 ] || kill -KILL $p 2>/dev/null || true
}

# A Wine program only joins a running server that uses the same sync mode, so follow the one Steam was started with.
if server_running && [ "$(cat "$RUN/steam-mode" 2>/dev/null)" = game ]; then export WINEMSYNC=1; else export WINEMSYNC=0; fi
