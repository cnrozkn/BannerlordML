# Changelog

This project follows [Semantic Versioning](https://semver.org). Dates are year-month-day.

## 0.11.0 (2026-12-28)

- The app updates itself. When a new version is out, press **Update** on the start page: it downloads the new version, checks it, takes its place and opens again. That takes a few seconds, and the earlier version goes to the Trash
- It only accepts a complete, unchanged app with the same developer signature as its own, in the version GitHub announced
- The setup page says when a new version is out too. What stops a setup may be fixed in it
- **Check for Updates…** in the app's menu

A copy you built yourself, or one that still runs from the disk image, shows the download page as before.

## 0.10.3 (2026-12-28)

- A disk that is too full no longer looks like a download that is running. Steam only counts what is empty right now, while macOS also counts files it would clear later, so Steam could refuse although the app saw room enough. Setup now checks both before it begins
- If Steam stops for want of space, the app says so within half a minute, with the numbers. Once there is room the download goes on by itself. Until now it stayed stopped, even after **Restart the download**

## 0.10.2 (2026-12-28)

- Mods in `.rar` archives: tried with archives of the old and the new format, and they install. If one cannot be opened, the app now says what to do: unpack it with another app and drop the folder on the window
- A single part of a split `.rar` is refused. It could have installed a mod with most of its files missing
- **Settings → About** has a link to support the project. The app stays free, and nothing in it is locked

## 0.10.1 (2026-12-28)

- Setup no longer gets stuck at **Opening Steam**. Steam updates itself before you can sign in, and sometimes it did not come back from that: in three of eight first starts on GitHub's Apple silicon Macs. The cause we found is a crash in Wine, and [a fourth patch of ours](wine/README.md) prevents it. It could end any Windows program, not just Steam
- Should Steam still not come back, the app notices and starts it again after about a minute
- Says why macOS asks whether BannerlordML may find devices on your network: Steam looks for your other devices. The game does not need that, and you can decline

If the game is installed already, the start page offers **A newer game environment** after this update. The game, mods and saves stay as they are.

All this came up when we ran the setup on GitHub's Macs with macOS 15 and 26, up to Steam's sign-in window. That is now done after every change to the game environment.

## 0.10.0 (2026-12-27)

- A Wine of our own. Until now setup downloaded one from another project, whose changes to Wine are not published in full and which we could not pass on. This one is built from the source code CodeWeavers publishes, with three patches of ours, and anybody can build it again. [What the patches do](wine/README.md)
- Setup downloads less: 87 MB for Wine instead of 242
- If a new game environment does not run on a Mac, the app puts the previous one back, with its registry, and says so

After the update, the start page offers **A newer game environment**. Take it when you have a few minutes. The game, mods and saves stay as they are, and frame rates are the same: we compared both.

## 0.9.1 (2026-12-27)

- Prevents a crash of the game right after a campaign has loaded, when there are fresh battlefields near you. It is a bug of Bannerlord 1.5.7 itself; with one of our saves it hit more than half of the starts. [What happens there](docs/engine.md#a-crash-of-the-game-that-it-prevents)

## 0.9.0 (2026-12-27)

First public version.

- One-button setup: Wine, graphics layer, Steam, the game and mod support. After the Steam sign-in the download starts by itself, out of sight
- Mod manager with load order, warnings, profiles, archive install and crash summaries
- Save backups before every start
- Continue: from the app straight into a campaign
- Graphics presets worked out from the Mac's chip, memory and display, in place before the first start
- Fast engine: the game runs on the .NET it brings along instead of Wine Mono. Faster loading and less memory; back to Wine Mono by itself when it crashes at startup
- Translates mods into the language of the game with macOS's own translator, offline, in the game's own words
- Crashes on the fast engine end the game at once, without the question whether to send a report, and name the mod that had rewritten the code involved
- A start that freezes right at the beginning, which the game does about once in thirty times, is noticed and repeated
- Sharper on Retina displays, with Apple's MetalFX
- Plays without the internet: Steam starts offline by itself, and a lost connection no longer means waiting for ever
- Holds the frame rate through macOS instead of the game's busy loop: about half the processor power at 60 FPS on the map. With mods, the game also slows down behind other programs
- Steam without its browser during a game: 2.3 GB more memory for it
- Skips the opening video, 16 seconds at every start
- Settings for Macs with little memory, and a hint when it ran short while playing
- Frame rate of the last session, on the map and in battles, with one suggested change when it was slow and a comparison with before
- Says when a newer version of the app is out
- Removes the game again and keeps saves and profiles
- Finds the mod that crashes the game at startup, by starting it with fewer and fewer mods
- Goes back to the version of a Workshop mod that worked, after Steam has replaced it
- Asks before removing a mod that saves use
- Holds the game at its version until you ask for the update, which Steam then installs out of sight
- Chronicle: gold, troops and fiefs of a campaign day by day, also as a picture
- Steam Workshop: search in the app, add and remove mods without opening Steam, with the mods they need and a warning for mods made for an older game
- Nexus Mods: search in the app, install straight from the Downloads folder, and updates for mods installed by hand
- Mod lists to share, as a file or as text
- Banners in the clan's own colors, and gold, troops and fiefs for every save
- Cheat keys: a switch for the game's own, with the ones macOS does not take
- Download speed and time left during setup, with the percentage in the Dock
- Game updates: seen before a start, with a list of mods to watch afterwards
- Help page with checks, repair and a report to paste into an issue
- 13 languages
