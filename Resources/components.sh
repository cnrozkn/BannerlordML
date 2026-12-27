# What setup downloads. Every archive is pinned by SHA-256, so a changed file is refused.
# Our own build of Wine, with its source next to it: scripts/build-wine.sh and wine/README.md
RUNTIME_VERSION="wine-11.0-1"       # LGPL-2.1+
RUNTIME_URL="https://github.com/cnrozkn/BannerlordML/releases/download/$RUNTIME_VERSION/BannerlordML-$RUNTIME_VERSION.tar.xz"
RUNTIME_SHA256="aba7689248a951fb0622b1e16167846e284b65ef9800e07560d5a5916f83d3e2"
MONO_URL="https://dl.winehq.org/wine/wine-mono/10.4.1/wine-mono-10.4.1-x86.tar.xz"   # the version this Wine asks for
MONO_SHA256="a16606ef0724202e6a6848ece6e0cbba64d11e2f11aefe744af1d93c6d9f99bb"
DXMT_VERSION="0.81"                 # official release, LGPL-2.1
DXMT_URL="https://github.com/3Shain/dxmt/releases/download/v0.81/dxmt-v0.81.tar.gz"
DXMT_SHA256="476e59eccd974c3dc74510ea8a9d8d923684414ff1a67c3c76d919cc05eccbe3"
STEAM_URL="https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe"   # Valve updates it in place: not pinned

# Mod support: the loader and the libraries most mods need. ID|URL|SHA256
MOD_LOADER="https://github.com/BUTR/Bannerlord.BLSE/releases/download/v1.7.5/Bannerlord.BLSE.7z|b80acc389b1ebc43e4dec4f85ecb46acf1ba71d371be535c78df03720a7e0ab9"   # MIT
MOD_LIBRARIES=(
  "Bannerlord.Harmony|https://github.com/BUTR/Bannerlord.Harmony/releases/download/v2.4.3.251/Bannerlord.Harmony.7z|529851a0d46306c249c9af8425d71232999cbfa8cbddf2bf3fbaac4dac7aa367"
  "Bannerlord.ButterLib|https://github.com/BUTR/Bannerlord.ButterLib/releases/download/v2.12.0/Bannerlord.ButterLib.7z|78ce51c40918e891585eec04b3141b4cacd2cdd3c573d953773813e5e0d1ba4b"
  "Bannerlord.UIExtenderEx|https://github.com/BUTR/Bannerlord.UIExtenderEx/releases/download/v3.0.3/Bannerlord.UIExtenderEx.7z|8450d57c81b6b63952cab62d87d2de354cac3fda0d12980e36e75e8ccd6dab05"
  "Bannerlord.MBOptionScreen|https://github.com/Aragas/Bannerlord.MBOptionScreen/releases/download/v5.13.1/Bannerlord.MBOptionScreen.7z|c93828d37f6e40ab4a1b556e70b0a3b5f926eaa3b4ee6f212324408ef343ed03"
)
