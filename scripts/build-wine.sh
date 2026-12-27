#!/bin/zsh
# Builds the Wine this app runs the game on, from the source code CodeWeavers publishes (LGPL) and our patches in wine/.
#   build-wine.sh FOLDER [fetch | tools | libraries | configure | make | pack | archive | all]
# Everything happens in FOLDER, nothing is installed. Needs Xcode, Rosetta, 6 GB and, on an M4, about a quarter of an hour.
# The result is FOLDER/BannerlordML-wine-VERSION.tar.xz and, because its licence asks for that, FOLDER/BannerlordML-wine-VERSION-source.tar
# What the patches do, and what is in the package: wine/README.md
#
# This is not CrossOver, and CodeWeavers neither made nor supports it. Please do not ask them for help with it.
set -eu
REPO="${0:A:h:h}"; W="${1:?a folder to work in}"; mkdir -p "$W"; W="${W:A}"
[[ "$W" != *[[:space:]]* ]] || { echo "The folder's path must not contain spaces"; exit 2; }
WINE_NAME="wine-11.0-3"

# NAME|URL|SHA256
SOURCES=(
  "cx|https://media.codeweavers.com/pub/crossover/source/crossover-sources-26.3.0.tar.gz|ac99c8ca4b3848f3e81784135f023df266b61c2345726ea55a50b3e030dd6872"
  "freetype|https://download.savannah.gnu.org/releases/freetype/freetype-2.15.0.tar.xz|93cd47eb719c325107f2d3cf087d06299e944c3b48a40b55537302304dea1dd5"
  "gmp|https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz|a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898"
  "nettle|https://ftp.gnu.org/gnu/nettle/nettle-3.10.2.tar.gz|fe9ff51cb1f2abb5e65a6b8c10a92da0ab5ab6eaf26e7fc2b675c45f1fb519b5"
  "gnutls|https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/gnutls-3.8.13.tar.xz|ffed8ec1bf09c2426d4f14aae377de4753b53e537d685e604e99a8b16ca9c97e"
  "sdl2|https://github.com/libsdl-org/SDL/releases/download/release-2.32.10/SDL2-2.32.10.tar.gz|5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165"
  "mingw|https://github.com/mstorsjo/llvm-mingw/releases/download/20261202/llvm-mingw-20261202-ucrt-macos-universal.tar.xz|cbf33e0d169989c45f250c01e22f6db85471def1c53474a9b408419de2f2e4fa"
  "bison|https://ftp.gnu.org/gnu/bison/bison-3.8.2.tar.xz|9bba0214ccf7f1079c5d59210045227bcf619519840ebfa80cd3849cff5a5bf2"
)
P="$W/prefix"; S="$W/src"; B="$W/build"; D="$W/downloads"; H=x86_64-apple-darwin
export PATH="$W/tools/bin:/usr/bin:/bin:/usr/sbin:/sbin:$S/mingw/bin" MACOSX_DEPLOYMENT_TARGET=15.0 COPYFILE_DISABLE=1   # llvm-mingw last: it brings a clang of its own
J="-j$(sysctl -n hw.ncpu)"

