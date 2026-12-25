# Need for Speed Most Wanted 2005 (SpeedBreaker)

RenoDX HDR for the Xbox 360 game under the [SpeedBreaker](https://github.com/SpeedBreakerProject/speedbreaker) static
recompilation, written against 0.2.8 (own Vulkan renderer).

## Requirements

- ReShade 6.9 (Vulkan layer) with a `ReShade.ini` next to `SpeedBreaker.exe`, and `renodx-nfsmw.addon64` there too.
- SpeedBreaker settings: `hdr = false` (its HDR stretches the finished SDR picture) and `internal_resolution` above 1x
  (`"2x"` or `"3x"`). At 1x the picture stays SDR.
- Keep `scaling = "bicubic"`: the FSR path has not been adapted.

## How it works

The game has no tone mapper. Its shaders write display codes with no upper limit and the final combine is linear, so the
light above white is lost only because the scene is stored in 8 bits. The add-on:

1. makes the host-resolution scene target RGBA16F and clamps shader outputs to 0..8 (alpha 0..1);
2. lets SpeedBreaker's resolve store codes above 0.5 on a dithered logarithm (1.0 = 185/255, top about 4.1), in the
   host-resolution copy only. The 1x copy that drives bloom and exposure stays as in the original;
3. decodes that wherever a game shader or the present pass reads a scene-sized picture;
4. rolls light above SDR white off to the display peak in the HDR10 proxy. Everything up to white is untouched.

`spirv_patch.hpp` finds the shaders by the names left in their SPIR-V and edits them as they are created, so there are no
shader hashes to recapture after an update. `ReShade.log` should have one "first ... shader patched" line each for the
game pixel, resolve and present shaders, and one "scene target" line.

## Look

The defaults are neutral: no added saturation or contrast, blacks and midtones as in the original, only the light above
white changes. Contrast and Flare are there to adjust by taste (Flare 0 = off).

## Checked

2026-12-25, SpeedBreaker 0.2.8 beta 11, first career race, 3x, paper 200, one parked scene:

| | p99.9 | max |
|---|---|---|
| Vanilla | 198 | 198 |
| Peak 600 | 525 | 595 |
| Peak 2300 | 963 | 1995 |

Midtones are within 1.5 % of Vanilla (median). About 0.9 % of the picture was above white, at a median of 3x white. Not
checked: garage, pursuits, split screen, long sessions, frame rate, and sky or smoke at 2300.

## Known limits

- The HUD is drawn into the same picture as the scene, so it follows Game Brightness and has no level of its own.
- The blurred part of depth-of-field shots goes through a half-size copy and stays SDR.
- Movies and menus are SDR at game brightness.

## Build and check

- Target: `nfsmw` (`renodx-nfsmw.addon64`).
- `RENODX_NFSMW_LIVE=<file>` applies `Key=value` lines (for example `ToneMapPeakNits=2300`) while the game runs.
- Unattended route on a new profile (put `portable.txt` next to a copy of the exe so its data stays there):
  `NFSMW_INPUT_SCRIPT="8-26/2:START,30-130/4:DOWN,31-131/4:A,32.5-132.5/4:START,145:A"` reaches the first race.
  Set `NFSMW_WHATS_NEW=0` too: the window after an update swallows the script.
