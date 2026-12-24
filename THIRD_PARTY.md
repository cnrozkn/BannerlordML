# What BannerlordML downloads

This repository contains none of the software below. The app downloads it during setup, on your Mac, from the addresses in [`Resources/components.sh`](Resources/components.sh). Everything except Steam's installer is pinned by SHA-256 and used unmodified.

| Component | Version | Licence | Source |
|---|---|---|---|
| Wine (Sikarugir build), in the tf2mt runtime with MoltenVK, DXVK and Wine Mono | 10.0, runtime 0.6.11 | LGPL-2.1-or-later (Wine); see the runtime's own `THIRD_PARTY.md` for the rest | [WineHQ](https://gitlab.winehq.org/wine/wine), [Sikarugir](https://github.com/Sikarugir-App), [tf2mt](https://github.com/HorrorPills/tf2mt) |
| DXMT | `9839e55`, unmodified CI build | LGPL-2.1 | [3Shain/dxmt](https://github.com/3Shain/dxmt/tree/9839e55f98d4aca103957ee4132d6395a325a9ed) |
| Steam for Windows | current | Valve's Steam Subscriber Agreement | [Valve](https://store.steampowered.com/about/) |
| BLSE | 1.7.5 | MIT | [BUTR/Bannerlord.BLSE](https://github.com/BUTR/Bannerlord.BLSE) |
| Harmony | 2.4.3.251 | MIT | [BUTR/Bannerlord.Harmony](https://github.com/BUTR/Bannerlord.Harmony) |
| ButterLib | 2.12.0 | MIT | [BUTR/Bannerlord.ButterLib](https://github.com/BUTR/Bannerlord.ButterLib) |
| UIExtenderEx | 3.0.3 | LGPL-3.0 | [BUTR/Bannerlord.UIExtenderEx](https://github.com/BUTR/Bannerlord.UIExtenderEx) |
| Mod Configuration Menu | 5.13.1 | MIT | [Aragas/Bannerlord.MBOptionScreen](https://github.com/Aragas/Bannerlord.MBOptionScreen) |

The game itself comes from Steam, through your own account.
