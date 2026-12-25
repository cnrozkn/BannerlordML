# Retina displays

A display with 2940×1912 pixels tells the game it has 1470×956. macOS then doubles the picture, which makes it soft. Three ways to do better, measured on the campaign map at 60 frames a second, on a MacBook Air M4 (10 graphics cores):

| | Graphics chip | Picture |
|---|---|---|
| macOS doubles it | 3.2 W | soft |
| MetalFX doubles it | 3.3 to 4.3 W | landscape clearly sharper, text a little |
| The game draws every pixel, landscape at half the size | 11.1 W | text perfectly sharp |

So the app uses MetalFX (DXMT's `DXMT_METALFX_SPATIAL_SWAPCHAIN`). At full load it took 1.6 ms from each frame: 83 FPS instead of 95. The app works out what that means for your chip and display, from this one measurement and the number of graphics cores. Above 2 ms it leaves MetalFX off, for example on an M1, or on an M4 with a 4K display: there a battle of 300 soldiers fell from 59 to 56 FPS once the Mac was warm. You can switch it in **Performance**.

We measured this on a 1080p display, in a window with the same number of pixels and in full screen. It has not been seen on a real Retina display yet.

## Why not DLSS

The game supports NVIDIA's DLSS, and DXMT can turn that into MetalFX. It works after one repair: DXMT wants the size of the picture with every frame, and Bannerlord never sends it, so the landscape stays black. (NVIDIA's library then uses the size from the start.) At 1080p, DLSS "Quality" and the game's own scaling at 70 % took the same 3.7 W, and the game's own scaling looked sharper. The game also has to believe it runs on an NVIDIA card. And one of about fifteen starts with it crashed while loading, which none of more than a hundred others did. So the app leaves it alone.
