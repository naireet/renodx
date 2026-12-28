# Forza Motorsport 4 (PC static recomp)

RenoDX HDR for [i2kiselev/fm4-static-recomp](https://github.com/i2kiselev/fm4-static-recomp)
**0.4.0** (ShiftGlue SDK `910f900c`, Vulkan), at any resolution scale (see
[After a recomp update](#after-a-recomp-update)).

## How it works

The recomp keeps the frame in 10-bit UNORM from the game's composite to the presenter: the 360
front buffer (`k_2_10_10_10`) is resolved through guest memory, gamma-ramped into the guest output
(`A2B10G10R10`), upscaled (DLSS/FSR) and painted. No float format survives that path, so resource
upgrades alone can't carry HDR. Instead:

1. **Composites**: the game's last scene pass, one shader for races and two with depth of field (paint
   showroom, pre-race fly-by). All of them do scene² + bloom² × exposure → Hable → 3D LUT → matrix →
   `sqrt`, clipping at SDR white. The add-on edits the recomp's own SPIR-V when the shader is created and
   runs `composite_tail.frag.vk.glsl` at its end: the curve is kept, and light is added on top of it from
   half of the track's white point, slowly at first. The tracks' shoulders are strong (`filmicTone` in the
   disc's `Media\tracks\*\TrackSettings.xml`): sunlit asphalt at half the white point already shows at 90 %
   of SDR white, so continuing the curve's middle slope, as the first 0.4.0 version did, made it glare.
2. **Encoding** (`encoding.hlsli`): codes up to 0.8 are the game's own; the range above holds log2 steps
   up to 16× SDR white. The pixel's alpha is set to 1/3 as a marker (`marker.hlsli`).
3. **Swap gamma** (`swap_gamma_0x0D4A3B76`) and **HUD mask** (`hud_mask_0xE604A6D1`), the recomp's host
   compute passes. The mask separates the HUD from the scene, and also counts pixels without the marker
   as HUD, so a composite that isn't replaced shows as plain SDR. Frames without a HUD (fly-bys) get no
   mask pass, and the swap gamma pass can't see the marker (the front buffer is read without alpha):
   the add-on tracks whether a composite was drawn in the frame and replaces the pass only then.
4. **HDR output** (`hdr_output_0x13CD997B`, the recomp's own scRGB presenter pass, which vanilla uses to
   inverse-tone-map SDR): decodes the scene, applies the grading sliders and rolls off to Peak
   Brightness. The HUD and host menus (F6) stay SDR at UI Brightness. The presenter's 8-bit stand-in
   image is upgraded to RGBA16F so the 10-bit codes reach it intact.

5. **Road Reflection**: every road surface shader (road, painted lines, edges, shoulders) adds
   reflection × `TimeGain.w` to the diffuse light. The add-on multiplies that component by the slider.

The game's shaders are recognized by what their microcode does with its constants and registers
(`utils/xenos_spirv.hpp`, table in `guest_shaders.h`), not by a hash of the translation, which depends on
the resolution scale. Edited shaders get a fixed hash, under which RenoDX passes them the settings.
Anything unknown stays the game's own and is shown as SDR.

The design is shared with `fh1ri` (Forza Horizon ReImagined). With an SDR swapchain (Windows HDR off) the composites stay vanilla.

## Requirements

- `present_hdr = true` in `out\build\win-amd64-release\fm4_static_recomp.toml` (or
  `--present_hdr=true`), Windows HDR on. The recomp's `present_hdr_highlights` / `_paper_white_nits`
  / `_peak_nits` no longer matter: RenoDX's Peak / Game / UI Brightness do.
- ReShade 6.9 through the global Vulkan layer (a `ReShade.ini` next to the exe).

## Look

The default (**Recommended** button) is neutral: up to about 80 % of SDR white the picture is the game's
own grade, with no added saturation and no raised blacks; only the highlights change. Contrast and Flare
(deeper shadows) are there to taste. **Warmth** (default 0) moves the scene's white from D65 to about
6100 K at 50 and 5750 K at 100, at the same luminance; pixels the HUD covers, also translucently, keep
their colour. **Brighter** is the default of this add-on's first version:
Exposure 1.25, Shadows 55, Saturation 58, Highlight Saturation 52. Tone Mapper **Vanilla** is the
SDR reference.

## Known limits

- HDR needs SHOWROOM MSAA, RACE MSAA and POST AA off when no temporal upscaler (DLSS, FSR 2-4) runs, which
  is also the case where the resolution scale is larger than the screen. Otherwise the recomp can't tell
  the HUD from the scene, and the add-on shows SDR.
- 2D menus stay SDR. The car picture in the car selection menu looks like a composite render shown as SDR,
  so its brightest highlights are probably dimmer than in the original (whites near 130 of 200 nits).
- During fades (fly-by camera cuts) highlights drop to the SDR range, as the fade counts as HUD.
- One high-detail road shader isn't in the recomp's shader list and keeps its full reflection. No vignette
  slider.

## After a recomp update

The game's shaders are found by their microcode, so only a change in how the SDK translates constants and
registers matters. The host passes (swap gamma, HUD mask, HDR output) are matched by hash: compare the SDK
revisions (`config\release-toolchain.json`, `sdk.revision`) first. 0.3.3 → 0.4.0 changed neither.

1. Translations, without starting the game: `tools/translate.cpp`, built against the SDK's sources and
   prebuilt libraries, turns the shader cache (`shaders\shareable\*.xsh`, `*.xpso`) into the files that
   `--dump_shaders` would write, at any resolution scale.
2. `tools/find_guest_shaders.py` writes `guest_shaders.h` from them, `tools/inspect_guest_shaders.cpp` runs
   the add-on's own code over them.
3. Host passes, offline: look for `HdrOutputConstants` in `rexruntime.dll` and `HdrHudMaskConstants` in
   `rexgpu-fh1.dll`.
4. **DevKit: only snapshots and decompiles.** Resource probes stall a present past 250 ms; the recomp
   then resizes its window, the swapchain is recreated mid-readback and the driver faults.

## Automation

`FM4_STATIC_RECOMP_INPUT_SCRIPT=<file>` replaces the input system with a scripted pad, focus
independent; the file is re-read when it changes, so steps can be appended live
(`<start s> <duration s> A|B|START|RIGHT|RT=0.6 ...`, seconds since process start). Writing a path
into `<file>.shot` saves the guest output as a BMP. Posting `WM_KEYDOWN`/`WM_KEYUP` F12 to the game
window makes ReShade save an HDR (PQ) screenshot without focusing it. With a `renodx-dev` folder next to
the exe at launch, `renodx-dev\fm4-override.ini` (`Key=value` lines) changes the add-on's settings live.

Route with `--fm4_skip_intro=true --fm4_skip_title_screen=true --fm4_hide_online_items=false`: main
menu, RIGHT ×3 + A (Free Play), A (Quick Race), A (Abarth), A (131, paint showroom), A (paint),
A (assists), A (Bernese Alps), A (Festival Circuit, ~40 s load + fly-by), START, A (Start Race, 10 s),
A ×3 at 3 s (intro cameras) → race with HUD.

Tsukuba (low sun): RIGHT ×24 in the track list. On the grid the right stick held at `RX=-0.7 RY=-0.7`
looks from the standing car into the sun, over sunlit asphalt, lines and kerb: a fixed view for comparisons.
`--fm4_dev_tools=true` opens the pipe `\\.\pipe\fm4dev` (`press`, `shot`, `cvar`; see the recomp's
`src/dev_channel.h`); `cvar resolution_scale 3` switches the scale live in about 25 s.

## Verification (manual)

Build `fm4` (`build\Release\renodx-fm4.addon64`), deploy next to `fm4_static_recomp.exe`, start
with `present_hdr = true`. ReShade.log should list `fm4: first composite edited.`,
`fm4: first road surface edited.` and `fm4: swapchain color space 2, HDR output`. In a race the sky and sun reflections exceed UI white,
the HUD sits at UI Brightness, and Tone Mapper Vanilla reproduces the SDR picture.

Checked in the game at 2x and, switched live, 3x with DLSS: showroom, fly-by, and the Tsukuba view above at
peaks 600 and 2300. The other scales were only checked offline, on the translated shaders.
