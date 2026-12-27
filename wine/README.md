# The Wine this app brings along

`scripts/build-wine.sh` builds it from source code, with the patches in this folder. It is Wine 11.0 in the form CodeWeavers publishes with CrossOver 26.3.0. It is not CrossOver, and CodeWeavers neither made nor supports it: please report problems here, not to them or to WineHQ.

## The patches

| Patch | What happens without it |
|---|---|
| `0001-use-the-real-user-name` | Everybody's Windows user is called "crossover". The game keeps its saves in the user's folder, so all saves would seem gone after the change to this Wine. |
| `0002-steam-browser` | Steam's window stops at its loading picture. |
| `0003-small-parameters` | Steam keeps one processor core busy for as long as it runs. |

The patches are under Wine's own licence, LGPL 2.1 or later.

The third one is about two compilers that disagree. A Windows program that passes a yes or no to the system sets one byte, and the three bytes next to it can hold anything. Apple's compiler expects them to be zero and looks at all four. `GetLogicalDrives` asked for "the next entry" and was understood as "start again", for ever. The patch makes every system call with such a parameter look at the part that counts. The list comes from the compiler itself: the calls whose parameters it marks `zeroext` or `signext`.

## What is in the package

| Part | Version | Licence |
|---|---|---|
| Wine, with CodeWeavers' and our changes | 11.0 | LGPL 2.1 or later |
| GnuTLS, with libtasn1 and libunistring | 3.8.13 | LGPL 2.1 or later |
| Nettle and GMP, inside the GnuTLS library | 3.10.2, 6.3.0 | LGPL 3 or later, or GPL 2 or later |
| FreeType | 2.15.0 | FreeType License |
| SDL | 2.32.10 | zlib |

It has no video codecs, no Vulkan library and nothing from Apple's Game Porting Toolkit. The app adds two parts it downloads from their own projects: [DXMT](https://github.com/3Shain/dxmt), which draws the game through Metal, and [Wine Mono](https://gitlab.winehq.org/mono/wine-mono), Wine's own .NET.

The complete source code is in the file `BannerlordML-wine-…-source.tar` next to the package: every archive as we downloaded it, the patches and the script.

Package 1 only runs on macOS 27. It was built with an Xcode that knows `pipe2`, a function no older macOS has, and Wine used it. No version of the app has downloaded it. The script now checks for such functions.
