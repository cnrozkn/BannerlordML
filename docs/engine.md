# The fast engine

Bannerlord's own code is .NET code, and something has to run it. On Windows the Steam edition uses the .NET Framework that is part of Windows. Wine has a replacement for that, Wine Mono, and that is what the game gets on a Mac unless somebody does something about it.

The game also brings a second .NET along: `bin/Win64_Shipping_Client/Microsoft.NETCore.App` is .NET 6, the one its Xbox edition runs on. BannerlordML starts the game on that one. The app calls it the *fast engine*, and Wine Mono the *standard engine*.

## What it gains

Measured on a MacBook Air M4 with Bannerlord v1.5.7, in a 1280×720 window with light graphics, so that the processor sets the pace. The more the graphics chip has to do, the smaller the difference.

| | Wine Mono | The game's .NET |
|---|---|---|
| Start to the main menu, 4 mods | 22.7 s | 15.9 s |
| Start to the campaign map, 11 mods | 38 s | 28 s |
| Campaign map, 11 mods, paused / walking / fast forward | 91 / 82 / 85 FPS | 102 / 96 / 102 FPS |
| Battle, 500 soldiers: approach / melee | 190 / 165 FPS | 221 / 196 FPS |
| Battle, 1000 soldiers: approach / melee | 93 / 97 FPS | 109 / 106 FPS |
| Memory on the campaign map, 11 mods | 6.4 GB | 5.8 GB |

Without mods the campaign map ran at the same speed on both.

## How it works

1. `scripts/make-runtime.sh` compiles `Resources/Runtime.c` with Xcode's clang and links it with `scripts/link-runtime.py`. The result is a 60 KB Windows program, `BannerlordML.exe`.
2. `engine.sh launch` puts it next to the game's programs, and compiles `Resources/Runtime.cs` to `BannerlordML.Start.exe` there, with the C# compiler that is part of Wine Mono.
3. `BannerlordML.exe` loads the game's `coreclr.dll` and hands over to `BannerlordML.Start.exe`, which starts `Bannerlord.exe` or BLSE as usual.

`BannerlordML.Start.exe` takes care of three differences between the two editions:

- **What the game thinks it runs on.** On ".NET 6" it loads everything a module refers to from its own folder, where the Steam edition does not have it, and stops at a box that says "Cannot load". So it is told ".NET Framework", which it leaves alone. Harmony is asked first, because it needs the true answer.
- **Which build of a mod is right.** Mods can carry one folder for Steam (`Win64_Shipping_Client`) and one for Xbox (`Gaming.Desktop.x64_Shipping_Client`). If a file exists in both, the Xbox one is loaded. Harmony, ButterLib and UIExtenderEx have both. Mods with only a Steam folder are loaded from there.
- **Crashes.** The game's engine catches them and asks whether to send a report to TaleWorlds. `BannerlordML.Start.exe` writes the reason to the app's log instead, with the mods that had changed the methods involved, and ends the game.

Nothing of the game or of .NET is distributed with this app, and no file of the game is changed.

## When it does not work

- If the game crashes before its main menu, the app starts it once more on the standard engine. If that works, it remembers these mods and their versions and goes straight to the standard engine until one of them changes.
- If it crashes later, the crash message offers the standard engine.
- **Performance → Fast engine** turns it off for good.
- Without `coreclr.dll`, or with a Harmony that has no build for it, the standard engine is used.

Saves made on either engine open on the other one.

## Mods we tried

These 17 started and loaded a campaign: Harmony, ButterLib, UIExtenderEx, Mod Configuration Menu, Diplomacy, Better Time, Family Tree, MB Fast Dialogue, Xorberax's Legacy, Take Both Reloaded, Take Both Fixed, Character Development Editor, Improved Garrisons, Heal on Kill, Unblockable Thrust, Realistic Battle Mod, and More Trait Info v1.3.1.1, which crashes the game on Wine Mono. Enable Achievement crashes on both: it was made for an older game.

To compare the two yourself: `OWN_RUNTIME=1` or `0` for `engine.sh launch`, or the switch under Performance.
