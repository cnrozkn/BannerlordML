#!/bin/zsh
# Tries the environment in APP_HOME as far as that goes without an account: try.sh FOLDER
#   programs   a 64-bit, a 32-bit and a .NET one, and one that is answered too late (wine/0004)
#   drawing    Direct3D 11 through DXMT and Metal, checked by the colour of a pixel (only with Apple's graphics)
#   Steam      installs it, lets it update itself (600 MB) and waits for the window to sign in
# FOLDER gets a picture of each window. Run by .github/workflows/environment.yml, and by hand before a change to Wine or DXMT.
set -eu
HERE="${0:A:h}"; R="${HERE:h:h}/Resources"; OUT="${1:?a folder for the pictures}"; mkdir -p "$OUT"; OUT="${OUT:A}"; . "$R/env.sh"
swiftc -O "$HERE/windows.swift" -o "$OUT/windows"
window() { "$OUT/windows" $1; }
shot() { local id=$(window $2); [ -n "$id" ] && screencapture -x -o -l$id "$OUT/$1.png"; }
has() { grep -q "$1" || { echo "MISSING: $1"; return 1; }; echo "$1"; }

wine --version
wine cmd /c 'echo 64-bit works' | has '64-bit works'
wine 'C:\windows\syswow64\cmd.exe' /c 'echo 32-bit works' | has '32-bit works'
print 'class A { static void Main() { System.Console.WriteLine(".NET works for " + System.Environment.UserName); } }' > "$OUT/a.cs"
cd "$OUT"; mcs=$(print -r -- "$RUNTIME"/share/wine/mono/wine-mono-*/lib/mono/4.5/mcs.exe)
wine "Z:${mcs//\//\\}" /nologo /out:a.exe a.cs; wine a.exe | has ".NET works for $(id -un)"      # the saves are in a folder of that name

windows_program() {  # windows_program NAME DLL=symbol,.. : like the app's own, see scripts/make-runtime.sh
  clang --target=x86_64-pc-windows-msvc -O1 -ffreestanding -fasynchronous-unwind-tables -fno-builtin -mno-stack-arg-probe -fno-stack-protector -Wno-incompatible-library-redeclaration -c "$HERE/$1.c" -o "$1.obj"
  python3 -I "${R:h}/scripts/link-runtime.py" "$1.obj" "$1.exe" "${@:2}"
}
windows_program late KERNEL32.dll=CreateNamedPipeA,CreateFileA,ReadFile,WriteFile,VirtualAlloc,VirtualFree,CreateThread,Sleep,GetStdHandle,ExitProcess,GetLastError
wine late.exe | has 'Late answers do no harm'

if [ "$(uname -m)" = arm64 ]; then
  windows_program draw KERNEL32.dll=GetStdHandle,WriteFile,ExitProcess,Sleep USER32.dll=CreateWindowExA,PeekMessageA,DispatchMessageA d3d11.dll=D3D11CreateDeviceAndSwapChain
  wine draw.exe & drawing=$!; for i in {1..20}; do sleep 0.5; [ -z "$(window 700)" ] || break; done; sleep 1; shot drawing 700 || true; wait $drawing; echo "Direct3D draws"
fi
stop_wine; cd /

zsh "$R/setup.sh" steam | grep -v progress; zsh "$R/engine.sh" steam
log="$STEAM/logs/webhelper.txt"; boot="$STEAM/logs/bootstrap_log.txt"; gone=0; restarts=0
for i in {1..300}; do
  sleep 3; [ -n "$(window 650)" ] && grep -q LoadEnd "$log" 2>/dev/null && break
  # Now and then Steam does not come back from its own update. The app starts it again, see SteamWatch.
  if [[ "$(tr -d '\r' 2>/dev/null < "$boot" | grep . | tail -1)" == *"] Shutdown" ]] || ! steam_running; then gone=$((gone+1)); else gone=0; fi
  if [ $gone -ge 14 ] && [ $restarts -lt 3 ]; then
    restarts=$((restarts+1)); gone=0; echo "Steam was gone after $((i*3)) seconds. What is left of it:"; ps -axww -o pid=,command= | grep -iE '[.]exe' | grep -v grep | cut -c1-120 || true
    zsh "$R/engine.sh" stop; zsh "$R/engine.sh" steam
  fi
done
sleep 10; shot steam 650 || { echo "Steam shows no window"; tail -5 "$STEAM/logs/bootstrap_log.txt" "$LOGS/steam.log"; exit 1; }
echo "Steam asks to sign in"; zsh "$R/engine.sh" stop
