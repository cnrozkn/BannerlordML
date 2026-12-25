# Heat and battery

A MacBook Air has no fan. Once it is warm it slows its processor down, and the game with it: the same battle that ran at 120 FPS on our cool M4 ran at 40 to 80 after an hour of tests. So every watt the game does not waste is worth frames later on, and battery all the time.

## The frame limit

The game has a frame limit of its own. It keeps to it by turning in circles until it is time for the next frame, on its main thread and on the one that draws. That costs as much as drawing without any limit.

Processor power of the game on the campaign map, paused, on a MacBook Air M4 that was cool, in a 1280×720 window:

| | Frames shown | Processor | Main thread busy |
|---|---|---|---|
| No limit | 111 | 7.2 W | |
| The game's limit, 60 | 60 | 7.9 W | 95 % |
| macOS holds 60 | 60 | 4.2 W | 20 % |
| macOS holds 30 | 30 | 2.0 W | |

In a battle of 300 soldiers, also at 60 frames, it was 7.6 W with the game's limit and 3.7 W with macOS holding it (game, macOS, game, each time after a pause to cool down).

So the app lets macOS hold the frame rate. `engine.sh` sets DXMT's `d3d11.preferredMaxFrameRate`, which has Metal show each frame at its time, and lifts the game's own limit to 240, where it never gets to wait. When the game ends, the number you chose goes back into the game's settings. While it runs, its options therefore say 240. A lower number chosen there works as usual and is kept.

A display can only show whole steps: 60, 30 or 20 on one with 60 Hz. The app offers only those. For any other limit, set inside the game, the game's own limiter stays in charge (`GameSettings.pace`).

## Behind other programs

While another program is in front, the game draws 30 frames a second. That took 1.8 W instead of 7.9. It goes back to full speed within half a second of coming to the front. This needs mods to be on, because it uses Harmony, and the [fast engine](engine.md).

## A long session

Half the processor power does not keep a MacBook Air cool for ever. In a real session of an hour and a half (1080p display, 85 % resolution, 11 mods, limit 60), battles started at 59 FPS and averaged 49 once the Mac was warm; the map fell from 58 to between 35 and 45. After three minutes behind another window the map was back at 60, and two minutes later at 45. So this is heat, not mods or memory. Whoever plays on such a Mac and minds it can try a lower resolution scale or 30 frames; we have not measured yet how much each of them helps over an hour.

## Measuring it yourself

`proc_pid_rusage` with `RUSAGE_INFO_V6` counts the energy a process takes from the processor. Compare only at the same temperature: a warm Mac runs its processor slower and more economically, and the numbers turn around. The graphics chip is not in them.
