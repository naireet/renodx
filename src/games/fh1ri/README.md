# Forza Horizon (ReImagined static recomp)

RenoDX HDR for [ForzaHorizon1-ReImagined](https://github.com/FH1-ReImagined/ForzaHorizon1-ReImagined)
**0.5.0** (Vulkan, xenos plugin). Works at any output resolution, render scale and upscaler, except where
[Known limits](#known-limits) says so.

## How it works

The recomp's own HDR expands the game's tone-mapped SDR picture. This add-on takes the light above
SDR white from before the game's tone map instead.

1. **Composites** (`composite_tail.frag.vk.glsl`): the game's `BloomTonemap` pass, with one shader per
   combination of motion blur, depth of field, vignette and photo mode. All of them do scene² + bloom² ×
   exposure → Hable → colour grading LUT → matrix → `sqrt`, clipping at SDR white. The add-on doesn't
   replace them: it adds code to the end of the game's own shader when the recomp creates it
   (`utils/xenos_spirv.hpp`). Above half of SDR white the Hable curve continues along its tangent, and the
   graded colour is scaled by extended / vanilla. The shaders are recognised by what their microcode does
   (`guest_shaders.h`), because the recomp's translation changes with the render scale.
2. **Encoding** (`encoding.hlsli`): the frame stays 10-bit UNORM from there to the presenter (DLSS
   runs after the tone map, before the HUD). Codes up to 0.8 are the game's own; the range above holds
   log2 steps up to 12× SDR white. FM4's add-on scales the whole range instead, which needs a marker
   in alpha; DLSS drops alpha, so here the add-on tracks per frame whether the scene is encoded.
3. **Swap gamma** (`swap_gamma_0x0D4A3B76`) and **HUD mask** (`hud_mask_0xE604A6D1`), the recomp's
   host compute passes: the first is replaced on frames that show an encoded scene. The second splits the
   picture into scene and SDR graphics. The recomp's own mask is all or nothing, so an element fading in over a
   bright sky turned several times darker at once; here such pixels stay scene and get a blend of both.
   Which frames show the scene (`frame_tracker.hpp`) follows from the order of the passes: movies and
   full-screen pictures drawn over a composited scene are SDR graphics. Encoding is a latch, so the picture
   doesn't alternate between HDR and SDR while the recomp holds back frames to build pipelines.
4. **HDR output** (`hdr_output_0x4EFBC028`): decodes the scene, applies the grading sliders and rolls
   off to Peak Brightness. The HUD and host menus stay SDR at UI Brightness. The presenter's 8-bit
   stand-in image is upgraded to RGBA16F so the 10-bit codes reach it.

## Requirements

- `present_hdr = true` in `forza.toml` (launcher: Settings > Graphics > HDR), Windows HDR on, Vulkan.
  The other `present_hdr_*` keys no longer matter: Peak / Game / UI Brightness do.
- ReShade 6.9 through the global Vulkan layer (a `ReShade.ini` next to `forza.exe`).

## DLSS Frame Generation

Optional, and not part of this add-on alone: it needs patched `rexruntime.dll` and `rexgpu-xenos.dll` (SDK
`a3d8a64a`, NVIDIA Streamline 2.14.16). `frame-generation.ini` next to `forza.exe` has `Enabled` and `FrameCap`, the
limit of the real frames. F10 on its own switches it.

- The recomp encodes the finished scRGB picture as HDR10 after this add-on's HDR output pass and hands that to
  Streamline, together with the frame without its HUD. That one comes from a second swap gamma pass with its own hash
  (`0xB3AF0CAA`), which the add-on replaces like the first. The look is the same with frame generation on and off.
- Short messages at the top right tell when it starts, is switched, or doesn't work although it should. ReShade draws
  them after frame generation, alike on real and generated frames. A permanent status line is an option.
- ReShade effects are switched off while it is loaded, since they would run on real and generated frames apart.

## Look

The defaults are neutral: up to about half of SDR white the picture is the game's own grade, with no added
saturation and no raised blacks; only the clipped highlights change. Contrast and Flare (deeper
shadows) are there to taste.

## Known limits

- **Plain SDR at UI Brightness:** 1080p output with an upscaler or a separate anti-aliasing method (the
  recomp skips its HUD mask there, since its copy of the frame has another size), FXAA, and the watermarked
  depth of field and vignette composite. The add-on goes by which passes run, not by the settings, so the
  first few frames after a live change can be wrong, and HDR starts about 30 frames after the first HUD.
- Light grey HUD elements over a sky brighter than SDR white take on some of its brightness.
- The size of the display doesn't matter: the output resolution is the recomp's setting.
- After a live resolution switch the shadow directly under the car can show black stripes for a while. They are
  there with the add-on's look off too; not checked without the add-on.
- The brightest value the encoding holds is about 15x Game Brightness (1770 nits at 200 / peak 2300).
- The recomp's calibration patterns and SDR / HDR compare split are gone.

## Finding the shaders again

The composites' fingerprints change only if the recomp changes how it translates arithmetic. If they stop
being found (`renodx-dev` log line "composites edited 0"):

1. Dump the translations with `--dump_shaders=<dir>`, or offline with FM4's `tools/translate.cpp` built against
   the recomp's SDK. The microcode hashes in the file names stay the same: `5F479FC40AE93B66` base,
   `1C1BE0F19C0026A9` vignette, `FCC1E477D4363AF8` blur, `614588022744BF6B` blur and vignette,
   `9AAEF9B81D19D203` depth of field, `C786F39CB12D40FE` depth of field and vignette, `BE68941FE000AD11` photo
   mode, `54EC858F9FD8B3B8` photo mode and vignette, `31511D87CC0C94B9` movie decode. Of the game's own pixel
   shaders, only the composites read a 3D texture at fetch slot 7.
2. Host passes, offline: look for `HdrOutputConstants` in `rexruntime.dll` and `HdrHudMaskConstants` in
   `rexgpu-xenos.dll`. They get the size as a push constant, so their hashes don't depend on it.

## Automation

With a `renodx-dev` folder next to the exe, the log gets a line whenever the way frames are made up changes, with
the pixel shaders between the last composite and the HUD, and pass counts every 600 frames.

`FORZA_AUTOPRESS_FIFO=<file>` makes the game tail a plain file of `INPUT[:seconds]` lines (`START`,
`A`, `RT:8`). Title → `START`, `A`, `A` → free roam. Point `--user_data_root` at a copy of the saves. `CVAR:fh1_graphics_request=<n> <width> <height> 1 <mode>`
(new `n` each time; `quality`, `dlss`, `dlaa`) switches resolution and DLSS mode live. Checked in the game this way:
4K Quality, 1440p Performance and 4K DLAA in HDR, 1080p Quality and DLAA in SDR.