fetch_one() {
  local name url sum file; IFS='|' read -r name url sum <<< "$1"; file="$D/${url:t}"
  echo "$sum  $file" | shasum -a 256 -c - >/dev/null 2>&1 || curl -fsSL --connect-timeout 15 --retry 5 --retry-all-errors -o "$file" "$url"
  echo "$sum  $file" | shasum -a 256 -c - >/dev/null || { echo "$file is not the file we expect"; return 1; }
  rm -rf "$S/$name"; mkdir -p "$S/$name"
  if [ $name = cx ]; then tar -xf "$file" -C "$S/$name" --strip-components=2 sources/wine
  else tar -xf "$file" -C "$S/$name" --strip-components=1; fi
}
do_fetch() {
  mkdir -p "$D" "$S"; local s p pids=(); for s in "${SOURCES[@]}"; do fetch_one "$s" & pids+=($!); done; for p in $pids; do wait $p; done
  for p in "$REPO"/wine/*.patch(N); do echo "${p:t}"; patch -s -p1 -d "$S/cx" < "$p"; done
}

do_tools() { mkdir -p "$B/bison"; cd "$B/bison"; "$S/bison/configure" --quiet --prefix="$W/tools" --disable-nls; make -s $J; make -s install; }

library() {  # library NAME [OPTION..]
  local n=$1; shift; mkdir -p "$B/$n"; cd "$B/$n"
  "$S/$n/configure" --quiet --prefix="$P" --libdir="$P/lib" --build=$H --host=$H "$@"; make -s $J; make -s install
}
do_libraries() {
  export CC="clang -arch x86_64" CXX="clang++ -arch x86_64" CFLAGS="-O2 -std=gnu17 -ffile-prefix-map=$W=." CXXFLAGS="-O2 -ffile-prefix-map=$W=."
  library freetype --enable-shared --disable-static --without-harfbuzz --without-brotli --without-png --without-bzip2 --with-zlib=yes
  library sdl2 --enable-shared --disable-static --disable-video-x11
  library gmp --enable-static --disable-shared --with-pic --enable-fat
  export CPPFLAGS="-I$P/include" LDFLAGS="-L$P/lib"
  library nettle --enable-static --disable-shared --enable-pic --disable-documentation --enable-fat
  export PKG_CONFIG=/usr/bin/true      # everything it would look up is given here
  export NETTLE_CFLAGS="-I$P/include" NETTLE_LIBS="-L$P/lib -lnettle" HOGWEED_CFLAGS="-I$P/include" HOGWEED_LIBS="-L$P/lib -lhogweed -lnettle -lgmp"
  export GMP_CFLAGS="-I$P/include" GMP_LIBS="-L$P/lib -lgmp"
  # 3.8.13 is the last one that brings libtasn1 along
  library gnutls --enable-shared --disable-static --with-included-libtasn1 --with-included-unistring --without-p11-kit --without-idn --without-zlib \
    --without-brotli --without-zstd --without-tpm --without-tpm2 --sysconfdir=/etc --datarootdir=/usr/share --with-system-priority-file=/etc/gnutls/config --disable-doc --disable-tests --disable-tools --disable-cxx --disable-nls
}

# No video, printing or scanning, and no library for Vulkan: the game draws through DXMT and plays its films itself.
do_configure() {
  local clean="-ffile-prefix-map=$W=."      # or messages inside the programs name folders of this Mac
  mkdir -p "$B/wine"; cd "$B/wine"
  export ac_cv_lib_soname_freetype=libfreetype.6.dylib ac_cv_lib_soname_gnutls=libgnutls.30.dylib ac_cv_lib_soname_SDL2=libSDL2-2.0.0.dylib
  export ac_cv_lib_soname_vulkan= ac_cv_lib_soname_MoltenVK=libMoltenVK.dylib      # win32u does not compile without a name; the library is not in the package
  # Only macOS 27 has pipe2. A newer Xcode finds it all the same, and Wine would then crash on every older macOS before it says a word.
  export ac_cv_func_pipe2=no
  "$S/cx/configure" --quiet --prefix=/ --build=$H --host=$H \
    CC="/usr/bin/clang -arch x86_64" CXX="/usr/bin/clang++ -arch x86_64" OBJC="/usr/bin/clang -arch x86_64" BISON="$W/tools/bin/bison" \
    x86_64_CC=x86_64-w64-mingw32-clang i386_CC=i686-w64-mingw32-clang CFLAGS="-O2 -Wno-deprecated-declarations $clean" CROSSCFLAGS="-O2 $clean" \
    LDFLAGS="-Wl,-headerpad_max_install_names -Wl,-rpath,@loader_path/../.. -Wl,-rpath,$P/lib" \
    FREETYPE_CFLAGS="-I$P/include/freetype2" FREETYPE_LIBS="-L$P/lib -lfreetype" GNUTLS_CFLAGS="-I$P/include" GNUTLS_LIBS="-L$P/lib -lgnutls" \
    SDL2_CFLAGS="-I$P/include/SDL2" SDL2_LIBS="-L$P/lib -lSDL2" \
    --enable-archs=i386,x86_64 --disable-tests --with-mingw --with-coreaudio --with-freetype --with-gnutls --with-sdl --with-opencl \
    --with-vulkan --without-gstreamer --without-ffmpeg --without-alsa --without-capi --without-cups --without-dbus --without-fontconfig \
    --without-gettext --without-gettextpo --without-gphoto --without-gssapi --without-inotify --without-krb5 --without-netapi --without-oss \
    --without-pcap --without-pcsclite --without-pulse --without-sane --without-udev --without-usb --without-v4l2 --without-wayland --without-x
}
do_make() { cd "$B/wine"; nice make -s $J; }

do_pack() {
  local out="$W/out" o="$W/package/wine" f l
  cd "$B/wine"; rm -rf "$out" "$W/package"; make -s install DESTDIR="$out"
  mkdir -p "$o/bin" "$o/lib" "$o/share" "$o/LICENSES"
  cp -Rc "$out/lib/wine" "$o/lib/"; cp -Rc "$out/share/wine" "$o/share/"; cp -c "$out/bin/wine" "$out/bin/wineserver" "$o/bin/"
  rm -rf "$o"/lib/wine/*/*.a(N) "$o"/lib/wine/*/*.def(N)      # only for building programs
  for l in gnutls.30 freetype.6 SDL2-2.0.0; do cp -c "$P/lib/lib$l.dylib" "$o/lib/"; install_name_tool -id "@rpath/lib$l.dylib" "$o/lib/lib$l.dylib" 2>/dev/null; done
  for f in "$o"/bin/* "$o"/lib/*.dylib "$o"/lib/wine/x86_64-unix/*(.); do
    file -b "$f" | grep -q Mach-O || continue
    install_name_tool -delete_rpath "$P/lib" "$f" 2>/dev/null || true
    strip -x "$f" 2>/dev/null || true; codesign -f -s - "$f" 2>/dev/null
  done
  llvm-strip --strip-debug "$o"/lib/wine/*-windows/*(.) 2>/dev/null || true
  cp "$REPO/wine/README.md" "$o/"
  mkdir -p "$o"/LICENSES/{wine,gnutls,nettle,gmp,freetype,sdl2}; cp "$S/cx/LICENSE" "$S/cx/COPYING.LIB" "$S/cx/AUTHORS" "$o/LICENSES/wine/"
  cp "$S"/gnutls/(LICENSE|COPYING*)(N) "$o/LICENSES/gnutls/"; cp "$S"/nettle/COPYING* "$o/LICENSES/nettle/"; cp "$S"/gmp/COPYING* "$o/LICENSES/gmp/"
  cp "$S/freetype/LICENSE.TXT" "$S/freetype/docs/FTL.TXT" "$o/LICENSES/freetype/"; cp "$S/sdl2/LICENSE.txt" "$o/LICENSES/sdl2/"
  # Nothing in the package may point at this Mac
  if grep -rlE "$W|/opt/homebrew|/usr/local/(opt|Cellar)" "$o/bin" "$o/lib"; then echo "These files name folders of this Mac"; exit 3; fi
  # Nor may it need a macOS newer than the oldest one we promise. Such functions are linked weakly: missing, and nobody says so.
  # SDL and FreeType ask before they use one. Wine does not, except for the first of these; the others are old and only out of favour.
  for f in "$o"/bin/* "$o"/lib/wine/x86_64-unix/*.so "$o"/lib/libgnutls*; do nm -m "$f" 2>/dev/null | grep '(undefined) weak' | sed "s#^ *#${f:t} #"; done | grep -vE '_(__ulock_wait2|cl[A-Z][A-Za-z0-9]+) ' \
    && { echo "Not every macOS since $MACOSX_DEPLOYMENT_TARGET has these"; exit 3; } || true
  for f in "$o"/bin/* "$o"/lib/*.dylib "$o"/lib/wine/x86_64-unix/*.so; do otool -L "$f" | tail -n +2 | awk '{print $1}'; done | grep -vE '^(/usr/lib/|/System/|@rpath/|@loader_path/)' && { echo "Something is missing from the package"; exit 3; } || true
}

do_archive() {  # the licence asks for the source next to the programs: all of it, as downloaded, with the patches and this script
  cd "$W"; rm -f BannerlordML-$WINE_NAME*(N)
  tar -cJf BannerlordML-$WINE_NAME.tar.xz --options xz:compression-level=9,xz:threads=0 -C package wine
  tar -cf BannerlordML-$WINE_NAME-source.tar -C "$REPO" wine scripts/build-wine.sh -C "$W" downloads/{crossover,freetype,gmp,nettle,gnutls,SDL2}*
  shasum -a 256 BannerlordML-$WINE_NAME*.tar* | tee SHA256SUMS; ls -l BannerlordML-$WINE_NAME*.tar*
}

case "${2:-all}" in
  fetch|tools|libraries|configure|make|pack|archive) do_$2 ;;
  all) do_fetch; do_tools; do_libraries; do_configure; do_make; do_pack; do_archive ;;
  *) sed -n '2,8p' "$0"; exit 2 ;;
esac
