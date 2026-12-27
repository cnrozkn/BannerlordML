#!/bin/zsh
# Tries the environment in APP_HOME as far as that goes without an account: try.sh FOLDER
#   programs   a 64-bit, a 32-bit and a .NET one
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

if [ "$(uname -m)" = arm64 ]; then
  clang --target=x86_64-pc-windows-msvc -O1 -ffreestanding -fasynchronous-unwind-tables -fno-builtin -mno-stack-arg-probe -fno-stack-protector -Wno-incompatible-library-redeclaration -c "$HERE/draw.c" -o draw.obj
  python3 -I "${R:h}/scripts/link-runtime.py" draw.obj draw.exe KERNEL32.dll=GetStdHandle,WriteFile,ExitProcess,Sleep USER32.dll=CreateWindowExA,PeekMessageA,DispatchMessageA d3d11.dll=D3D11CreateDeviceAndSwapChain
  wine draw.exe & drawing=$!; for i in {1..20}; do sleep 0.5; [ -z "$(window 700)" ] || break; done; sleep 1; shot drawing 700 || true; wait $drawing; echo "Direct3D draws"
fi
stop_wine; cd /

zsh "$R/setup.sh" steam | grep -v progress; zsh "$R/engine.sh" steam
log="$STEAM/logs/webhelper.txt"; gone=0; restarts=0
for i in {1..240}; do
  sleep 3; [ -n "$(window 650)" ] && grep -q LoadEnd "$log" 2>/dev/null && break
  # Once in ten updates Steam does not come back by itself. The app starts it again, see SteamWatch.
  if pgrep -if 'steam\.exe' >/dev/null; then gone=0; else gone=$((gone+1)); fi
  if [ $gone = 8 ] && [ $restarts -lt 3 ]; then restarts=$((restarts+1)); gone=0; echo "Steam was gone after $((i*3)) seconds, started again"; zsh "$R/engine.sh" steam; fi
done
sleep 10; shot steam 650 || { echo "Steam shows no window"; tail -5 "$STEAM/logs/bootstrap_log.txt" "$LOGS/steam.log"; exit 1; }
echo "Steam asks to sign in"; zsh "$R/engine.sh" stop
