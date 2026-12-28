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
- The stages are replaced as shader modules: the add-on hooks `vkCreateShaderModule` and swaps a stage
  whose SPIR-V CRC32 matches, so B3-Express keeps its pipeline libraries and its shader preparation
  (no stutter). The FXAA stage (`0x38ED1583`) is replaced too.
- The window texture (FXAA's output, which the menus and HUD then blend over and which is blitted to
  the swapchain) becomes `RGBA16 UNORM`, keeping the 8-bit target's clamp that the menu blends rely on
  (their reverse-subtract draws broke in float). FXAA writes the colour scaled to a maximum of 1 and
  the light above 1 in alpha, which no later draw writes; the swapchain proxy (HDR10) restores it
  only where FXAA's marker block is present, fading it as an overlay dims the pixel. The window
  texture size is the guest window (1600x900) times the `resolution` option, whatever the display.
- Settings reach the replaced stages live: the add-on widens the guest pipeline layout's 32-byte push
  constant range by `ShaderInjectData` (`shared.h`) and pushes it after every guest push
  (`include/injection_members.glsl`).

## Requirements

- B3-Express 0.5.0 with its defaults for `SNX_VK_GPL` (pipeline libraries on).
- ReShade 6.x with add-on support as a Vulkan layer and a `ReShade.ini` beside `Bayo3_120.exe`.
- After installing or updating the add-on, delete `shader_cache\prepared*.bin` and
  `shader_cache\prepared.txt` once: the widened layout changes every pipeline, so the game should
  prepare its shaders again (its progress bar) instead of compiling them during play.
- With `upscaler=0`, set `fsr=0`: FSR 1 runs after the tonemap on an 8-bit image (untested).
- Frame generation (`frame_generation` above 0, Streamline) is untested with this mod.

## Settings

All settings apply live.

- Peak, game and UI brightness are the usual RenoDX settings (`[renodx-preset1]` in `ReShade.ini`).
- **Color Grading** (Exposure, Highlights, Shadows, Contrast, Saturation, Highlight Saturation,
  Blowout, Flare) grades the scene in the FXAA stage, before the HUD and menus draw, with RenoDX's
  `ApplyUserColorGrading` (GLSL port in `include/renodx.glsl`). At their defaults the picture is the
  game's own. **Recommended** returns to that look; **Reset All** resets everything.
- **Tone Mapper: Vanilla** keeps the game's SDR curve (Preset Off sets it). **Output Mode: SDR**
  holds the peak at game brightness for a quick A/B (the swapchain stays HDR10).

## Build and verify

```powershell
cmake --preset clang-x64
cmake --build --preset clang-x64-debug --target bayonetta3
```

1. Copy `build\Debug\renodx-bayonetta3.addon64` beside `Bayo3_120.exe`.
2. `ReShade.log` should log `guest pipeline layout ... carries the settings` and `stage 0x... replaced
   as a module` for the four tonemaps and FXAA.
## Recapturing hashes after a recomp update

Hashes are CRC32s of B3-Express's translated SPIR-V. A runtime update that changes its shader
translator can change them. Scale modes do not: a full preparation dump with `--resolution=1 --upscaler=0 --fsr=0` gave the same four tonemap CRCs as 2.4x with DLSS.
With DevKit, the tonemap stages are the draws that read the scene's `R11G11B10F` colour (and bloom)
and write the RGBA8 image that is later stretched to the window, just before the HUD.

## Automation

Unattended runs use a full copy of `Bayo3_120\` (the runtime refuses junctions in `Bayo3_120_data`,
and saves live there) and the runtime's own hooks: `--shot=<path> --shot_every=600` for PPM
screenshots, and the `script=ms:hexbuttons,...` key in the copy's `Bayo3_120.ini`, which the runtime
reloads while it runs and feeds to player 1 without window focus (timed from video init); clear it before each run, or the previous run's presses replay. Route:
title `A`, main menu Continue `A`, chapter map throw `Y`, Chapter 1 Start `A`, then each cutscene
`+`, wait 3 s, then the stick down to Skip and `A` (the D-pad and single presses are unreliable in the pause menu). Verse 1 is lit outdoor gameplay with the HUD.

Hashes: `SNX_NVN_SPV_DUMP=<dir>` saves every translated stage; the CRC32 of a `.spv` is its RenoDX
hash, and the tonemap stages are the `.bin` files whose FNV-1a (`post_stage`) matches. With
`SNX_VK_GPL` left on, `SNX_NVN_PREP_RUN=1` and the `shader_cache\prepared*.bin` files moved aside,
the preparation pass dumps every stage of the game in about a minute, with no need to reach a scene.
