# Steam Workshop

How the app finds, adds and removes Workshop mods without showing Steam's window.

## Finding

- The search goes to the public results page on `steamcommunity.com`, without an account. Only the mods' numbers and how many there are come from it (`Workshop.results`).
- Names, pictures, sizes and version tags come from Steam's documented service `ISteamRemoteStorage/GetPublishedFileDetails`, which needs no key.
- **What is sent:** the search words, the order and the page. Nothing is sent until somebody opens *Find mods*.
- If the results page ever changes, the list says that the Workshop did not answer and offers to open it in Steam. The test `realSearch` (`BANNERLORD_LIVE=1 swift test`) finds out.

## Adding and removing

Before a mod is added, `engine.sh workshop needs ID` asks Steam which mods it requires, and what those require. The ones that are not installed are added first. Steam's web pages would know too, but they turn away whoever asks often.

Only Steam can change a subscription. `engine.sh workshop add|remove ID`:

1. opens Steam silently if it is closed. It shows itself only when somebody has to sign in.
2. compiles `Resources/Workshop.cs` once, with the C# compiler that is part of Wine Mono and the `Steamworks.NET.dll` that comes with the game. Neither is distributed with this app. It is compiled again when the source or the game's library changes.
3. runs it. It asks Steam and quits after about a second. During that second Steam believes the game is open.

Steam downloads or deletes the files on its own. What is on its way is noted in `arriving.json`, so it goes on after a restart; once the mod's folder is there, the mod is turned on in the profile it was added from. A minute after the last change the app closes Steam again if it had opened it (`engine.sh rest`), but not while Steam is downloading or updating anything.

`Workshop.cs` must not call `SteamAPI.RunCallbacks`: it wakes Steam's network code, which fails under Wine, writes a crash report and holds the program for 12 seconds. It asks for its answer with `IsAPICallCompleted` instead.

## Going back

After a session that reached the menu and was quit normally (the game notes `safely_exited`), the app copies the Workshop mods it was played with into `mod-history` (`ModHistory`). On APFS a copy takes no room until Steam replaces the original. The newest three versions of a mod are kept, and none once the mod is removed; mods over 2 GB are only watched. Going back puts the kept copy into the game's `Modules` folder, which the game prefers over the Workshop, so Steam cannot touch it.

To try it without clicking: `BannerlordML -goBack MODULE_ID`, `BannerlordML -addMod ID` and `BannerlordML -dropMod ID`.
