<img src="docs/icon.png" width="96" alt="">

# BannerlordML

**Play and mod Mount & Blade II: Bannerlord on Apple Silicon Macs.**

Bannerlord has no Mac version, and Steam on a Mac will not install it. BannerlordML sets up everything the Windows game needs, has Steam download it, and manages your mods. One app, one Install button.

[Türkçe](README.tr.md)

![Setup](docs/setup.png)

> **Not released yet.** It works on the Mac it was written on. We have not yet tested a complete setup, including the 65 GB game download, on a clean Mac.

## How it works

1. Open the app and press **Install**. It downloads Wine and a graphics layer that turns the game's DirectX into Metal, and installs Steam for Windows.
2. Sign in to Steam in the window that opens. The app never sees your password.
3. Press **Install** in Steam. The app shows the download's progress.
4. The app adds mod support, and you can play.

Close it at any point; it continues where it stopped.

## Mods

![The mod list](docs/mods.png)

- **Steam Workshop** mods appear by themselves once you subscribe. For mods from **Nexus**, drop the `.zip`, `.7z` or `.rar` on the window.
- **Load order** comes from the rules mods declare. You can drag to reorder; the rules still win.
- **Warnings** show missing requirements, conflicts, mods built for an older game, and mods we have seen crash on a Mac.
- **Profiles** keep a separate set of mods for each campaign.
- **Saves** are backed up before every launch, and each one shows how its mods differ from the ones you have on.
- **Crashes** are read from the game's log, and the mod that looks responsible is named.

## Requirements

- An Apple Silicon Mac with macOS 14 or later
- Bannerlord in your Steam account
- 85 GB of free space

Tested on one setup only: MacBook Air M4 (24 GB), macOS 27.2.1, Bannerlord v1.5.7.

## Performance

On that MacBook Air, at 1920×1080 with 85 % resolution scale, we measured about 49 FPS on the campaign map, 58 in a field battle, and 42 in a siege with 160 soldiers on each side. Large sieges are limited by the processor; lowering **Battle Size** helps most.

## Known limits

- Multiplayer is untested. It uses BattlEye anti-cheat, so do not count on it.
- One Steam account cannot be online twice: quit other games running through a second Steam, such as Skyrim, first.
- More Trait Info v1.3.1.1 crashes the game at startup.
- `.rar` archives are read with macOS's own tool, and we have not tested them.

## Removing it

Everything is in one folder, saves included: `~/Library/Application Support/BannerlordML`. Copy your saves out if you want to keep them, then delete that folder and the app. The setup may also have installed Apple's Rosetta, which other apps use too.

## Building it yourself

You need Xcode.

```bash
scripts/build-app.sh   # makes dist/BannerlordML.app
swift test
```

- `Sources/BannerlordKit`: setup state, mods, load order, saves, crash reports. No interface code.
- `Sources/BannerlordApp`: the SwiftUI app, in English and Turkish.
- `Resources/setup.sh`: downloads and installs. Every archive is checked against a fixed SHA-256; Steam's installer comes straight from Valve.
- `Resources/engine.sh`: runs Steam and the game. Each workaround is explained next to its line.

If you are getting Bannerlord to run some other way, these are the problems we hit:

| Problem | Cause | Fix |
|---|---|---|
| Black picture, sound works | Some DXMT builds do not draw the game; `331c552` did not on our M4 | Use DXMT `9839e55` |
| Every mod crashes at startup: `Could not load '0Harmony'` | Wine Mono does not find Harmony for BLSE ([#90](https://github.com/BUTR/Bannerlord.BLSE/issues/90), [#113](https://github.com/BUTR/Bannerlord.BLSE/issues/113), [#157](https://github.com/BUTR/Bannerlord.BLSE/issues/157)) | Set `MONO_PATH` to Harmony's `bin` folder |
| `MethodAccessException` when a mod's screen opens | Mono ignores `IgnoresAccessChecksTo`, which UIExtenderEx 3 relies on ([#361](https://github.com/BUTR/Bannerlord.UIExtenderEx/pull/361)) | Turn off its compiled prefabs |
| Loading a save can freeze | Dynamic resolution waits for GPU timers DXMT never completes ([found by bottled-bannerlord](https://github.com/allbutgold/bottled-bannerlord)) | Keep dynamic resolution off |
| A still picture shakes | SMAA x2 shifts every other frame and the two are not blended | Use SMAA |
| Steam's window has no text | Starting Wine through `nohup` drops `DYLD_*`, and Wine loses FreeType | Start Wine directly |

## Credits

[Wine](https://www.winehq.org) and the [Sikarugir](https://github.com/Sikarugir-App) builds, [DXMT](https://github.com/3Shain/dxmt), the [BUTR](https://github.com/BUTR) team's modding tools, and [bottled-bannerlord](https://github.com/allbutgold/bottled-bannerlord), which documented the dynamic resolution freeze. [SkyrimMT](https://github.com/HorrorPills/skyrimmt) showed that this can be made easy. What the app downloads, and under which licences, is in [THIRD_PARTY.md](THIRD_PARTY.md).

## License

[Apache License 2.0](LICENSE).

BannerlordML is an independent fan project. It is not affiliated with or endorsed by TaleWorlds Entertainment or Valve. Mount & Blade and Bannerlord are trademarks of TaleWorlds Entertainment. You need your own copy of the game.
