#!/bin/zsh
# Compiles Resources/Runtime.c into the Windows program that starts the game's own .NET: make-runtime.sh PROGRAM
set -eu
out="${1:?where to}"; out="${out:A}"; cd "${0:A:h}/.."
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
clang --target=x86_64-pc-windows-msvc -O1 -ffreestanding -fasynchronous-unwind-tables -fno-builtin -mno-stack-arg-probe -fno-stack-protector -Wall -Werror -Wno-incompatible-library-redeclaration -c Resources/Runtime.c -o "$work/runtime.obj"
iconutil -c iconset Resources/AppIcon.icns -o "$work/icon.iconset"
python3 -I scripts/link-runtime.py "$work/runtime.obj" "$out" --icon "$work/icon.iconset/icon_128x128@2x.png" --icon "$work/icon.iconset/icon_32x32@2x.png" --icon "$work/icon.iconset/icon_32x32.png" \
  KERNEL32.dll=LoadLibraryExW,GetProcAddress,GetModuleFileNameW,GetCommandLineW,FindFirstFileW,FindNextFileW,WideCharToMultiByte,ExitProcess,GetStdHandle,WriteFile,GetLastError SHELL32.dll=CommandLineToArgvW
