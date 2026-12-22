# RenoDX: Bayonetta 3 (B3-Express recomp)

Experimental HDR mod for [B3-Express](https://github.com/LuvAbyss/B3-Express), the ScarletNX static
recompilation of Bayonetta 3 v1.2.0 with an NVN renderer on Vulkan (tested on 0.5.0,
`Bayo3_120\Bayo3_120.exe`). The recomp has no HDR output of its own.

## How it works

- The game renders its scene to `R11G11B10F`. With `upscaler` 1 or 2, FSR 3.1 or DLSS resolve that
  HDR scene in place before the bloom (DLSS is created with its HDR flag and auto exposure), so the
  upscaler does not clip.
- Four tonemap stages (the ones B3-Express's `film_grain` option finds, `gpu/vk/nvn_res.c`
  `post_stage`) put each channel through a toe, a straight part and an exponential shoulder that
  ends at SDR white, multiply grain and vignette, clamp, encode sRGB and, in three of them, apply a
  grading LUT. They are replaced: the vanilla maths stay in place, and `tonemap.hlsli` feeds the
  pre-curve scene (untonemapped), the curve's own output (neutral SDR) and the vanilla result
  (graded SDR) to RenoDX's `ToneMapPass`.
- Their output and the window image the HUD is drawn on (RGBA8 at the window's size) are upgraded
  to `RGBA16F`. The recomp blits the window image to the swapchain; RenoDX makes the swapchain HDR10
  and its proxy pass encodes PQ (UI at UI brightness, the scene at game brightness).

## Requirements

- `SNX_VK_GPL=0` in the environment. With Vulkan graphics pipeline libraries on, ReShade sees no
  shader code and nothing is replaced.
- ReShade 6.x with add-on support as a Vulkan layer, with `Bayo3_120.exe` in `ReShadeApps.ini`.
- With `upscaler=0`, set `fsr=0`: FSR 1 runs after the tonemap on an 8-bit image.
- Frame generation (`frame_generation` above 0, Streamline) is untested with this mod.

## Settings

- Peak, game and UI brightness are the usual RenoDX settings (`[renodx-preset1]` in `ReShade.ini`).
- **Recommended** (Options) restores the recommended look. It only touches grading keys.
- **Tone Mapper: Vanilla** keeps the game's curve, grain, vignette and LUT at SDR range.
  **Preset Off** also resets grading. **Output Mode: SDR** holds the peak at game brightness for a
  quick A/B (the swapchain stays HDR10).

## Build and verify

```powershell
cmake --preset clang-x64
cmake --build --preset clang-x64-debug --target bayonetta3
```

1. Copy `build\Debug\renodx-bayonetta3.addon64` beside `Bayo3_120.exe`.
2. Start the game with `SNX_VK_GPL=0`.
3. `ReShade.log` should register the add-on and log `replacing` for each tonemap hash.

## Recapturing hashes after a recomp update

Hashes are CRC32s of B3-Express's translated SPIR-V. A runtime update that changes its shader
translator, or a different scale mode (`resolution`, `upscaler`, `upscaler_mode`), can change them.
With DevKit, the tonemap stages are the draws that read the scene's `R11G11B10F` colour (and bloom)
and write the RGBA8 image that is later stretched to the window, just before the HUD.

## Automation

Not verified yet.
