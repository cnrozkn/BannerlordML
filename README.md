<div align="center">

<img src="docs/icon.png" width="112" alt="">

# BannerlordML

**Play and mod Mount & Blade II: Bannerlord on Apple silicon Macs.**

[![CI](https://github.com/cnrozkn/BannerlordML/actions/workflows/ci.yml/badge.svg)](https://github.com/cnrozkn/BannerlordML/actions/workflows/ci.yml)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE)
![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black)

English · [Türkçe](README.tr.md)

</div>

https://github.com/user-attachments/assets/41fb65a3-7aed-4a90-99e6-0be37f187c8d

Bannerlord has no Mac version, and Steam on a Mac will not install it. BannerlordML sets up everything the Windows game needs, has Steam download it with your own account, and manages your mods. One app, one Install button.

**[Download BannerlordML](https://github.com/cnrozkn/BannerlordML/releases/latest)** · free, open source, notarized by Apple

> **An early version.** It works on the Mac it was written on, a MacBook Air M4 with macOS 27: from nothing to a modded campaign, including the 65 GB download. The game has not been played on any other Mac yet. There we have only run the setup, on GitHub's Macs with macOS 15 and 26, as far as Steam's sign-in window. If you try it, [tell us how it went](https://github.com/cnrozkn/BannerlordML/issues/new/choose).

## What it does

- **Sets the game up.** Wine, a graphics layer that turns DirectX into Metal, Steam for Windows, the game and mod support, in one go. Stop at any point; it continues from there.
- **Finds mods.** Search the Steam Workshop inside the app and press **Add**: Steam downloads the mod out of sight, together with the mods it needs, and it turns on by itself. Mods made for an older game say so before you add them. Nexus Mods is there too: press **Get it**, download on the mod's page, and the app installs the file as soon as it arrives. It also says when a mod from Nexus has an update.
- **Translates mods.** Most mods speak only English. One click, and macOS translates them into the language you play in, on your Mac and offline once it has the language. (macOS 26 or later, with the fast engine.) The app teaches it the game's own words, so a party is not a celebration, and leaves in English what it is not sure of. [How it works](docs/translation.md).
- **Manages mods.** Turn them on and off, unsubscribe, or drop a `.zip`, `.7z` or `.rar` on the window. Load order follows the rules mods declare, and you can drag to change the rest.
- **Warns before you play.** Missing requirements, conflicts, mods built for an older game, and mods we have seen crash on a Mac.
- **Keeps campaigns apart.** Each profile has its own mods and its own banner, in the colors your clan has in the game.
- **Shares mod lists.** Save a profile's mods as a small file or as text. Whoever opens it gets the same profile, with links to the mods they still need.
- **Protects your saves.** They are backed up before every start, and each one shows how its mods differ from yours.
- **Plays without the internet.** On a train or a plane the app starts Steam offline by itself, and your Workshop mods work as usual. The game must have been started once with a connection. [How it works](docs/offline.md).
- **Gets past a frozen start.** About once in thirty starts the game hangs before anything shows up. The app notices and starts it again.
- **Goes straight back in.** Press **Continue** next to a save and the game opens in that campaign.
- **Tunes the graphics.** Three presets worked out from your chip, memory and display. After you play, the app shows your frame rate on the map and in battles. If it was slow, it suggests one change that fits what it measured, and the next session shows whether that helped.
- **Runs on the faster .NET.** Bannerlord brings a second .NET along, for its Xbox edition. The app starts the game on that one instead of Wine's replacement: with 11 mods our campaign was on the screen after 27 seconds instead of 37, and the game took 600 MB less memory. The frame rate stays about the same. If the game crashes at startup that way, the app takes the usual way by itself. [How it works](docs/engine.md).
- **Keeps the Mac cooler.** The game burns as much power waiting for the next frame as it does drawing. The app has macOS hold the frame rate instead: that halved the processor's power on our Mac, from 7.9 to 4.2 W on the map and from 7.6 to 3.7 W in a battle, for the same 60 frames. With mods, it also slows down by itself behind other programs. [Why and how](docs/heat.md).
- **Uses your Retina display.** The game sees half of a MacBook display's pixels each way, and macOS blows that up. With Apple's MetalFX the app fills all of them, and the picture gets visibly sharper. It costs 1.6 ms a frame on our Mac, so it starts switched off where that is too much. [How it works](docs/display.md).
- **Leaves the memory to the game.** Steam's store and library are a browser that sits next to a game with more than 2 GB, even when nobody sees it. The app closes it once Steam has signed in: Steam went from 2.6 GB to 270 MB on our Mac. It also skips the 16 seconds of logos at every start, if you like.
- **Protects your campaign.** Steam updates mods without asking. The app keeps the versions your last good session ran with, says what changed, and goes back to the earlier one with a click. It asks before you remove a mod your saves use. And it can hold Bannerlord itself at its version until your campaign is over; when you want the update, Steam installs it out of sight.
- **Keeps a chronicle.** Gold, troops and fiefs of each campaign, day by day, with a picture of it to share.
- **Explains crashes.** It reads the game's log and names the mod that looks responsible. If the log says nothing, **Help → Find it** starts the game with fewer and fewer mods until it knows which one stops it.
- **Updates itself.** When a new version of the app is out, the start page says so. Press **Update**, and a few seconds later the new one is open. The app only accepts a version signed by the same Apple developer as itself.
- **Knows the Mac side.** It tells you when Low Power Mode slows the game down and why F1 to F9 change the brightness instead of giving orders.

| | |
|---|---|
| ![Mods](docs/mods.png) | ![Performance](docs/performance.png) |
| ![Saves](docs/saves.png) | ![Setup](docs/setup.png) |

## Setup

1. Download `BannerlordML.dmg` from the [latest release](https://github.com/cnrozkn/BannerlordML/releases/latest), open it and drag the app to **Applications**.
2. Open the app and press **Install**.
3. Sign in to Steam in the window that opens. The app never sees your password. If macOS asks whether BannerlordML may find devices on your network: that is Steam looking for your other devices, and you can decline.
4. The download starts by itself, and Steam stays out of sight. Keep your Mac plugged in until it is done.

### Requirements

- A Mac with Apple silicon and macOS 15 or later
- Bannerlord in your Steam account
- 85 GB of free space, on an APFS disk of your choice. At least 70 GB of it must be empty right now: Steam does not count what macOS would clear later

Played on one Mac only: MacBook Air M4 (24 GB), macOS 27.2.1, Bannerlord v1.5.7.

## Steam and your account

Steam is Valve's own program here, downloaded from Valve. You sign in in its own window, and it downloads the game you own. Around that, the app does things Valve has not approved: it keeps Steam out of sight, closes its store browser while you play, and passes **Add** and **Unsubscribe** for Workshop mods on to Steam without opening its window.

Valve's [Subscriber Agreement](https://store.steampowered.com/subscriber_agreement/) forbids unauthorized software that controls Steam, and automation, and it lets Valve restrict an account for either (sections 4.B to 4.D). It does not say whether an app like this one counts. The account we built the app with has had no trouble so far, but that is one account, and we cannot promise anything for yours.

## When the game updates

Steam updates the game. The app sees that an update is waiting, will not start the game halfway through it, and afterwards lists the enabled mods whose authors have not named the new version yet. Your saves are backed up before the first start on the new version.

If an update breaks a mod, turn it off or wait for its author. If it breaks the game on Mac, the fix comes with an update of BannerlordML, and the app offers to renew its game environment.

## Performance

On the MacBook Air above, at 1920×1080 with 85 % resolution, we measured about 49 FPS on the campaign map, 58 in a field battle, and 42 in a siege with 160 soldiers on each side. Large sieges are limited by the processor, so fewer soldiers helps most. The first battle can stutter for about half a minute at its start.

A MacBook Air has no fan, so it slows down once it is warm. In a session of an hour and a half with 11 mods, limited to 60 FPS, battles ran at 59 FPS for the first ten minutes and at 49 on average after that, and the map mostly at 35 to 45. The player did not notice. [More about heat](docs/heat.md).

## Known limits

- Multiplayer is untested. It uses BattlEye anti-cheat, so do not count on it.
- One Steam account cannot be online twice. Quit Steam for Mac before you play.
- More Trait Info v1.3.1.1 crashes the game at startup when the fast engine is off.
- A `.rar` archive with a password, one split into parts, and the old format's "solid" kind have to be unpacked with another app. Then drop the folder on the window.

## Languages

English, Turkish, German, French, Italian, Spanish, Brazilian Portuguese, Polish, Russian, Japanese, Korean, Simplified and Traditional Chinese. The translations are machine-made and no native speaker has checked them yet; [corrections are welcome](CONTRIBUTING.md#translations).

## Removing it

**Settings → Remove the game** moves the game, Steam and everything else the app downloaded to the Trash. Your saves, settings and mod profiles stay, and come back if you install again. To remove those too, delete `~/Library/Application Support/BannerlordML`, or the folder you chose, and then the app. The setup may also have installed Apple's Rosetta, which other apps use too.

## Building it yourself

You need Xcode 26.4 or later.

```bash
scripts/build-app.sh   # makes dist/BannerlordML.app
swift test
```

- `Sources/BannerlordKit`: setup state, mods, load order, saves, settings, crash reports. No interface code.
- `Sources/BannerlordApp`: the SwiftUI app.
- `Resources/setup.sh`: downloads and installs. Every archive is checked against a fixed SHA-256; Steam's installer comes straight from Valve.
- `scripts/build-wine.sh` and `wine/`: build the Wine the game runs on, from source. The app does not need this; it downloads the finished package.
- `Resources/Runtime.c` and `Runtime.cs`: start the game on its own .NET. [docs/engine.md](docs/engine.md) explains why and how.
- `Resources/engine.sh`: runs Steam and the game. Each workaround is explained next to its line.

[CONTRIBUTING.md](CONTRIBUTING.md) has the rest.

<details>
<summary>Getting Bannerlord to run some other way? These are the problems we hit</summary>

| Problem | Cause | Fix |
|---|---|---|
| Black picture, sound works | Some DXMT builds do not draw the game; `331c552` did not on our M4 | Use DXMT 0.81 |
| The game exits at startup with DXMT 0.80 | It lacks `SwapDeviceContextState` | Use DXMT 0.81 |
| Every mod crashes at startup: `Could not load '0Harmony'` | Wine Mono does not find Harmony for BLSE ([#90](https://github.com/BUTR/Bannerlord.BLSE/issues/90), [#113](https://github.com/BUTR/Bannerlord.BLSE/issues/113), [#157](https://github.com/BUTR/Bannerlord.BLSE/issues/157)) | Set `MONO_PATH` to Harmony's `bin` folder |
| `MethodAccessException` when a mod's screen opens | Mono ignores `IgnoresAccessChecksTo`, which UIExtenderEx 3 relies on ([#361](https://github.com/BUTR/Bannerlord.UIExtenderEx/pull/361)) | Turn off its compiled prefabs |
| Loading a save can freeze | Dynamic resolution waits for GPU timers DXMT never completes, also in 0.81 ([found by bottled-bannerlord](https://github.com/allbutgold/bottled-bannerlord)) | Keep dynamic resolution off |
| Crash right after a save has loaded: `An item with the same key has already been added. Key: Mesh_BannerTableauLarge` | The game draws the banners of old battlefields on several threads at once | Do that work on one thread ([how](docs/engine.md#a-crash-of-the-game-that-it-prevents)) |
| Hot at 60 FPS, and a frame limit does not help | The game's limit is a busy loop | Set DXMT's `d3d11.preferredMaxFrameRate` and lift the game's own ([why](docs/heat.md)) |
| Slow loading | The game's code runs on Wine Mono | Start it on the .NET 6 in its own `Microsoft.NETCore.App` folder ([how](docs/engine.md)) |
| Now and then nothing appears after the start, and the game's log ends after four lines | Two threads of the game's engine block each other | End the game and start it again |
| A still picture shakes | SMAA x2 shifts every other frame and the two are not blended | Use SMAA |
| Steam's window stays black or at its loading picture with a Wine you built yourself | Its browser tries to use the graphics card from a process of its own | Start `steamwebhelper.exe` with `--in-process-gpu --disable-gpu --no-sandbox` ([our patch](wine/0002-steam-browser.patch)) |
| Steam and `wineserver` keep a processor core busy | Wine built with clang for both sides reads a yes or no as four bytes instead of one | [Our patch](wine/0003-small-parameters.patch), or GCC for the Windows side ([why](wine/README.md)) |
| Steam does not come back from its first update, and `WINEDEBUG=err+all` shows `nested exception on signal stack` | Wine writes the result of a finished request into memory the program has given back already | [Our patch](wine/0004-late-results.patch) ([why](wine/README.md)) |
| Steam's window has no text | Starting Wine through `nohup` drops `DYLD_*`, and Wine loses FreeType | Start Wine directly |

</details>

## Credits

[Wine](https://www.winehq.org), and [CodeWeavers](https://www.codeweavers.com), who write much of it and publish the source of the version in CrossOver; [GabLeRoux](https://github.com/GabLeRoux/macos-crossover-wine-cloud-builder) and [Unbound](https://github.com/unfresh25/Unbound), whose build recipes showed us the way; the [Sikarugir](https://github.com/Sikarugir-App) builds, on which this app began; [DXMT](https://github.com/3Shain/dxmt), the [BUTR](https://github.com/BUTR) team's modding tools, and [bottled-bannerlord](https://github.com/allbutgold/bottled-bannerlord), which documented the dynamic resolution freeze. What the app downloads, from where and under which licenses, is in [THIRD_PARTY.md](THIRD_PARTY.md).

## License

[Apache License 2.0](LICENSE). The app is free: no paid version, no ads, nothing locked. If you would like to support it, you can do that on [GitHub Sponsors](https://github.com/sponsors/cnrozkn).

BannerlordML is an independent fan project. It is not affiliated with or endorsed by TaleWorlds Entertainment or Valve. Mount & Blade and Bannerlord are trademarks of TaleWorlds Entertainment. You need your own copy of the game.
