# What setup downloads. Every archive is pinned by SHA-256, so a changed file is refused.
RUNTIME_VERSION="wine10.0-0.6.11"   # Wine 10.0 (Sikarugir build), LGPL-2.1+
RUNTIME_URL="https://github.com/HorrorPills/tf2mt/releases/download/v0.1.0/tf2mt-runtime-wine10.0-0.6.11.tar.xz"
RUNTIME_SHA256="dab53cd358deb93aae42106a847f1b8a721312394910134c08f88331aa9b2100"
DXMT_VERSION="9839e55"              # unmodified CI build of github.com/3Shain/dxmt, LGPL-2.1
DXMT_URL="https://github.com/HorrorPills/skyrimmt/releases/download/v1.0.3/dxmt-9839e55-builtin.tar.gz"
DXMT_SHA256="7ff75df79158e656862295a0d6a2258642f12c39e9c67b097a1ef909952c5622"
STEAM_URL="https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe"   # Valve updates it in place: not pinned

# Mod support: the loader and the libraries most mods need. ID|URL|SHA256
MOD_LOADER="https://github.com/BUTR/Bannerlord.BLSE/releases/download/v1.7.5/Bannerlord.BLSE.7z|b80acc389b1ebc43e4dec4f85ecb46acf1ba71d371be535c78df03720a7e0ab9"   # MIT
MOD_LIBRARIES=(
  "Bannerlord.Harmony|https://github.com/BUTR/Bannerlord.Harmony/releases/download/v2.4.3.251/Bannerlord.Harmony.7z|529851a0d46306c249c9af8425d71232999cbfa8cbddf2bf3fbaac4dac7aa367"
  "Bannerlord.ButterLib|https://github.com/BUTR/Bannerlord.ButterLib/releases/download/v2.12.0/Bannerlord.ButterLib.7z|78ce51c40918e891585eec04b3141b4cacd2cdd3c573d953773813e5e0d1ba4b"
  "Bannerlord.UIExtenderEx|https://github.com/BUTR/Bannerlord.UIExtenderEx/releases/download/v3.0.3/Bannerlord.UIExtenderEx.7z|8450d57c81b6b63952cab62d87d2de354cac3fda0d12980e36e75e8ccd6dab05"
  "Bannerlord.MBOptionScreen|https://github.com/Aragas/Bannerlord.MBOptionScreen/releases/download/v5.13.1/Bannerlord.MBOptionScreen.7z|c93828d37f6e40ab4a1b556e70b0a3b5f926eaa3b4ee6f212324408ef343ed03"
)
