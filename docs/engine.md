# The fast engine

Bannerlord's own code is .NET code, and something has to run it. On Windows the Steam edition uses the .NET Framework that is part of Windows. Wine has a replacement for that, Wine Mono, and that is what the game gets on a Mac unless somebody does something about it.

The game also brings a second .NET along: `bin/Win64_Shipping_Client/Microsoft.NETCore.App` is .NET 6, the one its Xbox edition runs on. BannerlordML starts the game on that one. The app calls it the *fast engine*, and Wine Mono the *standard engine*.

## What it gains

Time and memory, not frames. Measured on a MacBook Air M4 with Bannerlord v1.5.7, in a 1280×720 window with light graphics, so that the processor sets the pace. Two runs on each engine in the order fast, standard, standard, fast, with a pause to cool down before every run and nobody using the Mac.

| With 11 mods | Standard (Wine Mono) | Fast (the game's .NET) |
|---|---|---|
| Start to the campaign map, Steam already open | 37 s | 27 s |
| Memory on the campaign map | 6.4 GB | 5.8 GB |
| Campaign map, walking / fast forward | 109 / 110 FPS | 110 / 114 FPS |
| Processor work for one frame of the map (instructions) | 234 million | 200 million |

In a battle of 1000 soldiers the fast engine ran at 121 FPS during the approach and 123 in the melee, the standard one at 120 and 116 (three runs against two). The single runs of the fast one lay between 114 and 129, so take that as no difference. At 1080p with normal graphics, which we have not compared, the graphics chip sets the pace and there should be even less of one.

## How it works

1. `scripts/make-runtime.sh` compiles `Resources/Runtime.c` with Xcode's clang and links it with `scripts/link-runtime.py`. The result is a 60 KB Windows program, `BannerlordML.exe`.
2. `engine.sh launch` puts it next to the game's programs, and compiles `Resources/Runtime.cs` to `BannerlordML.Start.exe` there, with the C# compiler that is part of Wine Mono.
3. `BannerlordML.exe` loads the game's `coreclr.dll` and hands over to `BannerlordML.Start.exe`, which starts `Bannerlord.exe` or BLSE as usual.

`BannerlordML.Start.exe` takes care of three differences between the two editions:

- **What the game thinks it runs on.** On ".NET 6" it loads everything a module refers to from its own folder, where the Steam edition does not have it, and stops at a box that says "Cannot load". So it is told ".NET Framework", which it leaves alone. Harmony is asked first, because it needs the true answer.
- **Which build of a mod is right.** Mods can carry one folder for Steam (`Win64_Shipping_Client`) and one for Xbox (`Gaming.Desktop.x64_Shipping_Client`). If a file exists in both and the Xbox one is not older, the Xbox one is loaded. Harmony, ButterLib and UIExtenderEx have both. Mods with only a Steam folder are loaded from there. When two mods bring the same library, the first copy serves both; a line that starts with `@older` in the log says when that copy is the older one.
- **Crashes.** The game's engine catches them and asks whether to send a report to TaleWorlds. `BannerlordML.Start.exe` writes the reason to the app's log instead and ends the game. If a mod had rewritten one of the methods where it happened, the log names that mod too.

It also prevents one crash of the game itself, see below.

Nothing of the game or of .NET is distributed with this app, and no file of the game is changed.

## When it does not work

- If the game crashes before its main menu, the app starts it once more on the standard engine, with the same mods and the same save. If that gets to the menu, the app remembers these mods and their versions and goes straight to the standard engine until one of them, the game or the app is updated.
- If it crashes later, the crash message offers the standard engine for one start.
- A game that hangs is not noticed. Quit it, and the app offers the standard engine.
- **Performance → Fast engine** turns it off for good.
- Without `coreclr.dll`, or with a Harmony that has no build for it, the standard engine is used.

Saves made on either engine open on the other one.

## A crash of the game that it prevents

Bannerlord v1.5.7 can crash about a second after a campaign has loaded. No mod is involved, all of this is the game's own code:

```
System.ArgumentException: An item with the same key has already been added. Key: Mesh_BannerTableauLarge:…
   at …BannerPersistentTextureCache.OnCreateTexture(…)
   at …BattleWreckageVisual.AddFlagVisual()
   at …BattleWreckagesVisualManager.<OnTick>…
```

The map shows what is left of recent battles, with the banners of both sides. It draws them on several threads at once, and each thread looks whether a banner is in the cache and adds it if it is not. When two of them add the same one, or trip over each other while the cache grows, the game ends. We read the game's code: of the five things the map does on several threads, this is the only one that gets to the banners. The others leave them for later.

It depends on the save. One of ours, with several fresh battlefields near the player, crashed the fast engine in 4 of 6 starts and the standard one in 4 of 11.

The game hands out all work for several threads through one object. `BannerlordML.Start.exe` puts its own in front of it, which does this one piece of work on a single thread and passes everything else on. `@turns` in the log says that it is in place. With it, the same save loaded 12 times out of 12. Battles of 300 soldiers ran as fast as without it (126 to 131 FPS in the melee against 121 to 126, two runs each).

The standard engine starts without `BannerlordML.Start.exe`, so there the crash can still happen. Starting again helps.

## Tried and left out: compiling ahead

.NET compiles each method of the game when it is first used, at every start: 29,000 of them until the campaign is on the screen, 4.7 seconds in all. We noted which ones, and compiled them on idle cores at the next start. The campaign was there after 24 seconds instead of 27. But code then runs through the compiler before the mods have changed it: methods with loops had already swallowed the small ones a mod wanted to replace, and **Continue** did nothing. Leaving those out helped, but the order in which mods and game wake up still changes, which nobody could tell from a broken mod. Three seconds are not worth that.

## Mods we tried

These 17 started and loaded a campaign: Harmony, ButterLib, UIExtenderEx, Mod Configuration Menu, Diplomacy, Better Time, Family Tree, MB Fast Dialogue, Xorberax's Legacy, Take Both Reloaded, Take Both Fixed, Character Development Editor, Improved Garrisons, Heal on Kill, Unblockable Thrust, Realistic Battle Mod, and More Trait Info v1.3.1.1, which crashes the game on Wine Mono. Enable Achievement crashes on both: it was made for an older game.

To compare the two yourself, use the switch under Performance. A warm Mac is a slow Mac: measure in turns, and let it cool down in between. We first measured one engine after the other and saw battles that were 18 % faster, which was only the heat.
