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
  ends at SDR white, then apply grain, vignette, a clamp, the sRGB encode and (in three) a grading LUT.
  All four are replaced (`0x8079C1D0`, `0x511DB9EB`, `0x282EC9D2`, `0xE43C075D`): the vanilla maths are kept verbatim
  and one gain per pixel extends the game's own shoulder so it ends at peak / game brightness
  (Witch Time's method, `runtime/nvn_vk_m4.c` `hdr_stage_text`). Below the shoulder the gain is 1, so
  midtones, grain, vignette and the LUT's hue stay the game's.
- The window image the FXAA pass and the HUD draw into (RGBA8, window size) is upgraded to
  `RGBA16F`. The swapchain becomes HDR10 and RenoDX's proxy decodes the game's codes (sRGB, or 2.2
  with gamma correction) and encodes PQ, with the HUD at UI brightness.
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

Unattended runs use a full copy of `Bayo3_120\` (the runtime refuses junctions in `Bayo3_120_data`,
and saves live there) and the runtime's own hooks: `--shot=<path> --shot_every=600` for PPM
screenshots, and the `script=ms:hexbuttons,...` key in the copy's `Bayo3_120.ini`, which the runtime
reloads while it runs and feeds to player 1 without window focus (timed from video init). Route:
title `A`, main menu Continue `A`, chapter map throw `Y`, Chapter 1 Start `A`, then each cutscene
`+`, wait 3 s, `Up`, `A` (Skip). Verse 1 is lit outdoor gameplay with the HUD.

Hashes: `SNX_NVN_SPV_DUMP=<dir>` saves every translated stage; the CRC32 of a `.spv` is its RenoDX
hash, and the tonemap stages are the `.bin` files whose FNV-1a (`post_stage`) matches. With
`SNX_VK_GPL` left on, `SNX_NVN_PREP_RUN=1` and the `shader_cache\prepared*.bin` files moved aside,
the preparation pass dumps every stage of the game in about a minute, with no need to reach a scene.
