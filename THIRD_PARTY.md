# What BannerlordML downloads

This repository contains none of the software below, only our patches to Wine. The app downloads it during setup, on your Mac, from the addresses in [`Resources/components.sh`](Resources/components.sh). Everything except Steam's installer is pinned by SHA-256. Wine is our own build, made with [`scripts/build-wine.sh`](scripts/build-wine.sh); the rest is used unmodified.

| Component | Version | Licence | Source |
|---|---|---|---|
| Wine, our own build, with GnuTLS, Nettle, GMP, FreeType and SDL | 11.0, package 2 | LGPL-2.1-or-later (Wine); the others are listed in [`wine/README.md`](wine/README.md) | [Source, patches and package](https://github.com/cnrozkn/BannerlordML/releases/tag/wine-11.0-2), made from [CodeWeavers' source](https://media.codeweavers.com/pub/crossover/source/) |
| Wine Mono | 10.4.1, the official release | mostly MIT and LGPL-2.1, see its own files | [WineHQ](https://dl.winehq.org/wine/wine-mono/10.4.1/) |
| DXMT | 0.81, the official release | LGPL-2.1 | [3Shain/dxmt](https://github.com/3Shain/dxmt/releases/tag/v0.81) |
| Steam for Windows | current | Valve's Steam Subscriber Agreement | [Valve](https://store.steampowered.com/about/) |
| BLSE | 1.7.5 | MIT | [BUTR/Bannerlord.BLSE](https://github.com/BUTR/Bannerlord.BLSE) |
| Harmony | 2.4.3.251 | MIT | [BUTR/Bannerlord.Harmony](https://github.com/BUTR/Bannerlord.Harmony) |
| ButterLib | 2.12.0 | MIT | [BUTR/Bannerlord.ButterLib](https://github.com/BUTR/Bannerlord.ButterLib) |
| UIExtenderEx | 3.0.3 | LGPL-3.0 | [BUTR/Bannerlord.UIExtenderEx](https://github.com/BUTR/Bannerlord.UIExtenderEx) |
| Mod Configuration Menu | 5.13.1 | MIT | [Aragas/Bannerlord.MBOptionScreen](https://github.com/Aragas/Bannerlord.MBOptionScreen) |

The game itself comes from Steam, through your own account.
